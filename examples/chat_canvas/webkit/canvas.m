#import <WebKit/WebKit.h>
#import <Carbon/Carbon.h>

@interface Canvas : WKWebView <WKNavigationDelegate, WKScriptMessageHandler>
@property(copy) NSURL *page;
@property(strong) NSMenu *layoutMenu;
- (void)chooseLayout:(NSMenuItem *)sender;
- (void)changeCanvasTab:(BOOL)previous;
@property(strong) NSColor *previousWindowColor;
@property BOOL previousTransparentTitle;
@property NSWindowTitleVisibility previousTitleVisibility;
@end

// Only the hosted desk may request a folder. Return a path, never file contents.
@interface WorkspaceFolderPicker : NSObject <WKScriptMessageHandlerWithReply>
@end

@implementation WorkspaceFolderPicker
- (void)userContentController:(WKUserContentController *)controller
      didReceiveScriptMessage:(WKScriptMessage *)message
                 replyHandler:(void (^)(id, NSString *))reply {
    Canvas *desk = (Canvas *)message.webView;
    if (!message.frameInfo.isMainFrame || ![desk.URL isEqual:desk.page] ||
        ![message.body isKindOfClass:NSString.class] || !desk.window || desk.window.attachedSheet) {
        reply(nil, @"Folder picker unavailable");
        return;
    }
    NSOpenPanel *panel = NSOpenPanel.openPanel;
    panel.canChooseDirectories = YES;
    panel.canChooseFiles = NO;
    panel.allowsMultipleSelection = NO;
    panel.prompt = @"Choose Folder";
    NSString *path = [message.body stringByExpandingTildeInPath];
    if (path.isAbsolutePath) panel.directoryURL = [NSURL fileURLWithPath:path isDirectory:YES];
    [panel beginSheetModalForWindow:desk.window completionHandler:^(NSModalResponse result) {
        reply(result == NSModalResponseOK ? panel.URL.path : nil, nil);
    }];
}
@end

#include "browser.inc"
@implementation Canvas
- (void)previewLocation:(id)sender {
    [self.window makeFirstResponder:self];
    [self evaluateJavaScript:@"window.previewLocation?.()" completionHandler:nil];
}

#include "keyboard.inc"
#include "smoke.inc"

- (void)toggleSidebar:(NSButton *)button {
    NSString *script = button.tag == 1 ? @"document.getElementById('toggle')?.click()"
                                        : @"document.getElementById('right')?.click()";
    [self evaluateJavaScript:script completionHandler:nil];
}

// The desk can pick the title bar's appearance and nothing else. Session panels
// and generated canvases are frames, so their messages are ignored.
- (void)userContentController:(WKUserContentController *)controller
      didReceiveScriptMessage:(WKScriptMessage *)message {
    NSDictionary *names = @{@"light": NSAppearanceNameAqua, @"dark": NSAppearanceNameDarkAqua};
    if (!message.frameInfo.isMainFrame || ![message.body isKindOfClass:NSString.class]) return;
    NSWindow *window = self.window;
    if (!window) return;
    BOOL lightPaper = [message.body isEqual:@"red-leader-light"];
    BOOL apricot = [message.body isEqual:@"flight-apricot"];
    if (apricot || lightPaper || [message.body isEqual:@"flight-manual"]) {
        if (!self.previousWindowColor) {
            self.previousWindowColor = window.backgroundColor;
            self.previousTransparentTitle = window.titlebarAppearsTransparent;
            self.previousTitleVisibility = window.titleVisibility;
        }
        window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
        window.backgroundColor = apricot ? [NSColor colorWithSRGBRed:0.984 green:0.941 blue:0.902 alpha:1] : lightPaper ? [NSColor colorWithSRGBRed:0.973 green:0.976 blue:0.973 alpha:1] : [NSColor colorWithSRGBRed:0.97 green:0.93 blue:0.85 alpha:1];
        window.titleVisibility = NSWindowTitleHidden;
        window.titlebarAppearsTransparent = YES;
        return;
    }
    if (!names[message.body] && ![message.body isEqual:@"system"]) return;
    if (self.previousWindowColor) {
        window.backgroundColor = self.previousWindowColor;
        window.titlebarAppearsTransparent = self.previousTransparentTitle;
        window.titleVisibility = self.previousTitleVisibility;
        self.previousWindowColor = nil;
    }
    if ([message.body isEqual:@"system"]) self.window.appearance = nil;
    else if (names[message.body]) self.window.appearance = [NSAppearance appearanceNamed:names[message.body]];
}

- (void)closeTab:(id)sender {
    [self evaluateJavaScript:@"closeActive()" completionHandler:nil];
}

- (void)reviewLast:(id)sender {
    [self evaluateJavaScript:@"reopenLast()" completionHandler:nil];
}

- (void)newWorkspace:(id)sender {
    [self evaluateJavaScript:@"openFromMenu('workspace')" completionHandler:nil];
}

- (void)newTab:(id)sender {
    [self evaluateJavaScript:@"openFromMenu('tab')" completionHandler:nil];
}

