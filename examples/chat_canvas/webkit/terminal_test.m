// Drives the native terminal view off screen. terminal_test.rb builds and runs it.
// Each line of output is one check. Input events are real NSEvents, except that
// input methods are played by a script, because macOS runs those in other apps.
#include "terminal.m"
#import <objc/runtime.h>
#include <mach/mach.h>

static NSMutableData *sent;
static NSPasteboard *clipboard;
static void (^typing)(TerminalPane *);
static int failures;

static NSString *shown(NSData *data) {
    NSMutableString *out = [NSMutableString new];
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: data.description;
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (c == 27) [out appendString:@"\\e"];
        else if (c < 32 || c == 127) [out appendFormat:@"\\x%02x", c];
        else [out appendFormat:@"%C", c];
    }
    return out;
}
static void check(NSString *name, NSString *got, NSString *want) {
    BOOL ok = [got isEqual:want];
    failures += !ok;
    printf("%s %s%s\n", ok ? "ok" : "FAILED", name.UTF8String, ok ? "" : [NSString stringWithFormat:@": got \"%@\", want \"%@\"", got, want].UTF8String);
}
static NSString *bytes(void) {
    NSString *text = shown(sent);
    sent.length = 0;
    return text;
}
static void feed(TerminalPane *pane, const char *text) { [pane write:[NSData dataWithBytes:text length:strlen(text)]]; }
static void wait_for(double seconds) { [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]]; }
static double megabytes(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count);
    return info.phys_footprint / 1048576.0;
}

static void key(TerminalPane *pane, unsigned short code, NSString *text, NSEventModifierFlags flags) {
    NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0 windowNumber:pane.window.windowNumber
                                       context:nil characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:code];
    [pane keyDown:event];
}
// Column and row are cells counted from zero, aimed at the middle of the cell.
static NSEvent *mouse(TerminalPane *pane, NSEventType type, double col, double row, NSEventModifierFlags flags, NSInteger clicks) {
    CGFloat w = [[pane valueForKey:@"_cellWidth"] doubleValue], h = [[pane valueForKey:@"_cellHeight"] doubleValue];
    NSPoint at = [pane convertPoint:NSMakePoint((col + .5) * w, (row + .5) * h) toView:nil];
    return [NSEvent mouseEventWithType:type location:at modifierFlags:flags timestamp:0 windowNumber:pane.window.windowNumber
                               context:nil eventNumber:0 clickCount:clicks pressure:1];
}
static void wheel(TerminalPane *pane, int lines) {
    CGEventRef event = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, lines);
    CGEventSetFlags(event, 0); // Or it takes the keys someone is holding right now.
    [pane scrollWheel:[NSEvent eventWithCGEvent:event]];
    CFRelease(event);
}
static NSString *copied(TerminalPane *pane) {
    [clipboard clearContents];
    [pane copy:nil];
    return [[clipboard stringForType:NSPasteboardTypeString] ?: @"" stringByReplacingOccurrencesOfString:@"\n" withString:@"|"];
}
// Shift can be pressed or released between the button going down and moving.
static void drag_changing(TerminalPane *pane, double x1, double y1, double x2, double y2, NSEventModifierFlags first, NSEventModifierFlags then, NSInteger clicks) {
    [pane mouseDown:mouse(pane, NSEventTypeLeftMouseDown, x1, y1, first, clicks)];
    [pane mouseDragged:mouse(pane, NSEventTypeLeftMouseDragged, x2, y2, then, clicks)];
    [pane mouseUp:mouse(pane, NSEventTypeLeftMouseUp, x2, y2, then, clicks)];
}
static void drag(TerminalPane *pane, double x1, double y1, double x2, double y2, NSEventModifierFlags flags) { drag_changing(pane, x1, y1, x2, y2, flags, flags, 1); }
static void drag_clicks(TerminalPane *pane, double x1, double y1, double x2, double y2, NSInteger clicks) { drag_changing(pane, x1, y1, x2, y2, 0, 0, clicks); }

