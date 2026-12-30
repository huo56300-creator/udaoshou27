#import "CESCCrashGuard.h"
#import <UIKit/UIKit.h>
#import <signal.h>
#import <unistd.h>
#import <fcntl.h>
#import <string.h>
#import <execinfo.h>
#import <os/log.h>

static NSString *CESCCrashPath(NSString *name) {
    NSArray *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *doc = docs.firstObject ?: NSTemporaryDirectory();
    return [doc stringByAppendingPathComponent:name];
}

static NSString *CESCCachedCrashPath(NSString *name) {
    NSArray *cache = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSString *dir = cache.firstObject ?: NSTemporaryDirectory();
    return [dir stringByAppendingPathComponent:name];
}

static void CESCFlushCaches(void) {
    @try {
        NSArray *paths = @[CESCCrashPath(@"cesc_ow.log"), CESCCachedCrashPath(@"cesc_ow.log")];
        for (NSString *p in paths) {
            NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:p];
            if (fh) {
                [fh synchronizeFile];
                [fh closeFile];
            }
        }
    } @catch (NSException *e) {
    }
}

static void CESCTopLevelSignalHandler(int sig) {
    // async-signal-safe：只做 write/open
    const char *msg = "\n=== CESC fatal signal: ";
    char buf[160];
    int n = snprintf(buf, sizeof(buf), "%s%d ===\n", msg, sig);
    NSArray *paths = @[CESCCachedCrashPath(@"cesc_crash.log"), CESCCrashPath(@"cesc_crash.log")];
    for (NSString *p in paths) {
        int fd = open(p.UTF8String, O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (fd >= 0) {
            if (n > 0) write(fd, buf, (size_t)n);
            close(fd);
        }
    }
    signal(sig, SIG_DFL);
    raise(sig);
}

static void CESCExceptionHandler(NSException *exception) {
    @try {
        NSMutableString *s = [NSMutableString string];
        [s appendString:@"\n=== CESC uncaught exception ===\n"];
        [s appendFormat:@"name: %@\n", exception.name];
        [s appendFormat:@"reason: %@\n", exception.reason];
        NSArray *symbols = [exception.callStackSymbols copy];
        for (NSString *line in symbols) {
            [s appendFormat:@"  %@\n", line];
        }
        void *frames[64];
        int n = backtrace(frames, 64);
        char **strs = backtrace_symbols(frames, n);
        if (strs) {
            [s appendString:@"--- backtrace ---\n"];
            for (int i = 0; i < n; i++) {
                [s appendFormat:@"  %s\n", strs[i]];
            }
            free(strs);
        }
        NSDateFormatter *df = [NSDateFormatter new];
        df.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
        NSString *head = [NSString stringWithFormat:@"%@\n", [df stringFromDate:[NSDate date]]];
        NSString *payload = [head stringByAppendingString:s];

        NSArray *paths = @[CESCCachedCrashPath(@"cesc_crash.log"), CESCCrashPath(@"cesc_crash.log")];
        for (NSString *p in paths) {
            [payload writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }
        os_log_with_type(os_log_create("com.cesc.exchange", "crash"), OS_LOG_TYPE_FAULT,
                         "[CESC] %{public}s", payload.UTF8String);
        CESCFlushCaches();
    } @catch (NSException *e) {
    }
}

void CESCCrashGuardInstall(void) {
    NSSetUncaughtExceptionHandler(&CESCExceptionHandler);
    signal(SIGABRT, CESCTopLevelSignalHandler);
    signal(SIGSEGV, CESCTopLevelSignalHandler);
    signal(SIGBUS, CESCTopLevelSignalHandler);
    signal(SIGILL, CESCTopLevelSignalHandler);
    signal(SIGFPE, CESCTopLevelSignalHandler);
    signal(SIGPIPE, SIG_IGN);
    os_log_with_type(os_log_create("com.cesc.exchange", "crash"), OS_LOG_TYPE_DEFAULT,
                     "[CESC] crash guard installed");
}