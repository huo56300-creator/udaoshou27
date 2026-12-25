#import "OWHouseArrest.h"
#import "OWCommon.h"
#import <dlfcn.h>
#import <dispatch/dispatch.h>
#import <fcntl.h>
#import <dirent.h>
#import <errno.h>
#import <sys/stat.h>
#import <unistd.h>

// 只用自有 typedef（SDK 已把 xpc_object_t 定义成 ObjC 类型，重定义会冲突）
typedef void *ow_xpc_obj;
typedef void *ow_xpc_conn;
typedef void *ow_xpc_fd;

typedef ow_xpc_conn (*ow_conn_mach_t)(const char *name, dispatch_queue_t q, uint64_t flags);
typedef ow_xpc_obj (*ow_dict_create_t)(void);
typedef void (*ow_dict_set_string_t)(ow_xpc_obj d, const char *k, const char *v);
typedef ow_xpc_obj (*ow_send_reply_t)(ow_xpc_conn c, ow_xpc_obj m);
typedef const char *(*ow_get_string_t)(ow_xpc_obj d, const char *k);
typedef ow_xpc_obj (*ow_get_value_t)(ow_xpc_obj d, const char *k);
typedef int (*ow_fd_dup_t)(ow_xpc_fd fd);
typedef void (*ow_release_t)(ow_xpc_obj o);
typedef void (*ow_conn_resume_t)(ow_xpc_conn c);

static ow_conn_mach_t      gConnMach;
static ow_dict_create_t    gDictCreate;
static ow_dict_set_string_t gDictSetString;
static ow_send_reply_t     gSendReply;
static ow_get_string_t     gGetString;
static ow_get_value_t      gGetValue;
static ow_fd_dup_t         gFdDup;
static ow_release_t        gRelease;
static ow_conn_resume_t    gResume;

static void ow_ha_bind(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    void *h = dlopen("/usr/lib/libxpc.dylib", RTLD_NOW | RTLD_LOCAL);
    if (!h) h = dlopen("/usr/lib/system/libxpc.dylib", RTLD_NOW | RTLD_LOCAL);
    void *d = h ? h : RTLD_DEFAULT;
    gConnMach      = (ow_conn_mach_t)dlsym(d, "xpc_connection_create_mach_service");
    gDictCreate    = (ow_dict_create_t)dlsym(d, "xpc_dictionary_create");
    gDictSetString = (ow_dict_set_string_t)dlsym(d, "xpc_dictionary_set_string");
    gSendReply     = (ow_send_reply_t)dlsym(d, "xpc_connection_send_message_with_reply_sync");
    gGetString     = (ow_get_string_t)dlsym(d, "xpc_dictionary_get_string");
    gGetValue      = (ow_get_value_t)dlsym(d, "xpc_dictionary_get_value");
    gFdDup         = (ow_fd_dup_t)dlsym(d, "xpc_fd_dup");
    gRelease       = (ow_release_t)dlsym(d, "xpc_release");
    gResume        = (ow_conn_resume_t)dlsym(d, "xpc_connection_resume");
    OWLog(@"OWHA: bind lib=%p conn=%p dict=%p send=%p fd_dup=%p",
          h, gConnMach, gDictCreate, gSendReply, gFdDup);
}

static int ow_ha_vend(const char *service, const char *cmd, NSString *ident, NSString **statusOut) {
    if (!gConnMach || !gDictCreate || !gSendReply) return -2;
    ow_xpc_conn conn = gConnMach(service, dispatch_get_global_queue(0, 0), 0);
    if (!conn) return -3;
    if (gResume) gResume(conn);

    ow_xpc_obj msg = gDictCreate();
    if (gDictSetString) {
        gDictSetString(msg, "Command", cmd);
        gDictSetString(msg, "Identifier", ident.UTF8String);
    }
    ow_xpc_obj rep = gSendReply(conn, msg);
    int fd = -1;
    if (rep) {
        const char *st = gGetString ? gGetString(rep, "Status") : NULL;
        if (st) *statusOut = [NSString stringWithUTF8String:st];
        const char *er = gGetString ? gGetString(rep, "Error") : NULL;
        if (er) *statusOut = [NSString stringWithFormat:@"%@/%@",
                              *statusOut ?: @"?", [NSString stringWithUTF8String:er]];
        const char *fdKeys[3] = {"Container", "Documents", NULL};
        for (int ki = 0; fdKeys[ki] && fd < 0; ki++) {
            ow_xpc_obj v = gGetValue ? gGetValue(rep, fdKeys[ki]) : NULL;
            if (v && gFdDup) {
                int f = gFdDup(v);
                if (f >= 0) fd = f;
            }
        }
        if (gRelease) gRelease(rep);
    }
    if (gRelease) gRelease(msg);
    return fd;
}

@implementation OWHouseArrest

+ (void)probeWithIdentifiers:(NSArray<NSString *> *)ids {
    ow_ha_bind();
    if (!ids.count) return;
    NSArray *cmds = @[@"VendContainer", @"VendDocuments"];
    for (NSString *ident in ids) {
        for (NSString *cmd in cmds) {
            NSString *status = nil;
            int fd = ow_ha_vend("com.apple.mobile.house_arrest", cmd.UTF8String, ident, &status);
            if (fd >= 0) {
                struct stat stt;
                int ok = (fstat(fd, &stt) == 0);
                DIR *dir = fdopendir(dup(fd));
                NSMutableArray *names = [NSMutableArray array];
                if (dir) {
                    struct dirent *e = NULL;
                    int n = 0;
                    while ((e = readdir(dir)) != NULL && n < 6) {
                        NSString *nm = [NSString stringWithUTF8String:e->d_name];
                        [names addObject:nm ?: @"?"];
                        n++;
                    }
                    closedir(dir);
                }
                OWLog(@"OWHA: %@ %@ fd=%d status=%@ mode=0%o dir=%@ entries=%@",
                      ident, cmd, fd, status ?: @"(nil)",
                      ok ? (unsigned)(stt.st_mode & 07777) : 0u,
                      dir ? @"可列出" : [NSString stringWithFormat:@"fdopendir失败(errno=%d)", errno],
                      [names componentsJoinedByString:@","]);
            } else {
                OWLog(@"OWHA: %@ %@ fd=%d status=%@ （未拿到描述符）",
                      ident, cmd, fd, status ?: @"(nil)");
            }
        }
    }
}

@end