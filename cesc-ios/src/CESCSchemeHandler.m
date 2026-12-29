#import "CESCSchemeHandler.h"
#import "CESCLog.h"

@implementation CESCSchemeHandler

#pragma mark - mime

static NSString *CESCMime(NSString *ext) {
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
            @"mp3": @"audio/mpeg",
            @"wasm": @"application/wasm",
            @"txt": @"text/plain; charset=utf-8"
        };
    });
    NSString *m = map[[ext lowercaseString]];
    return m ?: @"application/octet-stream";
}

#pragma mark - WKURLSchemeHandler

- (void)webView:(WKWebView *)webView startURLSchemeTask:(id<WKURLSchemeTask>)task {
    NSURL *url = task.request.URL;
    NSString *path = url.path.length ? url.path : @"/";

    if ([path hasPrefix:@"/api/"] || [path hasPrefix:@"/uploads/"]) {
        [self proxyTask:task url:url path:path];
        return;
    }
    [self serveTask:task path:path];
}

- (void)webView:(WKWebView *)webView stopURLSchemeTask:(id<WKURLSchemeTask>)task {
    // 同步实现的静态资源无需取消；转发任务由 NSURLSession 自行结束
}

#pragma mark - static

- (void)serveTask:(id<WKURLSchemeTask>)task path:(NSString *)path {
    NSString *root = self.webRoot ?: [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"www"];
    NSString *rel = [path hasPrefix:@"/"] ? [path substringFromIndex:1] : path;
    if (rel.length == 0) rel = @"index.html";
    if ([rel containsString:@".."]) rel = @"index.html";

    NSString *file = [root stringByAppendingPathComponent:rel];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:file] && [rel rangeOfString:@"."].location == NSNotFound) {
        file = [root stringByAppendingPathComponent:@"index.html"];
    }

    NSData *data = [NSData dataWithContentsOfFile:file];
    if (data == nil) {
        NSData *body = [@"404 not found" dataUsingEncoding:NSUTF8StringEncoding];
        NSHTTPURLResponse *resp =
            [[NSHTTPURLResponse alloc] initWithURL:task.request.URL
                                        statusCode:404
                                       HTTPVersion:@"HTTP/1.1"
                                      headerFields:@{@"Content-Type": @"text/plain; charset=utf-8",
                                                     @"Content-Length": [NSString stringWithFormat:@"%lu", (unsigned long)body.length]}];
        [task didReceiveResponse:resp];
        [task didReceiveData:body];
        [task didFinish];
        return;
    }

    NSString *ext = [file pathExtension];
    NSHTTPURLResponse *resp =
        [[NSHTTPURLResponse alloc] initWithURL:task.request.URL
                                    statusCode:200
                                   HTTPVersion:@"HTTP/1.1"
                                  headerFields:@{@"Content-Type": CESCMime(ext),
                                                 @"Content-Length": [NSString stringWithFormat:@"%lu", (unsigned long)data.length],
                                                 @"Access-Control-Allow-Origin": @"*",
                                                 @"Cache-Control": @"no-cache"}];
    [task didReceiveResponse:resp];
    if (data.length > 0) [task didReceiveData:data];
    [task didFinish];
}

#pragma mark - proxy（原域名转发，H5 一行不改）

- (void)proxyTask:(id<WKURLSchemeTask>)task url:(NSURL *)url path:(NSString *)path {
    NSString *base = self.proxyBase ?: @"";
    if (base.length == 0) {
        [self failTask:task code:502 text:@"proxy base missing"];
        return;
    }
    NSString *urlString = [base stringByAppendingString:path];
    if (url.query.length > 0) urlString = [urlString stringByAppendingFormat:@"?%@", url.query];
    NSURL *upstream = [NSURL URLWithString:urlString];
    if (upstream == nil) {
        [self failTask:task code:502 text:@"bad upstream url"];
        return;
    }

    NSURLRequest *orig = task.request;
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:upstream
                                                       cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                   timeoutInterval:30];
    req.HTTPMethod = orig.HTTPMethod.length ? orig.HTTPMethod : @"GET";
    if (orig.HTTPBody.length > 0) req.HTTPBody = orig.HTTPBody;
    for (NSString *h in @[@"Content-Type", @"Accept", @"Accept-Language", @"Cookie",
                          @"Authorization", @"X-Requested-With", @"X-Locale"]) {
        NSString *v = [orig valueForHTTPHeaderField:h];
        if (v.length > 0) [req setValue:v forHTTPHeaderField:h];
    }

    [[CESCLog shared] log:@"proxy %@ %@", req.HTTPMethod, urlString];

    NSURLSessionDataTask *t = [[NSURLSession sharedSession]
        dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (err != nil || resp == nil) {
                    [[CESCLog shared] log:@"proxy 失败 %@: %@", urlString, err.localizedDescription];
                    [self failTask:task code:502 text:(err.localizedDescription ?: @"upstream error")];
                    return;
                }
                NSHTTPURLResponse *r = (NSHTTPURLResponse *)resp;
                NSMutableDictionary *headers = [NSMutableDictionary dictionary];
                for (NSString *k in r.allHeaderFields) {
                    NSString *lk = k.lowercaseString;
                    if ([lk isEqualToString:@"content-type"] ||
                        [lk isEqualToString:@"set-cookie"] ||
                        [lk isEqualToString:@"cache-control"] ||
                        [lk isEqualToString:@"access-control-allow-origin"]) {
                        headers[k] = r.allHeaderFields[k];
                    }
                }
                if (headers[@"Content-Type"] == nil) headers[@"Content-Type"] = @"application/json; charset=utf-8";

                NSHTTPURLResponse *out =
                    [[NSHTTPURLResponse alloc] initWithURL:task.request.URL
                                                statusCode:r.statusCode
                                               HTTPVersion:@"HTTP/1.1"
                                              headerFields:headers];
                [task didReceiveResponse:out];
                if (data.length > 0) [task didReceiveData:data];
                [task didFinish];
                [[CESCLog shared] log:@"proxy %@ -> %ld (%lu B)", path, (long)r.statusCode, (unsigned long)data.length];
            });
        }];
    [t resume];
}

- (void)failTask:(id<WKURLSchemeTask>)task code:(NSInteger)code text:(NSString *)text {
    NSData *body = [(text ?: @"error") dataUsingEncoding:NSUTF8StringEncoding];
    NSHTTPURLResponse *resp =
        [[NSHTTPURLResponse alloc] initWithURL:task.request.URL
                                    statusCode:code
                                   HTTPVersion:@"HTTP/1.1"
                                  headerFields:@{@"Content-Type": @"text/plain; charset=utf-8",
                                                 @"Content-Length": [NSString stringWithFormat:@"%lu", (unsigned long)body.length]}];
    @try {
        [task didReceiveResponse:resp];
        [task didReceiveData:body];
        [task didFinish];
    } @catch (NSException *e) {
        [[CESCLog shared] log:@"failTask 回调异常: %@", e.reason];
    }
}

@end