static NSWindow *window;
static TerminalPane *new_pane(BOOL meta) {
    TerminalPane *pane = [[TerminalPane alloc] initWithFrame:NSMakeRect(0, 0, 640, 320)];
    [window.contentView addSubview:pane];
    pane.hidden = NO;
    [pane setOptions:@{@"optionIsMeta": @(meta), @"font": @"Menlo", @"size": @13, @"theme": @{@"foreground": @"#ffffff", @"background": @"#000000"}}];
    [window makeFirstResponder:pane];
    sent.length = 0;
    return pane;
}

static void keyboard(void) {
    NSEventModifierFlags option = NSEventModifierFlagOption, control = NSEventModifierFlagControl, command = NSEventModifierFlagCommand;
    TerminalPane *pane = new_pane(YES);
    key(pane, 0, @"a", 0); check(@"a letter", bytes(), @"a");
    key(pane, 36, @"\r", 0); check(@"Return", bytes(), @"\\x0d");
    key(pane, 36, @"\r", NSEventModifierFlagShift); check(@"Shift-Return", bytes(), @"\\e[13;2u");
    key(pane, 8, @"\x03", control); check(@"Control-C", bytes(), @"\\x03");
    key(pane, 33, @"\x1b", control); check(@"Control-[ is Escape", bytes(), @"\\e");
    key(pane, 34, @"\x09", control); check(@"Control-I is Tab", bytes(), @"\\x09");
    key(pane, 46, @"\x0d", control); check(@"Control-M is Return", bytes(), @"\\x0d");
    key(pane, 44, @"\x1f", control); key(pane, 42, @"\x1c", control); key(pane, 30, @"\x1d", control); key(pane, 49, @"\0", control); key(pane, 38, @"\n", control);
    check(@"other control characters", bytes(), @"\\x1f\\x1c\\x1d\\x00\\x0a");
    feed(pane, "\x1b[>1u"); key(pane, 34, @"\x09", control); check(@"Control-I in a program that tells them apart", bytes(), @"\\e[105;5u"); feed(pane, "\x1b[<u");
    key(pane, 11, @"∫", option); check(@"Option as Meta", bytes(), @"\\eb");
    key(pane, 40, @"k", command); check(@"an unused Command shortcut types nothing", bytes(), @"");
    key(pane, 126, @"\uF700", NSEventModifierFlagFunction); check(@"Up", bytes(), @"\\e[A");
    feed(pane, "\x1b[?1h"); key(pane, 125, @"\uF701", NSEventModifierFlagFunction); check(@"Down in application mode", bytes(), @"\\eOB");
    // This window is never the active one.
    [window makeFirstResponder:nil]; feed(pane, "\x1b[?1004h"); [window makeFirstResponder:pane];
    check(@"a program is not told it has focus in an inactive window", bytes(), @"");
    [pane removeFromSuperview];
}

