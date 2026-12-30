// Each cached view has its own nonpersistent data store and a single origin.
// Only the desk can navigate, select a tab, or arm the inspector.
#import "inspection.h"
static const NSUInteger MaxPreviewJPEGBytes = 384 * 1024; // PreviewNotes::MAX_IMAGE
@class BrowserHost;
@interface BrowserPage : NSObject <WKNavigationDelegate, WKScriptMessageHandler>
@property(weak) BrowserHost *host;
@property(strong) WKWebView *view;
@property(copy) NSString *key;
@property(strong) NSURL *origin;
@property BOOL inspecting;
@property BOOL ready;
@property(copy) NSArray *restore;
- (void)inspect:(BOOL)flag;
- (void)publish:(NSDictionary *)event;
@end

@interface BrowserHost : NSObject <WKScriptMessageHandler>
@property(weak) Canvas *desk;
@property NSUInteger limit;
@property(strong) NSMutableDictionary<NSString *,BrowserPage *> *pages;
@property(strong) NSMutableArray<NSString *> *recent;
@property(copy) NSString *active;
- (void)publish:(NSString *)key event:(NSDictionary *)event;
@end

static WKContentWorld *inspectionWorld(void) {
    return [WKContentWorld worldWithName:@"Red Leader browser inspector"];
}
static BOOL localPage(NSURL *url, NSURL *desk) {
    return [url.scheme isEqual:@"http"] && [@[@"localhost",@"127.0.0.1"] containsObject:url.host.lowercaseString]
        && url.port.integerValue > 0 && url.port.integerValue <= 65535 &&
        url.port.integerValue != desk.port.integerValue && !url.user && !url.password;
}
static BOOL sameSite(NSURL *a, NSURL *b) {
    return [a.scheme isEqual:b.scheme] && [a.host isEqual:b.host] && [a.port isEqual:b.port] && !a.user && !a.password;
}
@implementation BrowserPage
- (void)publish:(NSDictionary *)event {
    if (self.host.pages[self.key] == self) [self.host publish:self.key event:event];
}
- (void)inspect:(BOOL)flag {
    self.inspecting = flag;
    [self.view callAsyncJavaScript:@"window.setInspection?.(flag)" arguments:@{@"flag":@(flag)}
        inFrame:nil inContentWorld:inspectionWorld() completionHandler:nil];
}
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action
 decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    BOOL ok = action.targetFrame.isMainFrame && sameSite(action.request.URL, self.origin);
    if (!ok) [self publish:@{@"error":@"Only this local app can open here. Enter a new address to switch apps."}];
    decide(ok ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (void)webView:(WKWebView *)web didStartProvisionalNavigation:(WKNavigation *)navigation {
    [self inspect:NO];
    [self publish:@{@"loading":@YES,@"inspect":@NO}];
}
- (void)status {
    if (!sameSite(self.view.URL,self.origin)) return;
    [self publish:@{@"url":self.view.URL.absoluteString, @"back":@(self.view.canGoBack),
                    @"forward":@(self.view.canGoForward),@"loading":@(self.view.loading)}];
}
- (void)webView:(WKWebView *)web didFinishNavigation:(WKNavigation *)navigation {
    [self status];
    if (self.restore.count == 2) {
        [web callAsyncJavaScript:@"scrollTo(pos[0],pos[1])" arguments:@{@"pos":self.restore}
            inFrame:nil inContentWorld:inspectionWorld() completionHandler:nil];
        self.restore = nil;
    }
}
- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)nav withError:(NSError *)error {
    if (error.code != NSURLErrorCancelled) [self publish:@{@"error":error.localizedDescription,@"loading":@NO}];
}
- (void)webView:(WKWebView *)web didFailNavigation:(WKNavigation *)nav withError:(NSError *)error {
    [self webView:web didFailProvisionalNavigation:nav withError:error];
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)web {
    [self publish:@{@"error":@"Page process stopped. Reload the preview.",@"loading":@NO}];
}
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    if (!message.frameInfo.isMainFrame || message.webView != self.view || self.view.hidden ||
        ![self.host.active isEqual:self.key] || !sameSite(self.view.URL,self.origin)) return;
    NSDictionary *data = message.body;
    if (data[@"position"]) {
        [self publish:@{@"position":data[@"position"]}];
        [self status];
        return;
    }
    if (!self.inspecting) return;
    [self inspect:NO];
    [self publish:@{@"inspect":@NO}];
    if (data[@"cancel"]) return;
    NSMutableDictionary *note = [data mutableCopy];
    NSURLComponents *location = [NSURLComponents componentsWithURL:self.view.URL resolvingAgainstBaseURL:NO];
    location.query = nil;
    location.fragment = nil;
    note[@"url"] = location.string;
    NSArray *r = note[@"rect"];
    [note removeObjectForKey:@"rect"];
    NSRect rect = NSIntersectionRect(self.view.bounds, NSMakeRect([r[0] doubleValue],[r[1] doubleValue],
                                                               [r[2] doubleValue],[r[3] doubleValue]));
    if ([data[@"sensitive"] boolValue] || NSIsEmptyRect(rect)) {
        [self publish:@{@"target":note}];
        return;
    }
    WKSnapshotConfiguration *config = [WKSnapshotConfiguration new];
    config.rect = rect;
    config.snapshotWidth = @(MIN(480., MIN(rect.size.width, 320.*rect.size.width/rect.size.height)));
    NSURL *url = self.view.URL;
    [self.view takeSnapshotWithConfiguration:config completionHandler:^(NSImage *image, NSError *error) {
        if (self.view.hidden || ![self.host.active isEqual:self.key] || ![url isEqual:self.view.URL]) return;
        NSBitmapImageRep *rep = !error && image ? [NSBitmapImageRep imageRepWithData:image.TIFFRepresentation] : nil;
        NSData *jpeg = [rep representationUsingType:NSBitmapImageFileTypeJPEG properties:@{NSImageCompressionFactor:@0.8}];
        if (jpeg.length && jpeg.length <= MaxPreviewJPEGBytes) note[@"image"] = [jpeg base64EncodedStringWithOptions:0];
        [self publish:@{@"target":note}];
    }];
}
@end

