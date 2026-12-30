- (NSString *)previewFocusArgument {
    NSResponder *target = self.window.firstResponder;
    BOOL page = [target isKindOfClass:NSView.class] && ![(NSView *)target isDescendantOf:self];
    return page ? @"true" : @"false";
}

- (void)moveFocus:(id)sender {
    NSString *script = [NSString stringWithFormat:@"panelNavigation.chooseFocus(%@)", self.previewFocusArgument];
    [self evaluateJavaScript:script completionHandler:nil];
}

- (void)keyboardHelp:(id)sender {
    NSString *script = [NSString stringWithFormat:@"panelNavigation.showHelp(%@)", self.previewFocusArgument];
    [self evaluateJavaScript:script completionHandler:nil];
}

- (void)canvasTab:(NSMenuItem *)sender {
    [self changeCanvasTab:sender.tag < 0];
}

- (void)changeCanvasTab:(BOOL)previous {
    [self evaluateJavaScript:previous ? @"panelNavigation.canvasTab(-1)" : @"panelNavigation.canvasTab(1)" completionHandler:nil];
}

- (void)chooseLayout:(NSMenuItem *)sender {
    // The tag is a single ASCII mnemonic supplied by the trusted desk.
    NSString *script = [NSString stringWithFormat:@"layouts.open(%@,%@)",
        sender.tag ? [NSString stringWithFormat:@"String.fromCharCode(%ld)", (long)sender.tag] : @"''",
        self.previewFocusArgument];
    [self evaluateJavaScript:script completionHandler:nil];
}

static void install_keyboard_menu(Canvas *canvas) {
    canvas.layoutMenu = [[NSMenu alloc] initWithTitle:@"Layout"];
    [NSApp.mainMenu addItemWithTitle:@"Layout" action:NULL keyEquivalent:@""].submenu = canvas.layoutMenu;
    NSMenuItem *layouts = [canvas.layoutMenu addItemWithTitle:@"Choose Layout…" action:@selector(chooseLayout:) keyEquivalent:@"L"];
    layouts.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    layouts.target = canvas;
    NSMenu *focus = [[NSMenu alloc] initWithTitle:@"Focus"];
    [NSApp.mainMenu addItemWithTitle:@"Focus" action:NULL keyEquivalent:@""].submenu = focus;
    NSMenuItem *move = [focus addItemWithTitle:@"Move Focus…" action:@selector(moveFocus:) keyEquivalent:@"F"];
    move.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    move.target = canvas;
    for (NSString *key in @[@"{", @"}"]) {
        BOOL previous = [key isEqual:@"{"];
        NSMenuItem *item = [focus addItemWithTitle:previous ? @"Previous Canvas Tab" : @"Next Canvas Tab"
                                             action:@selector(canvasTab:) keyEquivalent:key];
        item.tag = previous ? -1 : 1;
        item.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
        item.target = canvas;
    }
    [focus addItem:NSMenuItem.separatorItem];
    [focus addItemWithTitle:@"Keyboard Help…" action:@selector(keyboardHelp:) keyEquivalent:@"/"].target = canvas;
}

// Control-Tab can enter AppKit's key-view loop before menu dispatch.
static BOOL handle_panel_key(Canvas *canvas, NSEvent *event) {
    if (!canvas.layoutMenu || event.window != canvas.window || canvas.window.attachedSheet) return NO;
    NSEventModifierFlags mods = event.modifierFlags & (NSEventModifierFlagShift | NSEventModifierFlagControl |
                                                       NSEventModifierFlagOption | NSEventModifierFlagCommand);
    if (event.keyCode == kVK_Tab && (mods & ~NSEventModifierFlagShift) == NSEventModifierFlagControl) {
        if (mods & NSEventModifierFlagShift) [canvas previousTab:nil];
        else [canvas nextTab:nil];
        return YES;
    }
    if (mods != (NSEventModifierFlagCommand | NSEventModifierFlagShift)) return NO;
    if (event.keyCode != kVK_ANSI_LeftBracket && event.keyCode != kVK_ANSI_RightBracket) return NO;
    [canvas changeCanvasTab:event.keyCode == kVK_ANSI_LeftBracket];
    return YES;
}