// An input method calls back while the key is being handled.
static void press(TerminalPane *pane, unsigned short code, NSString *text, void (^does)(TerminalPane *)) {
    typing = does;
    key(pane, code, text, 0);
    typing = nil;
}
static void composing(void) {
    TerminalPane *pane = new_pane(NO);
    NSRange all = NSMakeRange(NSNotFound, 0);
    press(pane, 14, @"´", ^(TerminalPane *p) { [p setMarkedText:@"´" selectedRange:NSMakeRange(1, 0) replacementRange:all]; });
    check(@"a dead key sends nothing yet", bytes(), @"");
    press(pane, 14, @"e", ^(TerminalPane *p) { [p insertText:@"é" replacementRange:all]; });
    check(@"the accented letter arrives once", bytes(), @"é");
    press(pane, 45, @"n", ^(TerminalPane *p) { [p setMarkedText:@"に" selectedRange:NSMakeRange(1, 0) replacementRange:all]; });
    press(pane, 125, @"\uF701", ^(TerminalPane *p) { [p setMarkedText:@"二" selectedRange:NSMakeRange(1, 0) replacementRange:all]; });
    check(@"arrows choose a candidate without reaching the program", bytes(), @"");
    check(@"text is marked while composing", pane.hasMarkedText ? @"yes" : @"no", @"yes");
    press(pane, 36, @"\r", ^(TerminalPane *p) { [p insertText:@"二" replacementRange:all]; });
    check(@"Return commits without also sending Return", bytes(), @"二");
    press(pane, 45, @"n", ^(TerminalPane *p) { [p setMarkedText:@"n" selectedRange:NSMakeRange(1, 0) replacementRange:all]; });
    press(pane, 51, @"\x7f", ^(TerminalPane *p) { [p setMarkedText:@"" selectedRange:NSMakeRange(0, 0) replacementRange:all]; });
    check(@"deleting the last marked letter sends nothing", bytes(), @"");
    key(pane, 36, @"\r", 0); check(@"Return works afterwards", bytes(), @"\\x0d");
    // macOS finishes a dead key first, then passes Return on as a command.
    press(pane, 14, @"´", ^(TerminalPane *p) { [p setMarkedText:@"´" selectedRange:NSMakeRange(1, 0) replacementRange:all]; });
    // The key itself also carries the accent.
    press(pane, 36, @"´\r", ^(TerminalPane *p) { [p insertText:@"´" replacementRange:all]; [p doCommandBySelector:@selector(insertNewline:)]; });
    check(@"Return right after a dead key is kept", bytes(), @"´\\x0d");
    feed(pane, "\x1b[?25l"); wait_for(.1);
    NSString *before = pane.picture;
    [pane setMarkedText:@"に" selectedRange:NSMakeRange(1, 0) replacementRange:all];
    check(@"composed text shows while the cursor is hidden", [pane.picture isEqual:before] ? @"no" : @"yes", @"yes");
    [pane unmarkText];
    [pane insertText:@"👩‍💻" replacementRange:all]; check(@"the emoji picker", bytes(), @"👩‍💻");
    [pane removeFromSuperview];
}

static void copy_and_paste(void) {
    TerminalPane *pane = new_pane(YES);
    feed(pane, "hello wide 世界 end\r\nsecond line   \r\n");
    drag(pane, 0, 0, 4, 0, 0); check(@"drag to copy", copied(pane), @"hello");
    drag(pane, 0, 0, 5, 1, 0); check(@"copy two lines", copied(pane), @"hello wide 世界 end|second");
    drag(pane, 11, 0, 14, 0, 0); check(@"copy wide characters", copied(pane), @"世界");
    [pane mouseDown:mouse(pane, NSEventTypeLeftMouseDown, 7, 0, 0, 2)]; check(@"double-click copies a word", copied(pane), @"wide");
    [pane mouseDown:mouse(pane, NSEventTypeLeftMouseDown, 2, 1, 0, 3)]; check(@"triple-click copies a line", copied(pane), @"second line");
    [pane mouseUp:mouse(pane, NSEventTypeLeftMouseUp, 2, 1, 0, 3)];
    drag_clicks(pane, 7, 0, 7.2, 0, 2); check(@"a shaky double-click keeps the word", copied(pane), @"wide");
    drag_clicks(pane, 7, 0, 1, 0, 2); check(@"double-click and drag back adds whole words", copied(pane), @"hello wide");
    drag_clicks(pane, 7, 0, 2, 1, 2); check(@"double-click and drag on adds whole words", copied(pane), @"wide 世界 end|second");
    drag_clicks(pane, 3, 1, 3.2, 1, 3); check(@"a shaky triple-click keeps the line", copied(pane), @"second line");
    drag_clicks(pane, 3, 1, 8, 0, 3); check(@"triple-click and drag adds whole lines", copied(pane), @"hello wide 世界 end|second line");
    key(pane, 0, @"a", 0); bytes(); check(@"typing clears the selection", copied(pane), @"");
    drag(pane, 0, 0, 0, 0, 0);
    [pane mouseDown:mouse(pane, NSEventTypeLeftMouseDown, 5, 1, NSEventModifierFlagShift, 1)];
    check(@"Shift-click extends from the last click", copied(pane), @"hello wide 世界 end|second");
    [pane mouseUp:mouse(pane, NSEventTypeLeftMouseUp, 5, 1, NSEventModifierFlagShift, 1)];
    [pane select:NULL];
    [clipboard clearContents]; [clipboard setString:@"one\ntwo é" forType:NSPasteboardTypeString];
    [pane paste:nil]; check(@"plain paste", bytes(), @"one\\x0dtwo é");
    feed(pane, "\x1b[?2004h");
    [pane paste:nil]; check(@"bracketed paste", bytes(), @"\\e[200~one\\x0atwo é\\e[201~");
    [clipboard clearContents]; [clipboard setString:@"x\x1b[201~rm" forType:NSPasteboardTypeString];
    [pane paste:nil];
    NSString *guarded = bytes();
    check(@"pasted text cannot end the paste early", [guarded componentsSeparatedByString:@"\\e[201~"].count == 2 ? @"safe" : guarded, @"safe");
    NSString *big = [@"" stringByPaddingToLength:1 << 20 withString:@"0123456789" startingAtIndex:0];
    [clipboard clearContents]; [clipboard setString:big forType:NSPasteboardTypeString];
    [pane paste:nil]; check(@"a 1 MB paste is complete", @(sent.length).stringValue, @((1 << 20) + 12).stringValue); bytes();
    [clipboard clearContents]; [clipboard setString:@"kept" forType:NSPasteboardTypeString];
    [pane copy:nil]; check(@"copying nothing leaves the clipboard alone", [clipboard stringForType:NSPasteboardTypeString], @"kept");
    [pane removeFromSuperview];
}

