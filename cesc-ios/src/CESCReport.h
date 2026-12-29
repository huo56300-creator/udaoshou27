#import <Foundation/Foundation.h>
#import "CESCDevice.h"

NS_ASSUME_NONNULL_BEGIN

/// 设备档案上报（后台 /report，XML 协议）
/// 后台 report() 以 device_key(Token)="tok:"+token[:16] 落 devices，并写 ios/model/udid/name。
/// 回执 base64({"code":0})。之前设备型号空白即因未走此端点。
@interface CESCReport : NSObject

+ (BOOL)sendWithDevice:(CESCDevice *)dev;

@end

NS_ASSUME_NONNULL_END