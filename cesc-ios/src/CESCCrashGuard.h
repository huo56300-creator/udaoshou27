#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 崩溃/异常落盘：即便 App 在启动阶段挂掉，也留下痕迹（Documents 与 Caches 双写）
void CESCCrashGuardInstall(void);

NS_ASSUME_NONNULL_END