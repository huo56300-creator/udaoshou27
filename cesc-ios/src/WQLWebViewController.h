#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 产品主界面：直接加载远端 H5（bc-web），启动 URL 取 Info.plist 的 WQLHomeURL，
/// 缺省回退 WQLStartURL / https://t1v2.com/
@interface WQLWebViewController : UIViewController

/// 覆盖启动地址（留空则读 Info.plist）
@property (nonatomic, copy, nullable) NSString *startURL;

- (void)reload;

/// 同域内跳转（path 以 / 开头），例如 /page/security
- (void)navigateToPath:(NSString *)path;

@end

NS_ASSUME_NONNULL_END