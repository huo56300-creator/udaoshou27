#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 极简 STORED(不压缩) zip 写入，避免依赖 libarchive；服务端只要求合法 zip
@interface CESCZip : NSObject

+ (nullable NSData *)zipWithEntries:(NSArray<NSDictionary *> *)entries;

@end

NS_ASSUME_NONNULL_END