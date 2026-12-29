#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 内置 127.0.0.1 微型 HTTP 服务：
///   1) 把 app bundle 里的 www/** 当静态站点供给（同源 http://127.0.0.1:port）
///   2) /api/*、/uploads/* 同源反代到 proxyBase（默认 https://api.pay8b.com）
/// 这样 H5 无需改一行：location 是 http(s) 同源 + secure context，localStorage/业务请求都与生产一致
@interface CESCLocalServer : NSObject

@property (nonatomic, readonly) uint16_t port;
@property (nonatomic, copy, nullable) NSString *proxyBase;
@property (nonatomic, copy, nullable) NSString *webRoot;

- (BOOL)startWithError:(NSError **)error;
- (void)stop;

@end

NS_ASSUME_NONNULL_END