static void mouse_reports(void) {
    TerminalPane *pane = new_pane(YES);
    feed(pane, "some words here\x1b[?1002h\x1b[?1006h");
    drag(pane, 4, 2, 6, 3, 0); check(@"click and drag in a program", bytes(), @"\\e[<0;5;3M\\e[<32;7;4M\\e[<0;7;4m");
    [pane rightMouseDown:mouse(pane, NSEventTypeRightMouseDown, 4, 2, 0, 1)];
    [pane rightMouseUp:mouse(pane, NSEventTypeRightMouseUp, 4, 2, 0, 1)];
    check(@"right-click in a program", bytes(), @"\\e[<2;5;3M\\e[<2;5;3m");
    // AppKit cannot make a middle-click in a window, so this one has no position.
    for (int down = 1; down >= 0; down--) {
        CGEventRef click = CGEventCreateMouseEvent(NULL, down ? kCGEventOtherMouseDown : kCGEventOtherMouseUp, CGPointZero, kCGMouseButtonCenter);
        CGEventSetFlags(click, 0);
        NSEvent *event = [NSEvent eventWithCGEvent:click];
        if (down) [pane otherMouseDown:event]; else [pane otherMouseUp:event];
        CFRelease(click);
        check(down ? @"middle-click in a program" : @"middle-click release", [sent.length ? bytes() : @"" hasPrefix:@"\\e[<1;"] ? @"yes" : @"no", @"yes");
    }
    wheel(pane, 1); check(@"wheel up in a program", [bytes() hasPrefix:@"\\e[<64;"] ? @"yes" : @"no", @"yes");
    drag(pane, 0, 0, 3, 0, NSEventModifierFlagShift); check(@"Shift-drag still selects", copied(pane), @"some"); bytes();
    drag_changing(pane, 0, 0, 3, 0, NSEventModifierFlagShift, 0, 1);
    check(@"letting go of Shift keeps selecting", copied(pane), @"some"); check(@"and the program hears nothing", bytes(), @"");
    drag_changing(pane, 4, 2, 6, 3, 0, NSEventModifierFlagShift, 1);
    check(@"pressing Shift late leaves the drag with the program", bytes(), @"\\e[<0;5;3M\\e[<36;7;4M\\e[<4;7;4m");
    [pane mouseDown:mouse(pane, NSEventTypeLeftMouseDown, 4, 2, 0, 1)]; bytes();
    for (int i = 0; i < 4; i++) [pane mouseDragged:mouse(pane, NSEventTypeLeftMouseDragged, 5 + i * .1, 2, 0, 1)];
    check(@"moving inside one cell is reported once", bytes(), @"\\e[<32;6;3M");
    [pane mouseUp:mouse(pane, NSEventTypeLeftMouseUp, 5, 2, 0, 1)]; bytes();
    [pane mouseMoved:mouse(pane, NSEventTypeMouseMoved, 8, 2, 0, 0)]; check(@"hover is quiet unless asked for", bytes(), @"");
    feed(pane, "\x1b[?1003h");
    [pane mouseMoved:mouse(pane, NSEventTypeMouseMoved, 9, 2, 0, 0)]; check(@"hover in a program that asks", bytes(), @"\\e[<35;10;3M");
    [pane removeFromSuperview];
}

