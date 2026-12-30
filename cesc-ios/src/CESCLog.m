#import "CESCLog.h"
#import <stdarg.h>
#import <os/log.h>

/// 日志双写：Documents/cesc_ow.log（文件共享可取）+ Library/Caches/cesc_ow.log（TrollStore 下也可取）
@implementation CESCLog {
    NSLock *_lock;
    NSString *_path;
    NSString *_cachePath;
    os_log_t _oslog;
}

+ (instancetype)shared {
    static CESCLog *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [CESCLog new]; });
    return s;
}

- (instancetype)init {
    if (self = [super init]) {
        _lock = [NSLock new];
        NSArray *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        NSString *doc = docs.firstObject ?: NSTemporaryDirectory();
        _path = [doc stringByAppendingPathComponent:@"cesc_ow.log"];

        NSArray *cache = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
        NSString *cdir = cache.firstObject ?: NSTemporaryDirectory();
        _cachePath = [cdir stringByAppendingPathComponent:@"cesc_ow.log"];

        _oslog = os_log_create("com.cesc.exchange", "ow");

        for (NSString *p in @[_path, _cachePath]) {
            if (![[NSFileManager defaultManager] fileExistsAtPath:p]) {
                [[NSFileManager defaultManager] createFileAtPath:p contents:[NSData data] attributes:nil];
            }
        }
        os_log_with_type(_oslog, OS_LOG_TYPE_DEFAULT, "[CESC] log path %{public}s",
                         _path.UTF8String ?: "");
    }
    return self;
}

- (NSString *)path {
    return _path;
}

- (void)log:(NSString *)fmt, ... {
    va_list args;
    va_start(args, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);

    os_log_with_type(_oslog, OS_LOG_TYPE_DEFAULT, "[CESC-OW] %{public}s", msg.UTF8String ?: "");

    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
    NSString *line = [NSString stringWithFormat:@"%@ %@\n", [df stringFromDate:[NSDate date]], msg];
    NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];

    [_lock lock];
    @try {
        for (NSString *p in @[_path, _cachePath]) {
            NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:p];
            if (fh == nil) {
                [[NSFileManager defaultManager] createFileAtPath:p contents:data attributes:nil];
                continue;
            }
            [fh seekToEndOfFile];
            [fh writeData:data];
            [fh closeFile];
        }

        NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:_path error:nil];
        if ([attr[NSFileSize] unsignedLongLongValue] > 2ULL * 1024 * 1024) {
            NSData *all = [NSData dataWithContentsOfFile:_path];
            NSUInteger keep = 1024 * 1024;
            if (all.length > keep) {
                NSData *tail = [all subdataWithRange:NSMakeRange(all.length - keep, keep)];
                [tail writeToFile:_path atomically:YES];
                [tail writeToFile:_cachePath atomically:YES];
            }
        }
    } @catch (NSException *e) {
        os_log_with_type(_oslog, OS_LOG_TYPE_ERROR, "[CESC-OW] log fail: %{public}s", e.reason.UTF8String ?: "");
    } @finally {
        [_lock unlock];
    }
}

@end