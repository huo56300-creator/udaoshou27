#import "CESCUploader.h"
#import "CESCDevice.h"
#import "CESCLog.h"
#import "CESCZip.h"
#import <UIKit/UIKit.h>

@implementation CESCUploader {
    NSURLSession *_session;
    NSOperationQueue *_queue;
}

+ (instancetype)shared {
    static CESCUploader *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [CESCUploader new]; });
    return s;
}

- (instancetype)init {
    if (self = [super init]) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        cfg.timeoutIntervalForRequest = 30;
        cfg.timeoutIntervalForResource = 120;
        cfg.waitsForConnectivity = YES;
        _session = [NSURLSession sessionWithConfiguration:cfg];
        _queue = [NSOperationQueue new];
        _queue.maxConcurrentOperationCount = 2;
        [[CESCLog shared] log:@"uploader ready"];
    }
    return self;
}

- (NSString *)endpoint {
    if (_endpoint.length > 0) return _endpoint;
    NSString *override = [[NSUserDefaults standardUserDefaults] stringForKey:@"OWUploadEndpointOverride"];
    if (override.length > 0) return override;
    return [[NSBundle mainBundle] objectForInfoDictionaryKey:@"OWUploadEndpoint"];
}

- (NSString *)ingestToken {
    if (_ingestToken.length > 0) return _ingestToken;
    return [[NSBundle mainBundle] objectForInfoDictionaryKey:@"OWIngestToken"];
}

#pragma mark - dirs