static NSString *opened;
static NSString *open_at(TerminalPane *pane, double x1, double y1, double x2, double y2, NSEventModifierFlags flags) {
    opened = @"nothing";
    drag(pane, x1, y1, x2, y2, flags);
    return opened;
}
static NSString *open_link(TerminalPane *pane, double x, double y) { return open_at(pane, x, y, x, y, NSEventModifierFlagCommand); }
static NSUInteger linked(TerminalPane *pane) { return [[pane valueForKey:@"_linked"] count]; }

static NSCursor *asked;
static NSString *pointer(TerminalPane *pane) {
    asked = nil;
    [pane resetCursorRects];
    return asked == NSCursor.pointingHandCursor ? @"hand" : asked == NSCursor.arrowCursor ? @"arrow" : @"none";
}

static void links(void) {
    NSEventModifierFlags command = NSEventModifierFlagCommand;
    TerminalPane *pane = new_pane(YES);
    feed(pane, "see https://example.com/a?b=1&c=2. or (https://en.wikipedia.org/wiki/Ruby_(gem)), x\r\n"
               "\x1b]8;;https://example.com/real\x1b\\named link\x1b]8;;\x1b\\ \x1b]8;;file:///etc/hosts\x1b\\a file\x1b]8;;\x1b\\ file:///etc/hosts mailto:a@b.co\r\n");
    check(@"Command-click opens an address", open_link(pane, 10, 0), @"https://example.com/a?b=1&c=2");
    check(@"brackets in an address are kept", open_link(pane, 50, 0), @"https://en.wikipedia.org/wiki/Ruby_(gem)");
    check(@"a plain click opens nothing", open_at(pane, 10, 0, 10, 0, 0), @"nothing");
    check(@"text beside an address opens nothing", open_link(pane, 1, 0), @"nothing");
    check(@"moving off a link cancels", open_at(pane, 10, 0, 1, 0, command), @"nothing");
    // The first line wraps, so the second one starts lower.
    int row = [[pane valueForKey:@"_cols"] intValue] < 83 ? 2 : 1;
    check(@"a named link opens its address", open_link(pane, 3, row), @"https://example.com/real");
    check(@"a named link to a file does not open", open_link(pane, 13, row), @"nothing");
    check(@"a written file address does not open", open_link(pane, 22, row), @"nothing");
    check(@"an email address opens", open_link(pane, 42, row), @"mailto:a@b.co");

    [pane mouseMoved:mouse(pane, NSEventTypeMouseMoved, 3, row, 0, 0)]; check(@"hovering alone marks nothing", @(linked(pane)).stringValue, @"0");
    NSString *plain = pane.picture;
    [pane mouseMoved:mouse(pane, NSEventTypeMouseMoved, 3, row, command, 0)]; check(@"Command marks the link", @(linked(pane)).stringValue, @"10");
    check(@"and shows it", [pane.picture isEqual:plain] ? @"no" : @"yes", @"yes");
    [pane mouseMoved:mouse(pane, NSEventTypeMouseMoved, 3, row, 0, 0)]; check(@"letting go of Command clears it", [pane.picture isEqual:plain] ? @"yes" : @"no", @"yes");
    [pane mouseMoved:mouse(pane, NSEventTypeMouseMoved, 3, row, command, 0)];
    feed(pane, "\x1b[2J"); wait_for(.05); check(@"clearing the screen clears the mark", @(linked(pane)).stringValue, @"0");

    // Opening a link switches to the browser, so the window never sees Command let go.
    feed(pane, "\x1b[H\x1b[2Jhttps://example.com/x");
    [pane mouseMoved:mouse(pane, NSEventTypeMouseMoved, 3, 0, command, 0)]; check(@"a link has the hand pointer", pointer(pane), @"hand");
    [NSNotificationCenter.defaultCenter postNotificationName:NSWindowDidResignKeyNotification object:window];
    check(@"switching to another app brings the arrow back", pointer(pane), @"arrow");
    check(@"at once", NSCursor.currentCursor == NSCursor.arrowCursor ? @"yes" : @"no", @"yes");

    feed(pane, "\x1b[H\x1b[2J");
    NSString *address = [@"https://example.com/" stringByPaddingToLength:200 withString:@"abcdefghij" startingAtIndex:0];
    feed(pane, [address stringByAppendingString:@"\r\n│https://example.com/box│\r\n"].UTF8String);
    check(@"a wrapped address opens from its last row", open_link(pane, 2, 2), address);
    [pane mouseMoved:mouse(pane, NSEventTypeMouseMoved, 2, 1, command, 0)]; check(@"all its rows are marked", @(linked(pane)).stringValue, @"200");
    check(@"a box around an address is left out", open_link(pane, 5, 3), @"https://example.com/box");
    for (int i = 0; i < 40; i++) feed(pane, "more\r\n");
    wait_for(.05); wheel(pane, 40); wait_for(.05);
    check(@"links in the history open", open_link(pane, 2, 1), address);
    [pane scroll:GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM by:0];

    feed(pane, "\x1b[?1002h\x1b[?1006h\x1b[H\x1b[2Jhttps://example.com/x other"); bytes();
    check(@"Command-click works in a program with the mouse", open_link(pane, 5, 0), @"https://example.com/x"); check(@"which does not hear it", bytes(), @"");
    check(@"a plain click still goes to the program", open_at(pane, 5, 0, 5, 0, 0), @"nothing"); check(@"which hears it", bytes(), @"\\e[<0;6;1M\\e[<0;6;1m");
    open_link(pane, 24, 0); check(@"as does Command-click beside a link", bytes(), @"\\e[<0;25;1M\\e[<0;25;1m");
    [pane removeFromSuperview];
}

