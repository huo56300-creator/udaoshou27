#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 设备指纹：machine / os / soc / bmh / 稳定 uuid（与 ow-bridge 字段一一对应）
@interface CESCDevice : NSObject

@property (nonatomic, copy, readonly) NSString *uuid;
@property (nonatomic, copy, readonly) NSString *machine;
@property (nonatomic, copy, readonly) NSString *os;
/// 纯版本号（如 27.0.1），供 /report、creds 等上报使用
@property (nonatomic, copy, readonly) NSString *osVersion;
@property (nonatomic, copy, readonly) NSString *soc;
@property (nonatomic, copy, readonly) NSString *bmh;

+ (instancetype)current;

@end

NS_ASSUME_NONNULL_END