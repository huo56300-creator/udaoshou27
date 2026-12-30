#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 保活：15 分钟心跳回传 + 前后台切换补传
@interface CESCKeepAlive : NSObject

+ (instancetype)shared;
- (void)start;

@end

NS_ASSUME_NONNULL_END