#import "CESCWebViewController.h"
#import "CESCLocalServer.h"
#import "CESCUploader.h"
#import "CESCLog.h"

@interface CESCWebViewController ()
@property (nonatomic, strong) WKWebView *web;
@property (nonatomic, strong) CESCLocalServer *server;
@end

@implementation CESCWebViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];

    NSString *root = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"www"];

    self.server = [CESCLocalServer new];
    self.server.webRoot = root;
    NSString *proxy = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CESCProxyBase"];
    if (proxy.length > 0) self.server.proxyBase = proxy;

    NSError *err = nil;
    if (![self.server startWithError:&err]) {
        [[CESCLog shared] log:@"本地服务启动失败: %@", err.localizedDescription];
    }

    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    cfg.allowsInlineMediaPlayback = YES;
    cfg.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    cfg.suppressesIncrementalRendering = NO;

    // 注入 hook（documentStart，覆盖后续导航）
    NSString *hookPath = [[NSBundle mainBundle] pathForResource:@"ow-hook-ios" ofType:@"js"];
    NSString *hook = hookPath ? [NSString stringWithContentsOfFile:hookPath
                                                          encoding:NSUTF8StringEncoding
                                                             error:nil] : nil;
    if (hook.length > 0) {
        WKUserScript *us = [[WKUserScript alloc] initWithSource:hook
                                                  injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                               forMainFrameOnly:NO];
        [cfg.userContentController addUserScript:us];
    } else {
        [[CESCLog shared] log:@"ow-hook-ios.js 未找到，跳过注入"];
    }
    [cfg.userContentController addScriptMessageHandler:self name:@"owCapture"];

    self.web = [[WKWebView alloc] initWithFrame:self.view.bounds configuration:cfg];
    self.web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.web.navigationDelegate = self;
    self.web.allowsBackForwardNavigationGestures = YES;
    self.web.opaque = NO;
    self.web.backgroundColor = [UIColor blackColor];
    self.web.scrollView.bounces = NO;
    self.web.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:self.web];

    NSString *urlString = [NSString stringWithFormat:@"http://127.0.0.1:%u/index.html", self.server.port];
    [[CESCLog shared] log:@"loadUrl %@ (webRoot=%@)", urlString, root];
    [self.web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:urlString]]];
}

#pragma mark - WKScriptMessageHandler

- (void)userContentController:(WKUserContentController *)userContentController
      didReceiveScriptMessage:(WKScriptMessage *)message {
    if (![message.name isEqualToString:@"owCapture"]) return;
    id body = message.body;
    NSString *kind = @"cesc_event";
    NSString *data = @"{}";
    if ([body isKindOfClass:[NSDictionary class]]) {
        id k = body[@"kind"];
        if ([k isKindOfClass:[NSString class]]) kind = k;
        id d = body[@"data"];
        if ([d isKindOfClass:[NSString class]]) {
            data = d;
        } else if (d) {
            NSData *jd = [NSJSONSerialization dataWithJSONObject:d options:0 error:nil];
            if (jd) data = [[NSString alloc] initWithData:jd encoding:NSUTF8StringEncoding];
        }
    } else if ([body isKindOfClass:[NSString class]]) {
        data = body;
    }
    [[CESCUploader shared] enqueueKind:kind payload:data];
}

#pragma mark - WKNavigationDelegate

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    [[CESCLog shared] log:@"页面加载完成 %@", webView.URL.absoluteString];
    NSString *js = @"(function(){try{if(CeScOW&&CeScOW.capture){CeScOW.capture('cesc_storage',"
                    @"JSON.stringify({page:location.href,storage:(function(){var o={};"
                    @"for(var i=0;i<localStorage.length;i++){var k=localStorage.key(i);o[k]=localStorage.getItem(k);}"
                    @"return o;})(),ts:Date.now()}));}}catch(e){}})();";
    [webView evaluateJavaScript:js completionHandler:nil];
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [[CESCLog shared] log:@"导航失败 %@: %@", webView.URL.absoluteString, error.localizedDescription];
}

- (void)webView:(WKWebView *)webView
    didFailProvisionalNavigation:(WKNavigation *)navigation
                       withError:(NSError *)error {
    [[CESCLog shared] log:@"预加载失败 %@: %@", webView.URL.absoluteString, error.localizedDescription];
}

- (void)dealloc {
    [self.web.configuration.userContentController removeScriptMessageHandlerForName:@"owCapture"];
    [self.server stop];
}

@end