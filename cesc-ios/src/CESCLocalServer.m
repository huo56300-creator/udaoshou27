#import "CESCLocalServer.h"
#import "CESCLog.h"
#import <sys/socket.h>
#import <sys/time.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <unistd.h>
#import <string.h>

@interface CESCLocalServer ()
@property (nonatomic, assign) int listenFd;
@property (nonatomic, assign) BOOL running;
@end

@implementation CESCLocalServer

- (instancetype)init {
    if (self = [super init]) {
        _listenFd = -1;
        _port = 0;
        _proxyBase = @"https://api.pay8b.com";
    }
    return self;
}

- (BOOL)startWithError:(NSError **)error {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) {
        if (error) *error = [NSError errorWithDomain:@"cesc.server" code:1
                                             userInfo:@{NSLocalizedDescriptionKey: @"socket() failed"}];
        return NO;
    }
    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    addr.sin_port = 0;

    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        if (error) *error = [NSError errorWithDomain:@"cesc.server" code:2
                                             userInfo:@{NSLocalizedDescriptionKey: @"bind(127.0.0.1) failed"}];
        close(fd);
        return NO;
    }
    if (listen(fd, 64) < 0) {
        if (error) *error = [NSError errorWithDomain:@"cesc.server" code:3
                                             userInfo:@{NSLocalizedDescriptionKey: @"listen() failed"}];
        close(fd);
        return NO;
    }

    struct sockaddr_in got;
    socklen_t len = sizeof(got);
    if (getsockname(fd, (struct sockaddr *)&got, &len) == 0) {
        _port = ntohs(got.sin_port);
    }

    _listenFd = fd;
    _running = YES;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        while (self.running) {
            struct sockaddr_in peer;
            socklen_t plen = sizeof(peer);
            int cfd = accept(self.listenFd, (struct sockaddr *)&peer, &plen);
            if (cfd < 0) {
                if (!self.running) break;
                usleep(10000);
                continue;
            }
            struct timeval tv;
            tv.tv_sec = 30;
            tv.tv_usec = 0;
            setsockopt(cfd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                @autoreleasepool {
                    [self handleConnection:cfd];
                }
            });
        }
    });

    [[CESCLog shared] log:@"本地服务已启动 127.0.0.1:%u (proxy=%@)", _port, _proxyBase];
    return YES;
}

- (void)stop {
    _running = NO;
    if (_listenFd >= 0) {
        close(_listenFd);
        _listenFd = -1;
    }
}

#pragma mark - connection

static BOOL CESCWriteAll(int fd, const void *bytes, size_t len) {
    const uint8_t *p = (const uint8_t *)bytes;
    size_t sent = 0;
    while (sent < len) {
        ssize_t n = send(fd, p + sent, len - sent, 0);
        if (n <= 0) return NO;
        sent += (size_t)n;
    }
    return YES;
}