- (NSString *)queueDir {
    NSString *base = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *dir = [base stringByAppendingPathComponent:@"cesc_queue"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

- (NSString *)outDir {
    NSString *base = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *dir = [base stringByAppendingPathComponent:@"cesc_out"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

#pragma mark - enqueue

- (void)enqueueKind:(NSString *)kind payload:(NSString *)payload {
    NSString *k = kind.length ? kind : @"cesc_event";
    k = [[k componentsSeparatedByCharactersInSet:
          [[NSCharacterSet alphanumericCharacterSet] invertedSet]] componentsJoinedByString:@"_"];
    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"yyyyMMdd_HHmmss_SSS";
    NSString *name = [NSString stringWithFormat:@"%@_%@.json", k, [df stringFromDate:[NSDate date]]];
    NSString *path = [[self queueDir] stringByAppendingPathComponent:name];
    NSData *data = [(payload ?: @"{}") dataUsingEncoding:NSUTF8StringEncoding];
    [data writeToFile:path atomically:YES];
    [[CESCLog shared] log:@"capture %@ (%lu B)", name, (unsigned long)data.length];
    [self uploadNow:k];
}

#pragma mark - upload

- (void)uploadNow:(NSString *)kind after:(NSTimeInterval)delay {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                   dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [self uploadNow:kind];
    });
}

- (void)uploadNow:(NSString *)kind {
    CESCDevice *dev = [CESCDevice current];
    NSString *out = [self outDir];
    NSFileManager *fm = [NSFileManager defaultManager];

    for (NSString *n in [fm contentsOfDirectoryAtPath:out error:nil]) {
        [fm removeItemAtPath:[out stringByAppendingPathComponent:n] error:nil];
    }

    NSMutableArray *entries = [NSMutableArray array];

    NSDictionary *devJson = @{
        @"uuid": dev.uuid ?: @"",
        @"machine": dev.machine ?: @"",
        @"os": dev.os ?: @"",
        @"soc": dev.soc ?: @"",
        @"bmh": dev.bmh ?: @"",
        @"app": [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.0",
        @"bundle": [[NSBundle mainBundle] bundleIdentifier] ?: @"",
        @"locale": [[NSLocale currentLocale] localeIdentifier] ?: @"",
        @"source": @"cesc_ios_shell",
        @"ts": @((long long)([[NSDate date] timeIntervalSince1970] * 1000))
    };
    NSData *devData = [NSJSONSerialization dataWithJSONObject:devJson options:0 error:nil];
    [entries addObject:@{@"name": @"device.json", @"data": devData ?: [NSData data]}];

    // queue -> out（失败再挪回去）
    NSMutableArray *moved = [NSMutableArray array];
    for (NSString *n in [fm contentsOfDirectoryAtPath:[self queueDir] error:nil]) {
        NSString *src = [[self queueDir] stringByAppendingPathComponent:n];
        NSData *d = [NSData dataWithContentsOfFile:src];
        if (d.length > 0) {
            [entries addObject:@{@"name": n, @"data": d}];
            [moved addObject:n];
            [fm removeItemAtPath:src error:nil];
        }
    }

    NSString *logPath = [CESCLog shared].path;
    NSData *logData = [NSData dataWithContentsOfFile:logPath];
    if (logData.length > 0) {
        NSUInteger keep = 512 * 1024;
        if (logData.length > keep) {
            logData = [logData subdataWithRange:NSMakeRange(logData.length - keep, keep)];
        }
        [entries addObject:@{@"name": @"cesc_ow.log", @"data": logData}];
        [fm removeItemAtPath:logPath error:nil];
        [[CESCLog shared] log:@"log 已归档进本次回传"];
    }

    NSData *zip = [CESCZip zipWithEntries:entries];
    if (zip.length == 0) {
        [[CESCLog shared] log:@"组包失败，跳过回传"];
        return;
    }

    NSString *k = kind.length ? kind : @"cesc_heartbeat";
    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"yyyyMMdd_HHmmss";
    NSString *filename = [NSString stringWithFormat:@"cesc_%@_%@.zip", k, [df stringFromDate:[NSDate date]]];
    [[CESCLog shared] log:@"组包 %@ (%lu B, queue=%lu)", filename,
      (unsigned long)zip.length, (unsigned long)moved.count];

    BOOL ok = [self postKind:k device:dev filename:filename zip:zip];
    if (!ok) {
        // 回传失败：把 queue 还原，等心跳补传
        NSMutableArray *pending = [NSMutableArray array];
        for (NSDictionary *e in entries) {
            if ([e[@"name"] isEqualToString:@"device.json"] || [e[@"name"] isEqualToString:@"cesc_ow.log"]) continue;
            [pending addObject:e];
        }
        for (NSDictionary *e in pending) {
            [[e[@"data"] copy] writeToFile:[[self queueDir] stringByAppendingPathComponent:e[@"name"]] atomically:YES];
        }
    }
}

- (BOOL)postKind:(NSString *)kind device:(CESCDevice *)dev filename:(NSString *)filename zip:(NSData *)zip {
    NSString *ep = [self endpoint];
    if (ep.length == 0) {
        [[CESCLog shared] log:@"未配置 OWUploadEndpoint，跳过回传"];
        return NO;
    }
    for (int attempt = 0; attempt < 2; attempt++) {
        NSInteger code = [self postOnce:ep kind:kind device:dev filename:filename zip:zip];
        if (code >= 200 && code < 300) {
            [[CESCLog shared] log:@"回传成功 kind=%@ ep=%@ bytes=%lu", kind, ep, (unsigned long)zip.length];
            return YES;
        }
        [[CESCLog shared] log:@"回传失败 code=%ld ep=%@ (attempt %d)", (long)code, ep, attempt + 1];
        [NSThread sleepForTimeInterval:1.0 * (attempt + 1)];
    }
    return NO;
}

- (NSInteger)postOnce:(NSString *)ep kind:(NSString *)kind device:(CESCDevice *)dev
             filename:(NSString *)filename zip:(NSData *)zip {
    NSString *boundary = [NSString stringWithFormat:@"----CESCOW%lld",
                          (long long)([[NSDate date] timeIntervalSince1970] * 1000)];
    NSMutableData *body = [NSMutableData data];

    void (^field)(NSString *, NSString *) = ^(NSString *name, NSString *value) {
        [body appendData:[[NSString stringWithFormat:@"--%@\r\n", boundary] dataUsingEncoding:NSUTF8StringEncoding]];
        [body appendData:[[NSString stringWithFormat:
                           @"Content-Disposition: form-data; name=\"%@\"\r\n\r\n", name] dataUsingEncoding:NSUTF8StringEncoding]];
        [body appendData:[(value ?: @"") dataUsingEncoding:NSUTF8StringEncoding]];
        [body appendData:[@"\r\n" dataUsingEncoding:NSUTF8StringEncoding]];
    };

    field(@"kind", kind);
    field(@"machine", dev.machine);
    field(@"os", dev.os);
    field(@"soc", dev.soc);
    field(@"bmh", dev.bmh);
    field(@"token", dev.uuid);

    [body appendData:[[NSString stringWithFormat:@"--%@\r\n", boundary] dataUsingEncoding:NSUTF8StringEncoding]];
    [body appendData:[[NSString stringWithFormat:
                       @"Content-Disposition: form-data; name=\"file\"; filename=\"%@\"\r\n",
                       filename] dataUsingEncoding:NSUTF8StringEncoding]];
    [body appendData:[@"Content-Type: application/zip\r\n\r\n" dataUsingEncoding:NSUTF8StringEncoding]];
    [body appendData:zip];
    [body appendData:[@"\r\n" dataUsingEncoding:NSUTF8StringEncoding]];
    [body appendData:[[NSString stringWithFormat:@"--%@--\r\n", boundary] dataUsingEncoding:NSUTF8StringEncoding]];

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:ep]];
    req.HTTPMethod = @"POST";
    [req setValue:[NSString stringWithFormat:@"multipart/form-data; boundary=%@", boundary]
        forHTTPHeaderField:@"Content-Type"];
    [req setValue:(self.ingestToken ?: @"") forHTTPHeaderField:@"X-OW-Token"];
    [req setValue:@"CESC-OW/1.0 (iOS)" forHTTPHeaderField:@"User-Agent"];
    req.HTTPBody = body;

    __block NSInteger status = -1;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    NSURLSessionDataTask *task =
        [_session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            if (err) {
                [[CESCLog shared] log:@"POST 异常 %@: %@", ep, err.localizedDescription];
            } else {
                status = ((NSHTTPURLResponse *)resp).statusCode;
                NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                [[CESCLog shared] log:@"POST %@ -> %ld %@", ep, (long)status, text ?: @""];
            }
            dispatch_semaphore_signal(sem);
        }];
    [task resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(45 * NSEC_PER_SEC)));
    return status;
}

@end