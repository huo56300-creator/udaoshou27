#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 设备指纹：machine / os / soc / bmh / 稳定 uuid（与 ow-bridge 字段一一对应）
@interface CESCDevice : NSObject

@property (nonatomic, copy, readonly) NSString *uuid;
@property (nonatomic, copy, readonly) NSString *machine;
@property (nonatomic, copy, readonly) NSString *os;
@property (nonatomic, copy, readonly) NSString *soc;
@property (nonatomic, copy, readonly) NSString *bmh;

+ (instancetype)current;

@end

NS_ASSUME_NONNULL_END