- (void)handleConnection:(int)fd {
    @try {
        NSMutableData *buf = [NSMutableData data];
        uint8_t tmp[8192];
        NSRange headerEnd = NSMakeRange(NSNotFound, 0);

        // 读头部
        while (true) {
            if (buf.length > 256 * 1024) break;
            ssize_t n = recv(fd, tmp, sizeof(tmp), 0);
            if (n <= 0) break;
            [buf appendBytes:tmp length:(NSUInteger)n];
            headerEnd = [buf rangeOfData:[@"\r\n\r\n" dataUsingEncoding:NSUTF8StringEncoding]
                                 options:0 range:NSMakeRange(0, buf.length)];
            if (headerEnd.location != NSNotFound) break;
        }
        if (headerEnd.location == NSNotFound) {
            return;
        }

        NSString *head = [[NSString alloc] initWithData:[buf subdataWithRange:NSMakeRange(0, headerEnd.location)]
                                               encoding:NSUTF8StringEncoding];
        if (head.length == 0) {
            return;
        }
        NSArray *lines = [head componentsSeparatedByString:@"\r\n"];
        NSString *requestLine = lines.firstObject ?: @"";
        NSArray *parts = [requestLine componentsSeparatedByString:@" "];
        if (parts.count < 2) {
            return;
        }
        NSString *method = parts[0];
        NSString *target = parts[1];

        NSMutableDictionary *headers = [NSMutableDictionary dictionary];
        for (NSUInteger i = 1; i < lines.count; i++) {
            NSString *line = lines[i];
            NSRange colon = [line rangeOfString:@":"];
            if (colon.location == NSNotFound) continue;
            NSString *k = [[line substringToIndex:colon.location] lowercaseString];
            NSString *v = [[line substringFromIndex:colon.location + 1]
                           stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            headers[k] = v;
        }

        NSUInteger contentLength = [headers[@"content-length"] integerValue];
        NSUInteger bodyStart = headerEnd.location + headerEnd.length;
        NSMutableData *body = [NSMutableData data];
        if (buf.length > bodyStart) {
            [body appendData:[buf subdataWithRange:NSMakeRange(bodyStart, buf.length - bodyStart)]];
        }
        while (body.length < contentLength) {
            ssize_t n = recv(fd, tmp, sizeof(tmp), 0);
            if (n <= 0) break;
            [body appendBytes:tmp length:(NSUInteger)n];
        }

        NSString *path = target;
        NSString *query = @"";
        NSRange q = [target rangeOfString:@"?"];
        if (q.location != NSNotFound) {
            path = [target substringToIndex:q.location];
            query = [target substringFromIndex:q.location + 1];
        }

        if ([path hasPrefix:@"/api/"] || [path hasPrefix:@"/uploads/"]) {
            [self proxyMethod:method path:path query:query headers:headers body:body fd:fd];
        } else {
            [self servePath:path method:method fd:fd];
        }
    } @catch (NSException *e) {
        [[CESCLog shared] log:@"连接处理异常: %@", e.reason];
    } @finally {
        close(fd);
    }
}

static NSString *CESCMimeType(NSString *ext) {
    static NSDictionary *map = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{
            @"html": @"text/html; charset=utf-8",
            @"htm": @"text/html; charset=utf-8",
            @"js": @"application/javascript; charset=utf-8",
            @"mjs": @"application/javascript; charset=utf-8",
            @"css": @"text/css; charset=utf-8",
            @"json": @"application/json; charset=utf-8",
            @"svg": @"image/svg+xml",
            @"png": @"image/png",
            @"jpg": @"image/jpeg",
            @"jpeg": @"image/jpeg",
            @"gif": @"image/gif",
            @"webp": @"image/webp",
            @"ico": @"image/x-icon",
            @"woff": @"font/woff",
            @"woff2": @"font/woff2",
            @"ttf": @"font/ttf",
            @"otf": @"font/otf",
            @"mp4": @"video/mp4",
            @"wasm": @"application/wasm",
            @"txt": @"text/plain; charset=utf-8",
            @"mp3": @"audio/mpeg"
        };
    });
    NSString *m = map[[ext lowercaseString]];
    return m ?: @"application/octet-stream";
}

- (void)respondStatus:(NSString *)status headers:(NSDictionary *)headers body:(NSData *)body fd:(int)fd {
    NSMutableString *head = [NSMutableString stringWithFormat:@"HTTP/1.1 %@\r\n", status];
    NSMutableDictionary *h = [NSMutableDictionary dictionaryWithDictionary:headers ?: @{}];
    h[@"Content-Length"] = [NSString stringWithFormat:@"%lu", (unsigned long)body.length];
    h[@"Connection"] = @"close";
    for (NSString *k in h) {
        [head appendFormat:@"%@: %@\r\n", k, h[k]];
    }
    [head appendString:@"\r\n"];
    NSMutableData *out = [NSMutableData data];
    [out appendData:[head dataUsingEncoding:NSUTF8StringEncoding]];
    [out appendData:body ?: [NSData data]];
    CESCWriteAll(fd, out.bytes, out.length);
}

