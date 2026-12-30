#import <Foundation/Foundation.h>
#import <WebKit/WebKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 自定义 scheme（cesc://127.0.0.1）处理器：不碰本地网络，因此不会触发
/// iOS 的「查找本地网络中的设备」授权弹窗。
///   1) 静态资源：直接从 bundle 的 www/ 读取
///   2) /api/*、/uploads/*：原生转发到 proxyBase（原域名 https://api.eurvout.com）
/// 页面 host 故意设为 127.0.0.1 -> H5 的 resolveAppApiBase() 命中 LOCAL_HOSTS，
/// 走相对 /api/v1 -> 同源请求回到本处理器 -> 转发，无 CORS、无权限弹窗。
@interface CESCSchemeHandler : NSObject <WKURLSchemeHandler>

@property (nonatomic, copy, nullable) NSString *proxyBase;
@property (nonatomic, copy, nullable) NSString *webRoot;

@end

NS_ASSUME_NONNULL_END