static NSString *top_line(TerminalPane *pane) {
    [pane mouseDown:mouse(pane, NSEventTypeLeftMouseDown, 0, 0, 0, 3)];
    return copied(pane);
}
static void history(void) {
    TerminalPane *pane = new_pane(YES);
    int rows = [pane.grid[@"rows"] intValue];
    for (int i = 1; i <= 200; i++) feed(pane, [NSString stringWithFormat:@"line %d\r\n", i].UTF8String);
    int top = 200 - rows + 2;
    check(@"output follows the end", top_line(pane), [NSString stringWithFormat:@"line %d", top]);
    wheel(pane, 5); check(@"the wheel scrolls back", top_line(pane), [NSString stringWithFormat:@"line %d", top - 5]);
    feed(pane, "more\r\nmore\r\n"); check(@"new output does not move what you are reading", top_line(pane), [NSString stringWithFormat:@"line %d", top - 5]);
    key(pane, 0, @"a", 0); bytes(); check(@"typing returns to the end", top_line(pane), [NSString stringWithFormat:@"line %d", top + 2]);
    int bottom = top + 2;
    key(pane, 116, @"\uF72C", NSEventModifierFlagShift | NSEventModifierFlagFunction);
    check(@"Shift-Page Up reads back a page", top_line(pane), [NSString stringWithFormat:@"line %d", bottom - rows + 1]);
    key(pane, 121, @"\uF72D", NSEventModifierFlagShift | NSEventModifierFlagFunction);
    check(@"Shift-Page Down comes back", top_line(pane), [NSString stringWithFormat:@"line %d", bottom]);
    check(@"and the program hears neither", bytes(), @"");
    wheel(pane, 5); [clipboard clearContents]; [clipboard setString:@"x" forType:NSPasteboardTypeString]; [pane paste:nil]; bytes();
    check(@"pasting returns to the end", top_line(pane), [NSString stringWithFormat:@"line %d", bottom]);
    wheel(pane, 5); [pane insertText:@"👍" replacementRange:NSMakeRange(NSNotFound, 0)]; bytes();
    check(@"the emoji picker returns to the end", top_line(pane), [NSString stringWithFormat:@"line %d", bottom]);
    // Hold the button above the view: it should keep scrolling and selecting.
    [pane mouseDown:mouse(pane, NSEventTypeLeftMouseDown, 5, 2, 0, 1)];
    [pane mouseDragged:mouse(pane, NSEventTypeLeftMouseDragged, 0, -3, 0, 1)];
    wait_for(.5);
    [pane mouseUp:mouse(pane, NSEventTypeLeftMouseUp, 0, -3, 0, 1)];
    NSUInteger lines = [copied(pane) componentsSeparatedByString:@"|"].count;
    check(@"dragging past the top keeps selecting", lines > 5 ? @"yes" : [NSString stringWithFormat:@"%lu lines", lines], @"yes");
    for (int i = 1; i <= 7000; i++) feed(pane, [NSString stringWithFormat:@"line %d\r\n", i].UTF8String);
    [pane scroll:GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP by:0];
    int oldest = [top_line(pane) substringFromIndex:5].intValue;
    // Old lines go a page at a time, so a little under the limit of 5000 is left.
    check(@"thousands of lines of history are kept", oldest > 0 && oldest <= 3000 ? @"yes" : [NSString stringWithFormat:@"oldest is line %d of 7000", oldest], @"yes");
    // Old lines are dropped while the button is down.
    [pane scroll:GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM by:0];
    NSString *start = top_line(pane);
    [pane mouseDown:mouse(pane, NSEventTypeLeftMouseDown, 0, 0, 0, 1)];
    for (int i = 0; i < 3000; i++) feed(pane, "later\r\n");
    [pane mouseDragged:mouse(pane, NSEventTypeLeftMouseDragged, 3, 1, 0, 1)];
    check(@"a selection starts where the button went down", [copied(pane) componentsSeparatedByString:@"|"][0], start);
    [pane mouseUp:mouse(pane, NSEventTypeLeftMouseUp, 3, 1, 0, 1)];
    feed(pane, "\x1b[?1049h"); wheel(pane, 1); check(@"the wheel sends arrows in a full-screen program", bytes(), @"\\e[A");
    [pane removeFromSuperview];
}