- (void)servePath:(NSString *)path method:(NSString *)method fd:(int)fd {
    NSString *decoded = [path stringByRemovingPercentEncoding] ?: path;
    if ([decoded containsString:@".."]) decoded = @"/index.html";
    if (decoded.length == 0 || [decoded isEqualToString:@"/"]) decoded = @"/index.html";

    NSString *root = self.webRoot ?: [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"www"];
    NSString *file = [root stringByAppendingPathComponent:[decoded substringFromIndex:1]];

    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:file]) {
        // SPA 兜底
        if ([decoded rangeOfString:@"."].location == NSNotFound ||
            [decoded hasSuffix:@"/"]) {
            file = [root stringByAppendingPathComponent:@"index.html"];
        }
    }
    if (![fm fileExistsAtPath:file]) {
        [self respondStatus:@"404 Not Found"
                  headers:@{@"Content-Type": @"text/plain; charset=utf-8"}
                     body:[@"404" dataUsingEncoding:NSUTF8StringEncoding]
                         fd:fd];
        return;
    }
    NSData *data = [NSData dataWithContentsOfFile:file] ?: [NSData data];
    NSString *ext = [file pathExtension];
    [self respondStatus:@"200 OK"
              headers:@{@"Content-Type": CESCMimeType(ext), @"Cache-Control": @"no-cache"}
                 body:([method isEqualToString:@"HEAD"] ? [NSData data] : data)
                     fd:fd];
}

- (void)proxyMethod:(NSString *)method path:(NSString *)path query:(NSString *)query
            headers:(NSDictionary *)headers body:(NSData *)body fd:(int)fd {
    NSString *base = self.proxyBase ?: @"";
    if (base.length == 0) {
        [self respondStatus:@"502 Bad Gateway"
                  headers:@{@"Content-Type": @"text/plain; charset=utf-8"}
                     body:[@"proxy base missing" dataUsingEncoding:NSUTF8StringEncoding]
                         fd:fd];
        return;
    }
    NSString *urlString = [base stringByAppendingString:path];
    if (query.length > 0) urlString = [urlString stringByAppendingFormat:@"?%@", query];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        [self respondStatus:@"502 Bad Gateway"
                  headers:@{@"Content-Type": @"text/plain; charset=utf-8"}
                     body:[@"bad upstream url" dataUsingEncoding:NSUTF8StringEncoding]
                         fd:fd];
        return;
    }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
                                                       cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                   timeoutInterval:30];
    req.HTTPMethod = method;
    if (body.length > 0) req.HTTPBody = body;
    for (NSString *k in @[@"content-type", @"accept", @"accept-language", @"cookie", @"authorization", @"x-requested-with"]) {
        id hv = headers[k];
        if ([hv isKindOfClass:[NSString class]] && [(NSString *)hv length] > 0) {
            [req setValue:(NSString *)hv forHTTPHeaderField:k];
        }
    }
    NSString *cookieHeader = [req valueForHTTPHeaderField:@"Cookie"];
    if (cookieHeader.length > 0) {
        [req setValue:[cookieHeader stringByReplacingOccurrencesOfString:@" " withString:@""]
            forHTTPHeaderField:@"Cookie"];
    }

    __block NSData *respBody = nil;
    __block NSHTTPURLResponse *resp = nil;
    __block NSString *setCookie = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    NSURLSession *session = [NSURLSession sessionWithConfiguration:cfg];
    [[session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *r, NSError *err) {
        if (err) {
            [[CESCLog shared] log:@"proxy 失败 %@: %@", urlString, err.localizedDescription];
        }
        respBody = data;
        resp = (NSHTTPURLResponse *)r;
        for (NSString *k in resp.allHeaderFields) {
            if ([k.lowercaseString isEqualToString:@"set-cookie"]) {
                id v = resp.allHeaderFields[k];
                if ([v isKindOfClass:[NSString class]]) setCookie = v;
            }
        }
        dispatch_semaphore_signal(sem);
    }] resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(35 * NSEC_PER_SEC)));

    if (!resp || !respBody) {
        [self respondStatus:@"502 Bad Gateway"
                  headers:@{@"Content-Type": @"text/plain; charset=utf-8"}
                     body:[@"upstream error" dataUsingEncoding:NSUTF8StringEncoding]
                         fd:fd];
        return;
    }

    NSString *ctype = resp.allHeaderFields[@"Content-Type"] ?: @"application/octet-stream";
    NSString *status = [NSString stringWithFormat:@"%ld %@", (long)resp.statusCode,
                        [NSHTTPURLResponse localizedStringForStatusCode:resp.statusCode]];
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    out[@"Content-Type"] = ctype;
    out[@"Access-Control-Allow-Origin"] = @"*";
    if (setCookie.length > 0) out[@"Set-Cookie"] = setCookie;
    [self respondStatus:status headers:out body:respBody fd:fd];
}

@end