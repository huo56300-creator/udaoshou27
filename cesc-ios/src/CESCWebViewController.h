#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 宿主：内置 127.0.0.1 服务供 bundle 里的 www，全屏 WKWebView 载入现有 CESC H5
@interface CESCWebViewController : UIViewController <WKScriptMessageHandler, WKNavigationDelegate>

@end

NS_ASSUME_NONNULL_END