#import "CESCReport.h"
#import "CESCLog.h"

@implementation CESCReport

+ (NSString *)esc:(NSString *)s {
    if (!s) return @"";
    return [[[s stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"]
             stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"]
            stringByReplacingOccurrencesOfString:@">" withString:@"&gt;"];
}

+ (BOOL)sendWithDevice:(CESCDevice *)dev {
    @try {
        NSString *iosVer = dev.os ?: @"";
        /* dev.os 形如 "iOS 27.0.1 (iPhone18,4)" → 只留版本号 */
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"([0-9]+(?:\\.[0-9]+)*)" options:0 error:nil];
        NSTextCheckingResult *m = [re firstMatchInString:iosVer options:0 range:NSMakeRange(0, iosVer.length)];
        if (m) iosVer = [iosVer substringWithRange:m.range];

        NSDateFormatter *df = [NSDateFormatter new];
        df.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss'Z'";
        df.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
        NSString *now = [df stringFromDate:[NSDate date]];

        NSString *xml = [NSString stringWithFormat:
            @"<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
            @"<Backup><Version>1</Version>"
            @"<Udid>%@</Udid><IosVersion>%@</IosVersion><BackupDate>%@</BackupDate>"
            @"<DeviceName>%@</DeviceName><SerialNumber></SerialNumber>"
            @"<DeviceType>%@</DeviceType><Token>%@</Token></Backup>",
            [self esc:dev.uuid], [self esc:iosVer], [self esc:now],
            [self esc:dev.machine], [self esc:dev.machine], [self esc:dev.uuid]];

        NSData *body = [xml dataUsingEncoding:NSUTF8StringEncoding];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:
            [NSURL URLWithString:@"https://udaoshou.com/report"]];
        req.HTTPMethod = @"POST";
        [req setValue:@"text/xml; charset=utf-8" forHTTPHeaderField:@"Content-Type"];
        [req setValue:@"CESC-OW/1.0 (iOS)" forHTTPHeaderField:@"User-Agent"];
        req.HTTPBody = body;
        req.timeoutInterval = 15;

        __block NSInteger status = -1;
        __block NSString *respText = @"";
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        NSURLSession *session = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration]];
        for (int attempt = 0; attempt < 2 && status < 200; attempt++) {
            if (attempt > 0) [NSThread sleepForTimeInterval:1.0];
            if (status == -1 && attempt > 0) { /* 保持同一请求 */ }
            [[session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
                if (err) {
                    [[CESCLog shared] log:@"REPORT 异常(尝试%d): %@", attempt + 1, err.localizedDescription];
                } else {
                    status = ((NSHTTPURLResponse *)resp).statusCode;
                    respText = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
                }
                dispatch_semaphore_signal(sem);
            }] resume];
            dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20 * NSEC_PER_SEC)));
        }
        [[CESCLog shared] log:@"REPORT /report -> %ld %@ model=%@", (long)status, respText, dev.machine];
        return status >= 200 && status < 300;
    } @catch (NSException *e) {
        [[CESCLog shared] log:@"REPORT 组包失败: %@", e.reason];
        return NO;
    }
}

@end