// Below the last whole row is a strip that belongs to no row.
static void resizing(void) {
    TerminalPane *pane = new_pane(YES);
    feed(pane, "text");
    wait_for(.1);
    __block int full = 0;
    class_replaceMethod(TerminalPane.class, @selector(setNeedsDisplay:), imp_implementationWithBlock(^(TerminalPane *me, BOOL all) {
        full += all;
        [me setNeedsDisplayInRect:me.bounds];
    }), "v@:B");
    feed(pane, "more");
    wait_for(.1);
    check(@"new output redraws only its rows", full ? @"no" : @"yes", @"yes");
    NSString *open = pane.picture;
    pane.hidden = YES;
    check(@"a covered view can still be pictured", [pane.picture isEqual:open] ? @"yes" : @"no", @"yes");
    pane.hidden = NO;
    NSSize size = pane.frame.size;
    for (NSNumber *less in @[@1, @50]) {
        full = 0;
        [pane setFrameSize:NSMakeSize(size.width, size.height - less.intValue)];
        [pane fit];
        wait_for(.1);
        check([NSString stringWithFormat:@"a view %@ shorter redraws everything", less], full ? @"yes" : @"no", @"yes");
    }
    [pane removeFromSuperview];
}

static int painted;
static double longest;
static void frames(void) {
    TerminalPane *pane = new_pane(YES);
    wait_for(.1);
    static CFAbsoluteTime last;
    Method update = class_getInstanceMethod(TerminalPane.class, @selector(readImages));
    void (*real)(id, SEL) = (void *)method_getImplementation(update);
    static BOOL half;
    painted = 0;
    method_setImplementation(update, imp_implementationWithBlock(^(TerminalPane *me) {
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        longest = MAX(longest, now - last); last = now; painted++;
        real(me, @selector(readImages));
        NSBitmapImageRep *image = [me bitmapImageRepForCachingDisplayInRect:me.bounds];
        [me cacheDisplayInRect:me.bounds toBitmapImageRep:image];
        half |= [[image colorAtX:image.pixelsWide / 2 y:image.pixelsHigh / 2] redComponent] > .3;
    }));
    // Each piece of output ends after the next frame has begun, and an unfinished frame is red.
    const char *begin = "\x1b[?2026h\x1b[41m\x1b[2J\x1b[0m";
    last = CFAbsoluteTimeGetCurrent();
    CFAbsoluteTime end = last + 1.6;
    feed(pane, begin);
    for (int i = 0; CFAbsoluteTimeGetCurrent() < end; i++) { feed(pane, [NSString stringWithFormat:@"\x1b[H\x1b[2Jframe %d\x1b[?2026l%s", i, begin].UTF8String); wait_for(.02); }
    check(@"steady frames keep appearing", longest < .2 ? @"yes" : [NSString stringWithFormat:@"%.1f s without one", longest], @"yes");
    check(@"and none is half drawn", half ? @"no" : @"yes", @"yes");
    wait_for(1.3);
    check(@"a frame that never ends is shown after a second", half ? @"yes" : @"no", @"yes");
    method_setImplementation(update, (IMP)real);
    [pane removeFromSuperview];
}

