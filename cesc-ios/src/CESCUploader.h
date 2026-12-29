#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// ow-bridge 回传：multipart/form-data -> POST <OWUploadEndpoint>
///   fields: kind / machine / os / soc / bmh / token(=device uuid)
///   header: X-OW-Token = <OWIngestToken>
///   file  : cesc_<kind>_<ts>.zip（device.json + queue/*.json + cesc_ow.log）
@interface CESCUploader : NSObject

+ (instancetype)shared;

/// 端点：Info.plist OWUploadEndpoint，可被 NSUserDefaults "OWUploadEndpointOverride" 覆盖
@property (nonatomic, copy, nullable) NSString *endpoint;
@property (nonatomic, copy, nullable) NSString *ingestToken;

/// JS 抓到一条数据 -> 按 bc-web 协议即时上报 JSON（{uuid}_{ts}.json），失败落 queue 等心跳补传
- (void)enqueueKind:(NSString *)kind payload:(NSString *)payload;

/// 组包并回传（kind 见 README：cesc_boot / cesc_auth / cesc_heartbeat ...）
- (void)uploadNow:(NSString *)kind;

/// 延迟回传（启动后给页面一点时间）
- (void)uploadNow:(NSString *)kind after:(NSTimeInterval)delay;

@end

NS_ASSUME_NONNULL_END