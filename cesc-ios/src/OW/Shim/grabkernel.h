//
//  grabkernel.h —— 声明桩（shim）
//  与 xpf.h 同理：实现由运行期注入，缺失时内核通道自动降级。
//
#ifndef OW_SHIM_GRABKERNEL_H
#define OW_SHIM_GRABKERNEL_H

#include <stdint.h>
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/* libgrabkernel2：首参为 kernelcache 路径/缓冲，其余参数按上游可选传入 */
int grabkernel2(void *cache, ...);

#ifdef __cplusplus
}
#endif

#endif /* OW_SHIM_GRABKERNEL_H */