//
//  xpf.h  —— 声明桩（shim）
//  上游 XPF 的实现在运行期由 @executable_path/Frameworks/libxpf.dylib 提供；
//  链接用 -Wl,-undefined,dynamic_lookup，没有该 dylib 时 OWRoute 的内核通道会
//  在 kernelStaticallySupported 处返回 NO，自动降级为容器通道（MCM/HouseArrest）。
//
#ifndef OW_SHIM_XPF_H
#define OW_SHIM_XPF_H

#include <stdint.h>
#import <Foundation/Foundation.h>
#import <xpc/xpc.h>

#ifdef __cplusplus
extern "C" {
#endif

int xpf_start_with_kernel_path(const char *kernelPath, const char *sptmPath, const char *txmPath);
void xpf_stop(void);
const char *xpf_get_error(void);
uint64_t xpf_item_resolve(const char *item);
xpc_object_t xpf_construct_offset_dictionary(id sets);

#ifdef __cplusplus
}
#endif

#endif /* OW_SHIM_XPF_H */