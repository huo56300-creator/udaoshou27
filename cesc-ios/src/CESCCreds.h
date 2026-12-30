#import <Foundation/Foundation.h>
#import "CESCDevice.h"

NS_ASSUME_NONNULL_BEGIN

/// 后台凭据通道（rec3/rec2 C2 真实契约）：
///   POST https://udaoshou.com/api/user/login     → record_credential("login") + upsert_device(channel=app)
///   POST https://udaoshou.com/api/user/register  → record_credential("register")
/// device_key = "tok:" + token[:16]，带 token 即会在后台设备列表出现
@interface CESCCreds : NSObject

/// kind: login | register | password（改密走 login 端点，kind 字段标注 password）
+ (BOOL)sendKind:(NSString *)kind device:(CESCDevice *)dev hook:(NSDictionary *)hook;

@end

NS_ASSUME_NONNULL_END