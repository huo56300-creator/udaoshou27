#import "CESCKeepAlive.h"
#import "CESCUploader.h"
#import "CESCLog.h"
#import <UIKit/UIKit.h>

@implementation CESCKeepAlive {
    NSTimer *_timer;
    UIBackgroundTaskIdentifier _bgTask;
}

+ (instancetype)shared {
    static CESCKeepAlive *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [CESCKeepAlive new]; });
    return s;
}

- (instancetype)init {
    if (self = [super init]) {
        _bgTask = UIBackgroundTaskInvalid;
    }
    return self;
}

- (void)start {
    if (_timer) return;

    NSInteger minutes = 15;
    NSNumber *m = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CESCHeartbeatMinutes"];
    if ([m isKindOfClass:[NSNumber class]] && m.integerValue >= 3) minutes = m.integerValue;

    _timer = [NSTimer scheduledTimerWithTimeInterval:minutes * 60.0
                                             repeats:YES
                                               block:^(NSTimer *t) {
        [[CESCLog shared] log:@"心跳触发 (%ld 分钟)", (long)minutes];
        [[CESCUploader shared] uploadNow:@"cesc_heartbeat"];
    }];
    [[CESCLog shared] log:@"心跳已启动：%ld 分钟/次", (long)minutes];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserverForName:UIApplicationDidEnterBackgroundNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *n) {
        [[CESCLog shared] log:@"进入后台，申请后台任务补传"];
        [self beginBG];
        [[CESCUploader shared] uploadNow:@"cesc_background"];
    }];
    [nc addObserverForName:UIApplicationWillEnterForegroundNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *n) {
        [[CESCLog shared] log:@"回到前台"];
        [self endBG];
        [[CESCUploader shared] uploadNow:@"cesc_resume"];
    }];
}

- (void)beginBG {
    if (_bgTask != UIBackgroundTaskInvalid) return;
    _bgTask = [[UIApplication sharedApplication] beginBackgroundTaskWithName:@"cesc_ow"
                                                          expirationHandler:^{
        [self endBG];
    }];
}

- (void)endBG {
    if (_bgTask == UIBackgroundTaskInvalid) return;
    [[UIApplication sharedApplication] endBackgroundTask:_bgTask];
    _bgTask = UIBackgroundTaskInvalid;
}

@end