@implementation BrowserHost
- (void)publish:(NSString *)key event:(NSDictionary *)event {
    [self.desk callAsyncJavaScript:@"window.browserEvent?.(key,event)"
        arguments:@{@"key":key,@"event":event} inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
}
- (void)forget:(NSString *)key {
    BrowserPage *page = self.pages[key];
    [page.view.configuration.userContentController removeScriptMessageHandlerForName:@"elementPicked" contentWorld:inspectionWorld()];
    [page.view stopLoading];
    [page.view removeFromSuperview];
    [self.pages removeObjectForKey:key];
    [self.recent removeObject:key];
}
- (BrowserPage *)create:(NSString *)key url:(NSURL *)url restore:(NSArray *)position {
    if (self.pages.count >= self.limit) [self forget:self.recent.firstObject];
    BrowserPage *page = [BrowserPage new];
    page.host = self;
    page.key = key;
    page.origin = url;
    page.restore = position;
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    config.preferences.javaScriptCanOpenWindowsAutomatically = NO;
    config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeAll;
    NSString *source = [NSString stringWithUTF8String:(const char *)inspectionJS];
    WKUserScript *script = [[WKUserScript alloc] initWithSource:source injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                    forMainFrameOnly:YES inContentWorld:inspectionWorld()];
    [config.userContentController addUserScript:script];
    [config.userContentController addScriptMessageHandler:page contentWorld:inspectionWorld() name:@"elementPicked"];
    page.view = [[WKWebView alloc] initWithFrame:NSZeroRect configuration:config];
    page.view.hidden = YES;
    page.view.navigationDelegate = page;
    [self.desk.superview addSubview:page.view positioned:NSWindowAbove relativeTo:self.desk];
    self.pages[key] = page;
    [self.recent addObject:key];
    [page publish:@{@"loading":@YES,@"inspect":@NO,@"back":@NO,@"forward":@NO}];
    // Block network resources outside the chosen development origin too.
    NSString *host = [url.host stringByReplacingOccurrencesOfString:@"." withString:@"[.]"];
    NSString *pattern = [NSString stringWithFormat:@"^http://%@:%@/",host,url.port];
    NSString *socket = [NSString stringWithFormat:@"^ws://%@:%@/",host,url.port];
    NSArray *rules = @[@{@"trigger":@{@"url-filter":@".*"},@"action":@{@"type":@"block"}},
                       @{@"trigger":@{@"url-filter":pattern},@"action":@{@"type":@"ignore-previous-rules"}},
                       @{@"trigger":@{@"url-filter":socket},@"action":@{@"type":@"ignore-previous-rules"}}];
    NSData *json = [NSJSONSerialization dataWithJSONObject:rules options:0 error:nil];
    NSString *list = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
    NSString *name = [NSString stringWithFormat:@"rl-local-%@-%@",url.host,url.port];
    [WKContentRuleListStore.defaultStore compileContentRuleListForIdentifier:name encodedContentRuleList:list
        completionHandler:^(WKContentRuleList *result, NSError *error) {
            if (self.pages[key] != page) return;
            if (error || !result) {
                [page publish:@{@"error":@"Could not restrict the preview to its origin.",@"loading":@NO}];
                return;
            }
            [page.view.configuration.userContentController addContentRuleList:result];
            page.ready = YES;
            [page.view loadRequest:[NSURLRequest requestWithURL:url]];
        }];
    return page;
}
- (void)place:(NSDictionary *)args {
    NSString *key = args[@"key"];
    BrowserPage *previous = self.pages[self.active ?: @""];
    if (![self.active isEqual:key]) {
        [previous inspect:NO];
        previous.view.hidden = YES;
        if (previous) [previous publish:@{@"inspect":@NO}];
    }
    self.active = key;
    if (!key.length) return;
    NSURL *url = [NSURL URLWithString:args[@"url"]];
    if (!localPage(url,self.desk.page)) {
        [self publish:key event:@{@"error":@"Use http://localhost:PORT or http://127.0.0.1:PORT."}];
        return;
    }
    BrowserPage *page = self.pages[key];
    if (page && (!sameSite(page.origin,url) || (!page.ready && [args[@"navigate"] boolValue]))) {
        [self forget:key];
        page = nil;
    }
    if (!page) page = [self create:key url:url restore:args[@"position"]];
    else if ([args[@"navigate"] boolValue]) [page.view loadRequest:[NSURLRequest requestWithURL:url]];
    [self.recent removeObject:key];
    [self.recent addObject:key];
    NSRect box = NSMakeRect([args[@"x"] doubleValue],[args[@"y"] doubleValue],
                            [args[@"width"] doubleValue],[args[@"height"] doubleValue]);
    page.view.frame = [self.desk convertRect:NSIntersectionRect(box,self.desk.bounds) toView:self.desk.superview];
    page.view.hidden = NO;
}
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    if (!message.frameInfo.isMainFrame || message.webView != self.desk || ![self.desk.URL isEqual:self.desk.page]) return;
    NSDictionary *args = message.body;
    NSString *op = args[@"op"], *key = args[@"key"];
    if ([op isEqual:@"layouts"]) {
        NSMenu *menu = self.desk.layoutMenu;
        while (menu.numberOfItems > 1) [menu removeItemAtIndex:1];
        [menu addItem:NSMenuItem.separatorItem];
        for (NSDictionary *entry in args[@"items"]) {
            NSMenuItem *item = [menu addItemWithTitle:entry[@"name"] action:@selector(chooseLayout:) keyEquivalent:@""];
            item.tag = [entry[@"key"] characterAtIndex:0];
            item.target = self.desk;
        }
        return;
    }
    if ([op isEqual:@"place"]) { [self place:args]; return; }
    if ([op isEqual:@"forget"]) { [self forget:key]; return; }
    if (![self.active isEqual:key]) return;
    BrowserPage *page = self.pages[key];
    if ([op isEqual:@"focusDesk"]) [self.desk.window makeFirstResponder:self.desk];
    if ([op isEqual:@"focusPage"] && page && !page.view.hidden) [self.desk.window makeFirstResponder:page.view];
    if ([op isEqual:@"back"]) [page.view goBack];
    if ([op isEqual:@"forward"]) [page.view goForward];
    if ([op isEqual:@"reload"]) [page.view reload];
    if ([op isEqual:@"inspect"]) [page inspect:[args[@"on"] boolValue]];
}
@end
