#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// iOS 27.x 容器 token 被停发后的备用通道探测：
/// 用 MHA 身份连 com.apple.mobile.house_arrest，尝试 VendContainer / VendDocuments 拿 fd。
@interface OWHouseArrest : NSObject
+ (void)probeWithIdentifiers:(NSArray<NSString *> *)ids;
@end

NS_ASSUME_NONNULL_END