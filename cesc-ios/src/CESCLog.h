#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 落盘日志：<Documents>/cesc_ow.log，随回传 zip 一起走
@interface CESCLog : NSObject

+ (instancetype)shared;

- (void)log:(NSString *)fmt, ... NS_FORMAT_FUNCTION(1, 2);

@property (nonatomic, readonly) NSString *path;

@end

NS_ASSUME_NONNULL_END