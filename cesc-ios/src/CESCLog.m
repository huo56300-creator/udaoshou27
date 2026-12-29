#import "CESCLog.h"
#import <stdarg.h>
#import <os/log.h>

@implementation CESCLog {
    NSLock *_lock;
    NSString *_path;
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
        NSString *base = docs.firstObject ?: NSTemporaryDirectory();
        _path = [base stringByAppendingPathComponent:@"cesc_ow.log"];
        if (![[NSFileManager defaultManager] fileExistsAtPath:_path]) {
            [[NSFileManager defaultManager] createFileAtPath:_path contents:[NSData data] attributes:nil];
        }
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
    os_log(OS_LOG_DEFAULT, "[CESC-OW] %{public}s", msg.UTF8String);

    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
    NSString *line = [NSString stringWithFormat:@"%@ %@\n", [df stringFromDate:[NSDate date]], msg];

    [_lock lock];
    @try {
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:_path];
        [fh seekToEndOfFile];
        [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];

        NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:_path error:nil];
        if ([attr[NSFileSize] unsignedLongLongValue] > 2ULL * 1024 * 1024) {
            NSData *all = [NSData dataWithContentsOfFile:_path];
            NSUInteger keep = 1024 * 1024;
            if (all.length > keep) {
                NSData *tail = [all subdataWithRange:NSMakeRange(all.length - keep, keep)];
                [tail writeToFile:_path atomically:YES];
            }
        }
    } @catch (NSException *e) {
        os_log(OS_LOG_DEFAULT, "[CESC-OW] log fail: %{public}s", e.reason.UTF8String);
    } @finally {
        [_lock unlock];
    }
}

@end