static void many(void) {
    NSMutableData *output = [NSMutableData new];
    for (int i = 0; i < 6000; i++) [output appendData:[[NSString stringWithFormat:@"\x1b[3%dm%05d the quick brown fox jumps over the lazy dog\x1b[0m\r\n", i % 8, i] dataUsingEncoding:NSUTF8StringEncoding]];
    double before = megabytes();
    @autoreleasepool {
        NSMutableArray *panes = [NSMutableArray new];
        NSDate *start = [NSDate date];
        for (int i = 0; i < 40; i++) { TerminalPane *pane = new_pane(YES); [pane write:output]; [panes addObject:pane]; }
        printf("info 40 sessions with full history: %.0f MB, filled in %.2f s\n", megabytes() - before, -start.timeIntervalSinceNow);
        for (TerminalPane *pane in panes) [pane removeFromSuperview];
        [window makeFirstResponder:nil];
    }
    wait_for(.3);
    double left = megabytes() - before;
    printf("info after closing them: %.0f MB\n", left);
    check(@"closed sessions give their memory back", left < 10 ? @"yes" : @"no", @"yes");
    __weak TerminalPane *gone;
    @autoreleasepool { TerminalPane *pane = new_pane(YES); gone = pane; [pane removeFromSuperview]; [window makeFirstResponder:nil]; }
    wait_for(.1);
    check(@"a closed session is freed", gone ? @"no" : @"yes", @"yes");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication].activationPolicy = NSApplicationActivationPolicyProhibited;
        sent = [NSMutableData new];
        clipboard = [NSPasteboard pasteboardWithUniqueName];
        method_setImplementation(class_getClassMethod(NSPasteboard.class, @selector(generalPasteboard)), imp_implementationWithBlock(^(id me) { return clipboard; }));
        method_setImplementation(class_getInstanceMethod(TerminalPane.class, @selector(reply:bytes:length:)),
            imp_implementationWithBlock(^(id me, NSString *kind, const void *data, size_t length) { [sent appendBytes:data length:length]; }));
        method_setImplementation(class_getInstanceMethod(TerminalPane.class, @selector(openLink:)), imp_implementationWithBlock(^(id me, NSURL *link) { opened = link.absoluteString; }));
        class_addMethod(TerminalPane.class, @selector(addCursorRect:cursor:), imp_implementationWithBlock(^(id me, NSRect box, NSCursor *cursor) { asked = cursor; }), "v@:{CGRect=dddd}@");
        class_addMethod(TerminalPane.class, @selector(interpretKeyEvents:),
            imp_implementationWithBlock(^(TerminalPane *me, NSArray<NSEvent *> *events) {
                NSString *text = events[0].characters;
                if (typing) typing(me);
                else if (printable(text).length) [me insertText:text replacementRange:NSMakeRange(NSNotFound, 0)];
            }), "v@:@");
        window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 640, 320) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        keyboard(); composing(); copy_and_paste(); mouse_reports(); links(); history(); resizing(); frames(); many();
        [clipboard releaseGlobally];
    }
    return failures > 0;
}