- (void)editTab:(id)sender {
    [self evaluateJavaScript:@"openFromMenu('edit')" completionHandler:nil];
}

- (void)nextTab:(id)sender {
    [self evaluateJavaScript:@"openFromMenu('next')" completionHandler:nil];
}

- (void)previousTab:(id)sender {
    [self evaluateJavaScript:@"openFromMenu('previous')" completionHandler:nil];
}

- (void)openSettings:(id)sender {
    [self evaluateJavaScript:@"openFromMenu('settings')" completionHandler:nil];
}

- (void)jumpToSession:(id)sender {
    (void)sender;
    [self evaluateJavaScript:@"document.getElementById('jump')?.click()" completionHandler:nil];
}

- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
 decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    BOOL allow = action.targetFrame.isMainFrame && [action.request.URL isEqual:self.page];
    if (action.targetFrame && !action.targetFrame.isMainFrame) {
        NSURL *target = action.request.URL;
        NSString *path = [@"/view/" stringByAppendingString:@(getenv("CANVAS_TOKEN"))];
        BOOL pane = [target.path rangeOfString:@"^/(pane|view)/[a-f0-9]{64}$"
                                       options:NSRegularExpressionSearch].location != NSNotFound;
        allow = [target.scheme isEqual:self.page.scheme] && [target.host isEqual:self.page.host] &&
                [target.port isEqual:self.page.port] && ([target.path isEqual:path] || pane);
    }
    decide(allow ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
@end

// Route standard shortcuts through the native first responder. The embedded
// page gets ordinary WebKit editing events, never a clipboard bridge.
static void install_edit_menu(void) {
    NSMenu *bar = NSApp.mainMenu;
    if (!bar) {
        bar = [NSMenu new];
        NSApp.mainMenu = bar;
    }
    // The bar can arrive with an application menu that has nothing in it.
    if (bar.numberOfItems == 0) [bar addItemWithTitle:@"Red Leader" action:NULL keyEquivalent:@""];
    NSMenuItem *first = [bar itemAtIndex:0];
    if (!first.submenu) first.submenu = [[NSMenu alloc] initWithTitle:@"Red Leader"];
    if ([first.submenu indexOfItemWithTarget:nil andAction:@selector(terminate:)] < 0)
        [first.submenu addItemWithTitle:@"Quit Red Leader" action:@selector(terminate:) keyEquivalent:@"q"];
    if (![bar itemWithTitle:@"Window"]) {
        NSMenu *window = [[NSMenu alloc] initWithTitle:@"Window"];
        [window addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
        [window addItemWithTitle:@"Minimize" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
        [window addItemWithTitle:@"Zoom" action:@selector(performZoom:) keyEquivalent:@""];
        [bar addItemWithTitle:@"Window" action:NULL keyEquivalent:@""].submenu = window;
        NSApp.windowsMenu = window;
    }
    if ([bar itemWithTitle:@"Edit"]) return;
    NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
    [edit addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    [bar addItemWithTitle:@"Edit" action:NULL keyEquivalent:@""].submenu = edit;
}

// AppKit owns the title bar. The controls can only click two fixed host buttons.
static void add_sidebar(NSWindow *window, Canvas *canvas, BOOL left, NSString *label) {
    NSImage *icon = [NSImage imageWithSystemSymbolName:left ? @"sidebar.left" : @"sidebar.right"
                             accessibilityDescription:label];
    NSButton *button = [NSButton buttonWithImage:icon target:canvas action:@selector(toggleSidebar:)];
    button.tag = left ? 1 : 2;
    button.bordered = NO;
    button.toolTip = label;
    button.frame = NSMakeRect(0, 0, 38, 26);
    NSTitlebarAccessoryViewController *item = [NSTitlebarAccessoryViewController new];
    item.layoutAttribute = left ? NSLayoutAttributeLeft : NSLayoutAttributeRight;
    item.view = button;
    // GPUI hides controllers added via addTitlebarAccessoryViewController for native tabs.
    [window insertTitlebarAccessoryViewController:item atIndex:window.titlebarAccessoryViewControllers.count];
}

// Tell the settings page which installed families are marked monospaced.
static void add_monospaced_fonts(WKUserContentController *controller) {
    NSFontManager *manager = NSFontManager.sharedFontManager;
    NSMutableArray *fonts = [NSMutableArray new];
    for (NSString *family in manager.availableFontFamilies) {
        BOOL mono = NO;
        for (NSArray *member in [manager availableMembersOfFontFamily:family])
            mono = mono || ([member[3] unsignedIntegerValue] & NSFixedPitchFontMask) != 0;
        if (mono) [fonts addObject:family];
    }
    NSData *json = [NSJSONSerialization dataWithJSONObject:fonts options:0 error:nil];
    if (!json) return;
    NSString *list = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
    [controller addUserScript:[[WKUserScript alloc]
        initWithSource:[NSString stringWithFormat:@"window.monospacedFonts=%@", list]
        injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
}

void attach_canvas(void *parent, const char *url, const char *left, const char *right, size_t previewLimit) {
    install_edit_menu();
    NSURL *icon = [NSBundle.mainBundle URLForResource:@"Red Leader" withExtension:@"icns"];
    if (icon) NSApp.applicationIconImage = [[NSImage alloc] initWithContentsOfURL:icon];
    NSView *host = (__bridge NSView *)parent;
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    config.defaultWebpagePreferences.allowsContentJavaScript = YES;
    Canvas *canvas = [[Canvas alloc] initWithFrame:host.bounds configuration:config];
    if (getenv("RUSTYCANVAS_DESK")) {
        add_monospaced_fonts(canvas.configuration.userContentController);
        [canvas.configuration.userContentController addScriptMessageHandler:canvas name:@"appearance"];
        if (@available(macOS 11.0, *)) {
            [canvas.configuration.userContentController addScriptMessageHandlerWithReply:[WorkspaceFolderPicker new]
                contentWorld:WKContentWorld.pageWorld name:@"chooseFolder"];
            BrowserHost *browser = [BrowserHost new];
            browser.desk = canvas;
            browser.limit = previewLimit;
            browser.pages = [NSMutableDictionary new];
            browser.recent = [NSMutableArray new];
            [canvas.configuration.userContentController addScriptMessageHandler:browser name:@"preview"];
            if (host.window) {
                add_sidebar(host.window, canvas, YES, @(left));
                add_sidebar(host.window, canvas, NO, @(right));
                WKUserScript *native = [[WKUserScript alloc] initWithSource:@"document.body.classList.add('native')"
                    injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES];
                [canvas.configuration.userContentController addUserScript:native];
            }
        }
        NSMenu *app = [NSApp.mainMenu itemAtIndex:0].submenu;
        [app insertItemWithTitle:@"Settings…" action:@selector(openSettings:) keyEquivalent:@"," atIndex:0].target = canvas;
        [app insertItem:NSMenuItem.separatorItem atIndex:1];
        NSMenu *file = [[NSMenu alloc] initWithTitle:@"File"];
        [file addItemWithTitle:@"New Workspace…" action:@selector(newWorkspace:) keyEquivalent:@"n"].target = canvas;
        [file addItemWithTitle:@"New Tab…" action:@selector(newTab:) keyEquivalent:@"t"].target = canvas;
        [file addItemWithTitle:@"Edit Tab…" action:@selector(editTab:) keyEquivalent:@"e"].target = canvas;
        [NSApp.mainMenu insertItemWithTitle:@"File" action:NULL keyEquivalent:@"" atIndex:1].submenu = file;
        [file addItemWithTitle:@"Open Local Preview…" action:@selector(previewLocation:) keyEquivalent:@"l"].target = canvas;
        NSMenu *edit = [NSApp.mainMenu itemWithTitle:@"Edit"].submenu;
        NSMenuItem *jump = [edit addItemWithTitle:@"Jump to Session" action:@selector(jumpToSession:) keyEquivalent:@"k"];
        jump.target = canvas;
        install_keyboard_menu(canvas);
        NSMenu *window = [NSApp.mainMenu itemWithTitle:@"Window"].submenu;
        NSMenuItem *close = [window itemWithTitle:@"Close"];
        close.title = @"Close Window";
        close.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
        NSMenuItem *tab = [window addItemWithTitle:@"Close Tab…" action:@selector(closeTab:) keyEquivalent:@"w"];
        tab.target = canvas;
        NSMenuItem *last = [window addItemWithTitle:@"Review Last Closed Tab" action:@selector(reviewLast:) keyEquivalent:@"t"];
        last.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
        last.target = canvas;
        NSMenuItem *next = [window addItemWithTitle:@"Next Tab" action:@selector(nextTab:) keyEquivalent:@"\t"];
        next.keyEquivalentModifierMask = NSEventModifierFlagControl;
        next.target = canvas;
        NSMenuItem *previous = [window addItemWithTitle:@"Previous Tab" action:@selector(previousTab:) keyEquivalent:@"\x19"];
        previous.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagShift;
        previous.target = canvas;
    }
    canvas.page = [NSURL URLWithString:[NSString stringWithUTF8String:url]];
    canvas.navigationDelegate = canvas;
    canvas.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [host addSubview:canvas];
    // GPUI sees arrows and other function keys before the view that has the
    // keyboard, and turns them into control characters. Deliver them directly.
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        NSResponder *target = host.window.isKeyWindow ? host.window.firstResponder : nil;
        BOOL ours = [target isKindOfClass:NSView.class] && target != host && [(NSView *)target isDescendantOf:host];
        NSEventModifierFlags flags = event.modifierFlags;
        if (handle_panel_key(canvas, event)) return nil;
        if (!ours || !(flags & NSEventModifierFlagFunction) || flags & NSEventModifierFlagCommand) return event;
        [target keyDown:event];
        return nil;
    }];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:canvas.page];
    [request setValue:@(getenv("CANVAS_TOKEN")) forHTTPHeaderField:@"X-Workspace"];
    [canvas loadRequest:request];
}
