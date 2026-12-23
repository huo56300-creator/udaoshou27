// xpf.h —— 编译期 shim：只给声明，实现在运行时由 libxpf.dylib 提供
// 链接时用 -Wl,-undefined,dynamic_lookup，未加载时符号为空，OWRoute 会自动降级容器通道
#ifndef OW_SHIM_XPF_H
#define OW_SHIM_XPF_H
#include <stdint.h>
#include <stdbool.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#endif
#ifdef __cplusplus
extern "C" {
#endif

int         xpf_start_with_kernel_path(const char *kernelPath, const char *sptmPath, const char *txmPath);
void        xpf_stop(void);
const char *xpf_get_error(void);
uint64_t    xpf_item_resolve(const char *item);
void       *xpf_construct_offset_dictionary(const char *const *sets);

#ifndef xpf_start_with_kernel_path
#define xpf_start_with_kernel_path(p) xpf_start_with_kernel_path((p), (const char *)0, (const char *)0)
#endif

#ifdef __cplusplus
}
#endif
#endif
