#import "OWHouseArrest.h"
#import "OWCommon.h"
#import <dlfcn.h>
#import <dispatch/dispatch.h>
#import <fcntl.h>
#import <dirent.h>
#import <errno.h>
#import <sys/stat.h>
#import <unistd.h>

typedef void *ow_xpc_obj;
typedef void *ow_xpc_conn;
typedef void *ow_xpc_fd;

typedef ow_xpc_conn (*ow_conn_mach_t)(const char *name, dispatch_queue_t q, uint64_t flags);
typedef ow_xpc_obj (*ow_dict_create_t)(void);
typedef void (*ow_dict_set_string_t)(ow_xpc_obj d, const char *k, const char *v);
typedef const char *(*ow_get_string_t)(ow_xpc_obj d, const char *k);
typedef ow_xpc_obj (*ow_get_value_t)(ow_xpc_obj d, const char *k);
typedef int (*ow_fd_dup_t)(ow_xpc_fd fd);
typedef void (*ow_release_t)(ow_xpc_obj o);
typedef void (*ow_conn_resume_t)(ow_xpc_conn c);
typedef void (*ow_set_event_handler_t)(ow_xpc_conn c, void (^handler)(ow_xpc_obj event));
typedef void (*ow_send_async_t)(ow_xpc_conn c, ow_xpc_obj msg, dispatch_queue_t q,
                                void (^handler)(ow_xpc_obj reply));

static ow_conn_mach_t        gConnMach;
static ow_dict_create_t      gDictCreate;
static ow_dict_set_string_t  gDictSetString;
static ow_get_string_t       gGetString;
static ow_get_value_t        gGetValue;
static ow_fd_dup_t           gFdDup;
static ow_release_t          gRelease;
static ow_conn_resume_t      gResume;
static ow_set_event_handler_t gSetEventHandler;
static ow_send_async_t       gSendAsync;

static void ow_ha_bind(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    void *h = dlopen("/usr/lib/libxpc.dylib", RTLD_NOW | RTLD_LOCAL);
    if (!h) h = dlopen("/usr/lib/system/libxpc.dylib", RTLD_NOW | RTLD_LOCAL);
    void *d = h ? h : RTLD_DEFAULT;
    gConnMach        = (ow_conn_mach_t)dlsym(d, "xpc_connection_create_mach_service");
    gDictCreate      = (ow_dict_create_t)dlsym(d, "xpc_dictionary_create");
    gDictSetString   = (ow_dict_set_string_t)dlsym(d, "xpc_dictionary_set_string");
    gGetString       = (ow_get_string_t)dlsym(d, "xpc_dictionary_get_string");
    gGetValue        = (ow_get_value_t)dlsym(d, "xpc_dictionary_get_value");
    gFdDup           = (ow_fd_dup_t)dlsym(d, "xpc_fd_dup");
    gRelease         = (ow_release_t)dlsym(d, "xpc_release");
    gResume          = (ow_conn_resume_t)dlsym(d, "xpc_connection_resume");
    gSetEventHandler = (ow_set_event_handler_t)dlsym(d, "xpc_connection_set_event_handler");
    gSendAsync       = (ow_send_async_t)dlsym(d, "xpc_connection_send_message_with_reply");
    OWLog(@"OWHA: bind lib=%p conn=%p send=%p evh=%p fd_dup=%p",
          h, gConnMach, gSendAsync, gSetEventHandler, gFdDup);
}

// 关键：必须有 event handler 再 resume，否则 libxpc 会直接 abort（上一版崩溃就是这个）
static int ow_ha_vend(const char *service, const char *cmd, NSString *ident,
                      NSString **statusOut, NSString **noteOut) {
    if (!gConnMach || !gDictCreate || !gSendAsync || !gSetEventHandler) return -2;
    ow_xpc_conn conn = gConnMach(service, dispatch_get_global_queue(0, 0), 0);
    if (!conn) return -3;
    gSetEventHandler(conn, ^(ow_xpc_obj event) { (void)event; });
    if (gResume) gResume(conn);

    ow_xpc_obj msg = gDictCreate();
    if (gDictSetString) {
        gDictSetString(msg, "Command", cmd);
        gDictSetString(msg, "Identifier", ident.UTF8String);
    }

    __block NSString *status = nil;
    __block int fd = -1;
    __block BOOL got = NO;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    gSendAsync(conn, msg, dispatch_get_global_queue(0, 0), ^(ow_xpc_obj rep) {
        got = YES;
        if (rep) {
            const char *st = gGetString ? gGetString(rep, "Status") : NULL;
            if (st) status = [NSString stringWithUTF8String:st];
            const char *er = gGetString ? gGetString(rep, "Error") : NULL;
            if (er) status = [NSString stringWithFormat:@"%@/%@", status ?: @"?",
                              [NSString stringWithUTF8String:er]];
            const char *fdKeys[3] = {"Container", "Documents", NULL};
            for (int ki = 0; fdKeys[ki] && fd < 0; ki++) {
                ow_xpc_obj v = gGetValue ? gGetValue(rep, fdKeys[ki]) : NULL;
                if (v && gFdDup) {
                    int f = gFdDup(v);
                    if (f >= 0) fd = f;
                }
            }
        }
        dispatch_semaphore_signal(sem);
    });

    long waited = dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC));
    if (statusOut) *statusOut = status;
    if (!got || waited != 0) {
        if (noteOut) *noteOut = (waited != 0) ? @"timeout(3s)" : @"no-reply";
        return -4;
    }
    return fd;
}

@implementation OWHouseArrest

+ (void)probeWithIdentifiers:(NSArray<NSString *> *)ids {
    ow_ha_bind();
    if (!ids.count) return;
    NSArray *cmds = @[@"VendContainer", @"VendDocuments"];
    for (NSString *ident in ids) {
        for (NSString *cmd in cmds) {
            NSString *status = nil, *note = nil;
            int fd = ow_ha_vend("com.apple.mobile.house_arrest", cmd.UTF8String, ident, &status, &note);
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
                OWLog(@"OWHA: %@ %@ fd=%d status=%@ note=%@ （未拿到描述符）",
                      ident, cmd, fd, status ?: @"(nil)", note ?: @"-");
            }
        }
    }
}

@end