// The terminal pane. libghostty-vt parses the bytes and keeps
// the screen, and this file draws it with Core Text. The page still owns the
// session, so it sends bytes and a rectangle and gets input and sizes back.
#import <WebKit/WebKit.h>
#import <CoreText/CoreText.h>
#include <ghostty/vt.h>

// Herdr assumes this cell size. Images move the cursor by whole cells, so both
// sides must agree, whatever size a cell really has on screen.
enum { CELL_WIDTH = 10, CELL_HEIGHT = 20 };

typedef struct {
    GhosttyColorRgb fg, bg, line;
    uint16_t flags;
    uint8_t underline, width, length;
    BOOL filled;
    char text[64];
} Cell;

static uint8_t key_for(unsigned short code) {
    static const uint8_t keys[128] = {
        [0]=GHOSTTY_KEY_A,[1]=GHOSTTY_KEY_S,[2]=GHOSTTY_KEY_D,[3]=GHOSTTY_KEY_F,[4]=GHOSTTY_KEY_H,[5]=GHOSTTY_KEY_G,
        [6]=GHOSTTY_KEY_Z,[7]=GHOSTTY_KEY_X,[8]=GHOSTTY_KEY_C,[9]=GHOSTTY_KEY_V,[10]=GHOSTTY_KEY_INTL_BACKSLASH,
        [11]=GHOSTTY_KEY_B,[12]=GHOSTTY_KEY_Q,[13]=GHOSTTY_KEY_W,[14]=GHOSTTY_KEY_E,[15]=GHOSTTY_KEY_R,[16]=GHOSTTY_KEY_Y,
        [17]=GHOSTTY_KEY_T,[18]=GHOSTTY_KEY_DIGIT_1,[19]=GHOSTTY_KEY_DIGIT_2,[20]=GHOSTTY_KEY_DIGIT_3,[21]=GHOSTTY_KEY_DIGIT_4,
        [22]=GHOSTTY_KEY_DIGIT_6,[23]=GHOSTTY_KEY_DIGIT_5,[24]=GHOSTTY_KEY_EQUAL,[25]=GHOSTTY_KEY_DIGIT_9,[26]=GHOSTTY_KEY_DIGIT_7,
        [27]=GHOSTTY_KEY_MINUS,[28]=GHOSTTY_KEY_DIGIT_8,[29]=GHOSTTY_KEY_DIGIT_0,[30]=GHOSTTY_KEY_BRACKET_RIGHT,[31]=GHOSTTY_KEY_O,
        [32]=GHOSTTY_KEY_U,[33]=GHOSTTY_KEY_BRACKET_LEFT,[34]=GHOSTTY_KEY_I,[35]=GHOSTTY_KEY_P,[36]=GHOSTTY_KEY_ENTER,
        [37]=GHOSTTY_KEY_L,[38]=GHOSTTY_KEY_J,[39]=GHOSTTY_KEY_QUOTE,[40]=GHOSTTY_KEY_K,[41]=GHOSTTY_KEY_SEMICOLON,
        [42]=GHOSTTY_KEY_BACKSLASH,[43]=GHOSTTY_KEY_COMMA,[44]=GHOSTTY_KEY_SLASH,[45]=GHOSTTY_KEY_N,[46]=GHOSTTY_KEY_M,
        [47]=GHOSTTY_KEY_PERIOD,[48]=GHOSTTY_KEY_TAB,[49]=GHOSTTY_KEY_SPACE,[50]=GHOSTTY_KEY_BACKQUOTE,[51]=GHOSTTY_KEY_BACKSPACE,
        [53]=GHOSTTY_KEY_ESCAPE,[65]=GHOSTTY_KEY_NUMPAD_DECIMAL,[67]=GHOSTTY_KEY_NUMPAD_MULTIPLY,[69]=GHOSTTY_KEY_NUMPAD_ADD,
        [75]=GHOSTTY_KEY_NUMPAD_DIVIDE,[76]=GHOSTTY_KEY_NUMPAD_ENTER,[78]=GHOSTTY_KEY_NUMPAD_SUBTRACT,[81]=GHOSTTY_KEY_NUMPAD_EQUAL,
        [82]=GHOSTTY_KEY_NUMPAD_0,[83]=GHOSTTY_KEY_NUMPAD_1,[84]=GHOSTTY_KEY_NUMPAD_2,[85]=GHOSTTY_KEY_NUMPAD_3,[86]=GHOSTTY_KEY_NUMPAD_4,
        [87]=GHOSTTY_KEY_NUMPAD_5,[88]=GHOSTTY_KEY_NUMPAD_6,[89]=GHOSTTY_KEY_NUMPAD_7,[91]=GHOSTTY_KEY_NUMPAD_8,[92]=GHOSTTY_KEY_NUMPAD_9,
        [96]=GHOSTTY_KEY_F5,[97]=GHOSTTY_KEY_F6,[98]=GHOSTTY_KEY_F7,[99]=GHOSTTY_KEY_F3,[100]=GHOSTTY_KEY_F8,[101]=GHOSTTY_KEY_F9,
        [103]=GHOSTTY_KEY_F11,[109]=GHOSTTY_KEY_F10,[111]=GHOSTTY_KEY_F12,[115]=GHOSTTY_KEY_HOME,[116]=GHOSTTY_KEY_PAGE_UP,
        [117]=GHOSTTY_KEY_DELETE,[118]=GHOSTTY_KEY_F4,[119]=GHOSTTY_KEY_END,[120]=GHOSTTY_KEY_F2,[121]=GHOSTTY_KEY_PAGE_DOWN,
        [122]=GHOSTTY_KEY_F1,[123]=GHOSTTY_KEY_ARROW_LEFT,[124]=GHOSTTY_KEY_ARROW_RIGHT,[125]=GHOSTTY_KEY_ARROW_DOWN,[126]=GHOSTTY_KEY_ARROW_UP,
    };
    return code < 128 ? keys[code] : GHOSTTY_KEY_UNIDENTIFIED;
}

static GhosttyMods mods_for(NSEventModifierFlags flags) {
    return (flags & NSEventModifierFlagShift ? GHOSTTY_MODS_SHIFT : 0) | (flags & NSEventModifierFlagControl ? GHOSTTY_MODS_CTRL : 0) |
           (flags & NSEventModifierFlagOption ? GHOSTTY_MODS_ALT : 0) | (flags & NSEventModifierFlagCommand ? GHOSTTY_MODS_SUPER : 0) |
           (flags & NSEventModifierFlagCapsLock ? GHOSTTY_MODS_CAPS_LOCK : 0);
}

static CGColorRef color_ref(GhosttyColorRgb c, CGFloat alpha) {
    return [NSColor colorWithSRGBRed:c.r/255.0 green:c.g/255.0 blue:c.b/255.0 alpha:alpha].CGColor;
}

static BOOL same(GhosttyColorRgb a, GhosttyColorRgb b) { return a.r == b.r && a.g == b.g && a.b == b.b; }

// Block elements fill exact parts of a cell, so adjoining ones leave no seam.
static BOOL block_rect(const char *text, int length, NSRect cell, NSRect *out) {
    const uint8_t *t = (const uint8_t *)text;
    if (length != 3 || t[0] != 0xE2 || t[1] != 0x96) return NO;
    int n = t[2] - 0x80;
    CGFloat w = cell.size.width, h = cell.size.height, x = cell.origin.x, y = cell.origin.y;
    if (n == 0) *out = NSMakeRect(x, y, w, h / 2);
    else if (n >= 1 && n <= 8) *out = NSMakeRect(x, y + h * (8 - n) / 8, w, h * n / 8);
    else if (n >= 9 && n <= 15) *out = NSMakeRect(x, y, w * (16 - n) / 8, h);
    else if (n == 16) *out = NSMakeRect(x + w / 2, y, w / 2, h);
    else return NO;
    return YES;
}

// Programs send PNGs, and the library leaves decoding them to us.
static bool decode_png(__unused void *userdata, const GhosttyAllocator *allocator, const uint8_t *bytes, size_t length, GhosttySysImage *out) {
    NSData *data = [NSData dataWithBytes:bytes length:length];
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    CGImageRef image = source && [(__bridge NSString *)CGImageSourceGetType(source) isEqual:@"public.png"] ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
    if (source) CFRelease(source);
    size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image), size = width * height * 4;
    uint8_t *pixels = width && height && width <= 10000 && height <= 10000 ? ghostty_alloc(allocator, size) : NULL;
    if (pixels) {
        memset(pixels, 0, size);
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef ctx = CGBitmapContextCreate(pixels, width, height, 8, width * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(space);
        if (ctx) {
            CGContextDrawImage(ctx, CGRectMake(0, 0, width, height), image);
            CGContextRelease(ctx);
            // Core Graphics multiplies colors by alpha. The library wants them plain.
            for (uint8_t *p = pixels; p < pixels + size; p += 4)
                if (p[3] && p[3] < 255) for (int i = 0; i < 3; i++) p[i] = MIN(255, (p[i] * 255 + p[3] / 2) / p[3]);
            *out = (GhosttySysImage){.width = (uint32_t)width, .height = (uint32_t)height, .data = pixels, .data_len = size};
        } else { ghostty_free(allocator, pixels, size); pixels = NULL; }
    }
    CGImageRelease(image);
    return pixels != NULL;
}

// One image on screen. The box is in cells, so it follows font changes.
@interface Placement : NSObject
@property id image;
@property GhosttyImageLayer layer;
@property int32_t z;
@property NSRect box;
@end
@implementation Placement
@end

@interface TerminalPane : NSView <NSTextInputClient>
@property(weak) WKWebView *web;
@property(strong) WKFrameInfo *frameInfo;
@property BOOL held;
- (void)reply:(NSString *)kind bytes:(const void *)bytes length:(size_t)length;
- (void)hold:(BOOL)held;
@end

static void on_reply(__unused GhosttyTerminal terminal, void *pane, const uint8_t *data, size_t length) {
    [(__bridge TerminalPane *)pane reply:@"data" bytes:data length:length];
}
static void on_hold(__unused GhosttyTerminal terminal, void *pane, bool held) { [(__bridge TerminalPane *)pane hold:held]; }

@implementation TerminalPane {
    GhosttyTerminal _terminal;
    GhosttyRenderState _state;
    GhosttyRenderStateRowIterator _rows;
    GhosttyRenderStateRowCells _cells;
    GhosttyRenderStateImageIterator _placements;
    NSArray<Placement *> *_images;
    NSMutableDictionary<NSNumber *, id> *_pixels;
    uint64_t _imagesSeen;
    GhosttyKeyEncoder _keys;
    GhosttyKeyEvent _key;
    GhosttyMouseEncoder _mouse;
    GhosttyMouseEvent _mouseEvent;
    NSArray *_fonts;
    CGFloat _cellWidth, _cellHeight, _ascent, _wheel;
    uint16_t _cols, _rowCount;
    NSInteger _cursorRow;
    NSSize _drawnSize;
    GhosttyColorRgb _selection, _accent;
    double _contrast;
    BOOL _hasSelectionColor, _meta, _disabled, _scheduled, _collecting, _passed;
    GhosttyTrackedGridRef _anchor;
    NSInteger _clicks;
    uint32_t _reported;
    NSEvent *_drag;
    // The link under the pointer while Command is held, and the cells it covers.
    NSURL *_link;
    NSIndexSet *_linked;
    NSPoint _pointer;
    BOOL _command, _inside, _named, _opening;
    NSString *_typed, *_marked;
    NSDate *_holdStart;
}

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    self.wantsLayer = YES;
    // Since macOS 14 a view may draw outside its bounds, which would cover the page.
    self.clipsToBounds = YES;
    self.layerContentsRedrawPolicy = NSViewLayerContentsRedrawOnSetNeedsDisplay;
    self.hidden = YES;
    _cols = 80; _rowCount = 24; _contrast = 1; _marked = @"";
    if (ghostty_terminal_new(NULL, &_terminal, _cols, _rowCount) || ghostty_render_state_new(NULL, &_state) ||
        ghostty_render_state_row_iterator_new(NULL, &_rows) || ghostty_render_state_row_cells_new(NULL, &_cells) ||
        ghostty_render_state_image_iterator_new(NULL, &_placements) || ghostty_key_encoder_new(NULL, &_keys) || ghostty_key_event_new(NULL, &_key) ||
        ghostty_mouse_encoder_new(NULL, &_mouse) || ghostty_mouse_event_new(NULL, &_mouseEvent)) return nil;
    ghostty_terminal_set(_terminal, GHOSTTY_TERMINAL_OPT_USERDATA, (__bridge void *)self);
    ghostty_terminal_set(_terminal, GHOSTTY_TERMINAL_OPT_WRITE_PTY, (void *)on_reply);
    ghostty_terminal_set(_terminal, GHOSTTY_TERMINAL_OPT_RENDER_HOLD, (void *)on_hold);
    // Herdr measures joined emoji as one character, so this copy must too.
    GhosttyTerminalModeConfig joined = {.mode = GHOSTTY_MODE_GRAPHEME_CLUSTER, .value = true};
    ghostty_terminal_set(_terminal, GHOSTTY_TERMINAL_OPT_MODE_DEFAULT, &joined);
    uint64_t images = 64 << 20;
    ghostty_terminal_set(_terminal, GHOSTTY_TERMINAL_OPT_KITTY_IMAGE_STORAGE_LIMIT, &images);
    ghostty_terminal_resize(_terminal, _cols, _rowCount, CELL_WIDTH, CELL_HEIGHT);
    // The library also stops at 10,000 bytes unless told otherwise.
    size_t lines = 5000, bytes = SIZE_MAX;
    ghostty_terminal_set(_terminal, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_LINES, &lines);
    ghostty_terminal_set(_terminal, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &bytes);
    bool once = true;
    ghostty_mouse_encoder_set(_mouse, GHOSTTY_MOUSE_ENCODER_OPT_TRACK_LAST_CELL, &once);
    return self;
}

- (void)dealloc {
    ghostty_tracked_grid_ref_free(_anchor);
    ghostty_mouse_event_free(_mouseEvent);
    ghostty_mouse_encoder_free(_mouse);
    ghostty_key_event_free(_key);
    ghostty_key_encoder_free(_keys);
    ghostty_render_state_image_iterator_free(_placements);
    ghostty_render_state_row_cells_free(_cells);
    ghostty_render_state_row_iterator_free(_rows);
    ghostty_render_state_free(_state);
    ghostty_terminal_free(_terminal);
}

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }

// Settings

static BOOL parse(NSString *text, GhosttyColorRgb *out) {
    return [text isKindOfClass:NSString.class] && ghostty_color_parse(text.UTF8String, strlen(text.UTF8String), out) == GHOSTTY_SUCCESS;
}

- (void)setOptions:(NSDictionary *)options {
    _meta = [options[@"optionIsMeta"] boolValue];
    _disabled = [options[@"disabled"] boolValue];
    _contrast = MAX(1, [options[@"contrast"] doubleValue]);
    NSDictionary *theme = options[@"theme"];
    GhosttyColorRgb color, palette[256];
    if (parse(theme[@"foreground"], &color)) ghostty_terminal_set(_terminal, GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, &color);
    if (parse(theme[@"background"], &color)) ghostty_terminal_set(_terminal, GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, &color);
    _accent = color;
    parse(theme[@"cursorAccent"], &_accent);
    if (parse(theme[@"cursor"], &color)) ghostty_terminal_set(_terminal, GHOSTTY_TERMINAL_OPT_COLOR_CURSOR, &color);
    _hasSelectionColor = parse(theme[@"selectionBackground"], &_selection);
    ghostty_color_palette_default(palette);
    NSArray *names = @[@"black", @"red", @"green", @"yellow", @"blue", @"magenta", @"cyan", @"white", @"brightBlack", @"brightRed",
                       @"brightGreen", @"brightYellow", @"brightBlue", @"brightMagenta", @"brightCyan", @"brightWhite"];
    for (int i = 0; i < 16; i++) parse(theme[names[i]], &palette[i]);
    ghostty_terminal_set(_terminal, GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, palette);
    [self setFamily:options[@"font"] size:[options[@"size"] doubleValue] ligatures:[options[@"ligatures"] boolValue]];
    [self fit];
    [self schedule];
    self.needsDisplay = YES;
}

- (void)setFamily:(NSString *)family size:(CGFloat)size ligatures:(BOOL)ligatures {
    size = size >= 6 && size <= 72 ? size : 13;
    NSFontManager *manager = NSFontManager.sharedFontManager;
    NSFont *base = [family isEqual:@"SF Mono"] ? nil : [manager fontWithFamily:family traits:0 weight:5 size:size];
    if (!base) base = [family isEqual:@"SF Mono"] ? [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular]
                                                 : [NSFont fontWithName:@"Menlo" size:size];
    NSMutableArray *fonts = [NSMutableArray new];
    for (int i = 0; i < 4; i++) {
        NSFont *font = base;
        if (i & 1) font = [manager convertFont:font toHaveTrait:NSBoldFontMask];
        if (i & 2) font = [manager convertFont:font toHaveTrait:NSItalicFontMask];
        if (!ligatures) {
            NSMutableArray *off = [NSMutableArray new];
            for (NSString *tag in @[@"liga", @"calt", @"dlig", @"clig"])
                [off addObject:@{(id)kCTFontOpenTypeFeatureTag: tag, (id)kCTFontOpenTypeFeatureValue: @0}];
            NSFontDescriptor *plain = [font.fontDescriptor fontDescriptorByAddingAttributes:@{NSFontFeatureSettingsAttribute: off}];
            font = [NSFont fontWithDescriptor:plain size:size] ?: font;
        }
        [fonts addObject:font];
    }
    _fonts = fonts;
    CTFontRef font = (__bridge CTFontRef)base;
    UniChar letter = 'M';
    CGGlyph glyph;
    CTFontGetGlyphsForCharacters(font, &letter, &glyph, 1);
    _cellWidth = CTFontGetAdvancesForGlyphs(font, kCTFontOrientationDefault, &glyph, NULL, 1);
    _ascent = ceil(CTFontGetAscent(font));
    _cellHeight = _ascent + ceil(CTFontGetDescent(font) + CTFontGetLeading(font));
}

- (void)fit {
    if (!_fonts || self.bounds.size.width < 50 || self.bounds.size.height < _cellHeight) return;
    if (!NSEqualSizes(self.bounds.size, _drawnSize)) [self schedule];
    uint16_t cols = MIN(800, MAX(2, floor(self.bounds.size.width / _cellWidth)));
    uint16_t rows = MIN(800, MAX(2, floor(self.bounds.size.height / _cellHeight)));
    if (cols == _cols && rows == _rowCount) return;
    _cols = cols; _rowCount = rows;
    ghostty_terminal_resize(_terminal, cols, rows, CELL_WIDTH, CELL_HEIGHT);
}

- (NSDictionary *)grid { return @{@"cols": @(_cols), @"rows": @(_rowCount)}; }

// Output

- (void)write:(NSData *)data {
    ghostty_terminal_vt_write(_terminal, data.bytes, data.length);
    [self schedule];
}

- (void)schedule {
    if (_scheduled) return;
    _scheduled = YES;
    __weak TerminalPane *pane = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [pane refresh]; });
}

// A program can ask us to wait until its frame is complete. What it finished
// before that is kept here and stays on screen meanwhile.
- (void)hold:(BOOL)held {
    if (held) ghostty_render_state_update(_state, _terminal);
    self.held = held;
    _holdStart = held ? [NSDate date] : nil;
}

- (void)refresh {
    _scheduled = NO;
    if (self.hidden || !self.superview) return;
    // Show an unfinished frame only after a second.
    BOOL waiting = self.held && -_holdStart.timeIntervalSinceNow < 1;
    if (waiting) [self schedule];
    [self animate];
    if (!waiting && ghostty_render_state_update(_state, _terminal)) return;
    [self readImages];
    ghostty_render_state_get(_state, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &_rows);
    uint16_t y;
    while (ghostty_render_state_row_iterator_next_dirty(_rows, &y)) [self redrawRow:y];
    GhosttyRenderStateCursor cursor = [self cursor];
    [self redrawRow:_cursorRow];
    _cursorRow = cursor.viewport_has_value ? cursor.viewport_y : -1;
    [self redrawRow:_cursorRow];
    ghostty_render_state_clean(_state);
    // No row covers the strip below the last one, so it would keep old pixels.
    if (!NSEqualSizes(self.bounds.size, _drawnSize)) { _drawnSize = self.bounds.size; self.needsDisplay = YES; }
    [self findLink];
}

// Images

- (GhosttyKittyGraphics)graphics {
    GhosttyKittyGraphics graphics = NULL;
    ghostty_terminal_get(_terminal, GHOSTTY_TERMINAL_DATA_KITTY_GRAPHICS, &graphics);
    return graphics;
}

- (void)animate {
    uint64_t now = NSProcessInfo.processInfo.systemUptime * 1000, next;
    if (ghostty_kitty_graphics_animation_tick(self.graphics, now, &next) != GHOSTTY_SUCCESS) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(schedule) object:nil];
    [self performSelector:@selector(schedule) withObject:nil afterDelay:next > now ? (next - now) / 1000.0 : 0];
}

- (id)pixelsFor:(uint32_t)number {
    GhosttyKittyGraphicsImage image = ghostty_kitty_graphics_image(self.graphics, number);
    uint32_t width = 0, height = 0;
    GhosttyKittyImageFormat format;
    GhosttyString data;
    if (!image || ghostty_kitty_graphics_image_get(image, GHOSTTY_KITTY_GRAPHICS_IMAGE_DATA_PIXELS, &data) ||
        ghostty_kitty_graphics_image_get(image, GHOSTTY_KITTY_GRAPHICS_IMAGE_DATA_FORMAT, &format)) return nil;
    ghostty_kitty_graphics_image_get(image, GHOSTTY_KITTY_GRAPHICS_IMAGE_DATA_WIDTH, &width);
    ghostty_kitty_graphics_image_get(image, GHOSTTY_KITTY_GRAPHICS_IMAGE_DATA_HEIGHT, &height);
    BOOL gray = format == GHOSTTY_KITTY_IMAGE_FORMAT_GRAY || format == GHOSTTY_KITTY_IMAGE_FORMAT_GRAY_ALPHA;
    BOOL alpha = format == GHOSTTY_KITTY_IMAGE_FORMAT_RGBA || format == GHOSTTY_KITTY_IMAGE_FORMAT_GRAY_ALPHA;
    size_t bytes = (gray ? 1 : 3) + (alpha ? 1 : 0);
    if (data.len < (size_t)width * height * bytes) return nil;
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)[NSData dataWithBytes:data.ptr length:data.len]);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(gray ? kCGColorSpaceGenericGrayGamma2_2 : kCGColorSpaceSRGB);
    CGImageRef result = CGImageCreate(width, height, 8, bytes * 8, width * bytes, space, (CGBitmapInfo)(alpha ? kCGImageAlphaLast : kCGImageAlphaNone), provider, NULL, true, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    return CFBridgingRelease(result);
}

- (void)readImages {
    uint64_t seen = 0;
    ghostty_render_state_get(_state, GHOSTTY_RENDER_STATE_DATA_IMAGE_PLACEMENTS_GENERATION, &seen);
    if (seen == _imagesSeen || ghostty_render_state_get(_state, GHOSTTY_RENDER_STATE_DATA_IMAGE_ITERATOR, &_placements)) return;
    _imagesSeen = seen;
    NSMutableArray *images = [NSMutableArray new];
    NSMutableDictionary *pixels = [NSMutableDictionary new];
    while (ghostty_render_state_image_iterator_next(_placements)) {
        uint32_t (^number)(GhosttyRenderStateImageData) = ^(GhosttyRenderStateImageData key) {
            uint32_t value = 0;
            ghostty_render_state_image_get(self->_placements, key, &value);
            return value;
        };
        GhosttyImageProtocol protocol = GHOSTTY_IMAGE_PROTOCOL_MAX_VALUE;
        GhosttyImageLayer layer = GHOSTTY_IMAGE_LAYER_ABOVE_TEXT;
        uint64_t generation = 0;
        int32_t col = 0, row = 0, z = 0;
        ghostty_render_state_image_get(_placements, GHOSTTY_RENDER_STATE_IMAGE_DATA_PROTOCOL, &protocol);
        if (protocol != GHOSTTY_IMAGE_PROTOCOL_KITTY) continue;
        ghostty_render_state_image_get(_placements, GHOSTTY_RENDER_STATE_IMAGE_DATA_LAYER, &layer);
        ghostty_render_state_image_get(_placements, GHOSTTY_RENDER_STATE_IMAGE_DATA_Z, &z);
        ghostty_render_state_image_get(_placements, GHOSTTY_RENDER_STATE_IMAGE_DATA_VIEWPORT_COL, &col);
        ghostty_render_state_image_get(_placements, GHOSTTY_RENDER_STATE_IMAGE_DATA_VIEWPORT_ROW, &row);
        ghostty_render_state_image_get(_placements, GHOSTTY_RENDER_STATE_IMAGE_DATA_IMAGE_GENERATION, &generation);
        // Converted pixels are kept only while their image is on screen.
        id full = pixels[@(generation)] ?: _pixels[@(generation)] ?: [self pixelsFor:number(GHOSTTY_RENDER_STATE_IMAGE_DATA_IMAGE_ID)];
        if (!full) continue;
        pixels[@(generation)] = full;
        CGRect part = CGRectMake(number(GHOSTTY_RENDER_STATE_IMAGE_DATA_SOURCE_X), number(GHOSTTY_RENDER_STATE_IMAGE_DATA_SOURCE_Y),
                                 number(GHOSTTY_RENDER_STATE_IMAGE_DATA_SOURCE_WIDTH), number(GHOSTTY_RENDER_STATE_IMAGE_DATA_SOURCE_HEIGHT));
        Placement *placement = [Placement new];
        placement.image = CFBridgingRelease(CGImageCreateWithImageInRect((__bridge CGImageRef)full, part));
        placement.layer = layer;
        placement.z = z;
        placement.box = NSMakeRect(col + number(GHOSTTY_RENDER_STATE_IMAGE_DATA_CELL_OFFSET_X) / (CGFloat)CELL_WIDTH,
                                   row + number(GHOSTTY_RENDER_STATE_IMAGE_DATA_CELL_OFFSET_Y) / (CGFloat)CELL_HEIGHT,
                                   number(GHOSTTY_RENDER_STATE_IMAGE_DATA_PIXEL_WIDTH) / (CGFloat)CELL_WIDTH,
                                   number(GHOSTTY_RENDER_STATE_IMAGE_DATA_PIXEL_HEIGHT) / (CGFloat)CELL_HEIGHT);
        if (placement.image) [images addObject:placement];
    }
    _images = [images sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"z" ascending:YES]]];
    _pixels = pixels;
    self.needsDisplay = YES;
}

- (void)drawImages:(GhosttyImageLayer)layer in:(CGContextRef)ctx {
    for (Placement *placement in _images) {
        NSRect box = placement.box;
        box = NSMakeRect(box.origin.x * _cellWidth, box.origin.y * _cellHeight, box.size.width * _cellWidth, box.size.height * _cellHeight);
        if (placement.layer != layer || ![self needsToDrawRect:box]) continue;
        CGContextSaveGState(ctx);
        CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
        CGContextTranslateCTM(ctx, box.origin.x, NSMaxY(box));
        CGContextScaleCTM(ctx, 1, -1);
        CGContextDrawImage(ctx, CGRectMake(0, 0, box.size.width, box.size.height), (__bridge CGImageRef)placement.image);
        CGContextRestoreGState(ctx);
    }
}

- (void)redrawRow:(NSInteger)y {
    if (y >= 0) [self setNeedsDisplayInRect:NSMakeRect(0, y * _cellHeight, self.bounds.size.width, _cellHeight)];
}

- (GhosttyRenderStateCursor)cursor {
    GhosttyRenderStateCursor cursor = GHOSTTY_INIT_SIZED(GhosttyRenderStateCursor);
    ghostty_render_state_get(_state, GHOSTTY_RENDER_STATE_DATA_CURSOR, &cursor);
    return cursor;
}

- (BOOL)focused { return self.window.isKeyWindow && self.window.firstResponder == self; }

// Drawing

- (GhosttyColorRgb)readable:(GhosttyColorRgb)fg on:(GhosttyColorRgb)bg {
    if (_contrast <= 1 || ghostty_color_contrast(&fg, &bg) >= _contrast) return fg;
    uint8_t end = ghostty_color_luminance(&bg) > 0.18 ? 0 : 255;
    for (int i = 1; i <= 10; i++) {
        GhosttyColorRgb next = {fg.r + (end - fg.r) * i / 10, fg.g + (end - fg.g) * i / 10, fg.b + (end - fg.b) * i / 10};
        if (i == 10 || ghostty_color_contrast(&next, &bg) >= _contrast) return next;
    }
    return fg;
}

- (void)readRow:(Cell *)row colors:(const GhosttyRenderStateColors *)colors {
    GhosttyRenderStateRowSelection range = GHOSTTY_INIT_SIZED(GhosttyRenderStateRowSelection);
    BOOL selected = ghostty_render_state_row_get(_rows, GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION, &range) == GHOSTTY_SUCCESS;
    memset(row, 0, sizeof(Cell) * _cols);
    if (ghostty_render_state_row_get(_rows, GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, &_cells)) return;
    for (int x = 0; x < _cols && ghostty_render_state_row_cells_next(_cells); x++) {
        Cell *cell = &row[x];
        GhosttyStyle style = {0};
        GhosttyCell raw;
        GhosttyCellWide wide = GHOSTTY_CELL_WIDE_NARROW;
        ghostty_render_state_row_cells_get(_cells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &raw);
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_WIDE, &wide);
        ghostty_render_state_row_cells_get(_cells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &style);
        cell->width = wide == GHOSTTY_CELL_WIDE_WIDE ? 2 : 1;
        GhosttyBuffer text = {.ptr = (uint8_t *)cell->text, .cap = sizeof(cell->text)};
        if (ghostty_render_state_row_cells_get(_cells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_UTF8, &text) == GHOSTTY_SUCCESS)
            cell->length = text.len;
        // This character only marks where part of an image goes.
        if (cell->length >= 4 && !memcmp(cell->text, "\U0010EEEE", 4)) cell->length = 0;
        cell->flags = style.flags;
        cell->underline = GHOSTTY_STYLE_UNDERLINE(style);
        cell->fg = colors->foreground;
        cell->bg = colors->background;
        ghostty_render_state_row_cells_get(_cells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR, &cell->fg);
        // Bold text uses the bright palette, as many terminals do.
        if (style.fg_color.tag == GHOSTTY_STYLE_COLOR_PALETTE && style.fg_color.value.palette < 8 && style.flags & GHOSTTY_STYLE_FLAG_BOLD)
            cell->fg = colors->palette[style.fg_color.value.palette + 8];
        cell->filled = ghostty_render_state_row_cells_get(_cells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR, &cell->bg) == GHOSTTY_SUCCESS;
        if (style.flags & GHOSTTY_STYLE_FLAG_INVERSE) {
            GhosttyColorRgb fg = cell->fg;
            cell->fg = cell->bg; cell->bg = fg; cell->filled = YES;
        }
        if (selected && x >= range.start_x && x <= range.end_x) {
            cell->bg = _hasSelectionColor ? _selection : colors->palette[8];
            cell->filled = YES;
        }
        cell->fg = [self readable:cell->fg on:cell->bg];
        cell->line = style.underline_color.tag == GHOSTTY_STYLE_COLOR_RGB ? style.underline_color.value.rgb :
                     style.underline_color.tag == GHOSTTY_STYLE_COLOR_PALETTE ? colors->palette[style.underline_color.value.palette] : cell->fg;
    }
}

- (void)drawText:(NSString *)text cell:(const Cell *)cell at:(NSPoint)origin width:(CGFloat)width in:(CGContextRef)ctx {
    int face = (cell->flags & GHOSTTY_STYLE_FLAG_BOLD ? 1 : 0) | (cell->flags & GHOSTTY_STYLE_FLAG_ITALIC ? 2 : 0);
    CGFloat alpha = cell->flags & GHOSTTY_STYLE_FLAG_FAINT ? 0.5 : 1;
    NSDictionary *style = @{(id)kCTFontAttributeName: _fonts[face], (id)kCTForegroundColorAttributeName: (__bridge id)color_ref(cell->fg, alpha)};
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)[[NSAttributedString alloc] initWithString:text attributes:style]);
    // A substitute font can be wider than the cells it fills. Shrink it to fit.
    CGFloat actual = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    CGFloat scale = width > 0 && actual > width * 1.05 ? width / actual : 1;
    CGContextSetTextMatrix(ctx, CGAffineTransformMakeScale(scale, -scale));
    CGContextSetTextPosition(ctx, origin.x, origin.y + _ascent);
    CTLineDraw(line, ctx);
    CFRelease(line);
}

- (void)drawLines:(const Cell *)cell in:(NSRect)box context:(CGContextRef)ctx {
    CGFloat x = box.origin.x, w = box.size.width, base = box.origin.y + _ascent + 1.5;
    CGContextSetLineWidth(ctx, 1);
    CGContextSetStrokeColorWithColor(ctx, color_ref(cell->line, 1));
    if (cell->underline == 3) {
        CGContextMoveToPoint(ctx, x, base);
        CGContextAddCurveToPoint(ctx, x + w / 3, base - 2, x + w * 2 / 3, base + 2, x + w, base);
    } else if (cell->underline) {
        CGFloat dots[] = {1, 1}, dashes[] = {3, 2};
        if (cell->underline == 4) CGContextSetLineDash(ctx, x, dots, 2);
        if (cell->underline == 5) CGContextSetLineDash(ctx, x, dashes, 2);
        CGContextMoveToPoint(ctx, x, base); CGContextAddLineToPoint(ctx, x + w, base);
        if (cell->underline == 2) { CGContextMoveToPoint(ctx, x, base + 2); CGContextAddLineToPoint(ctx, x + w, base + 2); }
    }
    CGContextStrokePath(ctx);
    CGContextSetLineDash(ctx, 0, NULL, 0);
    CGContextSetFillColorWithColor(ctx, color_ref(cell->fg, 1));
    if (cell->flags & GHOSTTY_STYLE_FLAG_STRIKETHROUGH) CGContextFillRect(ctx, NSMakeRect(x, box.origin.y + round(_ascent * 0.68), w, 1));
    if (cell->flags & GHOSTTY_STYLE_FLAG_OVERLINE) CGContextFillRect(ctx, NSMakeRect(x, box.origin.y, w, 1));
}

// Where a column starts, on a whole screen pixel.
- (CGFloat)edge:(int)x {
    CGFloat pixel = 1 / self.window.backingScaleFactor;
    return round(x * _cellWidth / pixel) * pixel;
}

- (void)fillRow:(const Cell *)row at:(CGFloat)y in:(CGContextRef)ctx {
    for (int x = 0, end; x < _cols; x = end) {
        for (end = x + 1; end < _cols && row[end].filled == row[x].filled && same(row[end].bg, row[x].bg); end++);
        if (!row[x].filled) continue;
        CGContextSetFillColorWithColor(ctx, color_ref(row[x].bg, 1));
        CGContextFillRect(ctx, NSMakeRect([self edge:x], y, [self edge:end] - [self edge:x], _cellHeight));
    }
}

- (void)drawRow:(const Cell *)row at:(CGFloat)y in:(CGContextRef)ctx {
    for (int x = 0, end; x < _cols; x = end) {
        const Cell *cell = &row[x];
        end = x + 1;
        NSRect box = NSMakeRect([self edge:x], y, [self edge:x + cell->width] - [self edge:x], _cellHeight), block;
        if (cell->underline || cell->flags & (GHOSTTY_STYLE_FLAG_STRIKETHROUGH | GHOSTTY_STYLE_FLAG_OVERLINE)) [self drawLines:cell in:box context:ctx];
        if (!cell->length || cell->flags & GHOSTTY_STYLE_FLAG_INVISIBLE) continue;
        if (block_rect(cell->text, cell->length, box, &block)) {
            CGContextSetFillColorWithColor(ctx, color_ref(cell->fg, 1));
            CGContextFillRect(ctx, block);
            continue;
        }
        if (cell->length > 1) {
            NSString *text = [[NSString alloc] initWithBytes:cell->text length:cell->length encoding:NSUTF8StringEncoding];
            if (text) [self drawText:text cell:cell at:NSMakePoint(x * _cellWidth, y) width:cell->width * _cellWidth in:ctx];
            continue;
        }
        // Draw plain text a run at a time, which lets the font form ligatures.
        char run[801];
        int length = 0;
        run[length++] = cell->text[0];
        for (; end < _cols && row[end].length == 1 && row[end].flags == cell->flags && row[end].underline == cell->underline && same(row[end].fg, cell->fg); end++) {
            NSRect next = NSMakeRect([self edge:end], y, [self edge:end + 1] - [self edge:end], _cellHeight);
            if (cell->underline || cell->flags & (GHOSTTY_STYLE_FLAG_STRIKETHROUGH | GHOSTTY_STYLE_FLAG_OVERLINE)) [self drawLines:&row[end] in:next context:ctx];
            run[length++] = row[end].text[0];
        }
        NSString *text = [[NSString alloc] initWithBytes:run length:length encoding:NSASCIIStringEncoding];
        if (text) [self drawText:text cell:cell at:NSMakePoint(x * _cellWidth, y) width:0 in:ctx];
    }
}

- (void)drawCursor:(GhosttyRenderStateCursor)cursor over:(const Cell *)under colors:(const GhosttyRenderStateColors *)colors in:(CGContextRef)ctx {
    GhosttyColorRgb cursorColor = colors->cursor_has_value ? colors->cursor : colors->foreground;
    CGFloat top = cursor.viewport_y * _cellHeight;
    NSRect box = NSMakeRect(cursor.viewport_x * _cellWidth, top, MAX(1, under->width) * _cellWidth, _cellHeight);
    CGContextSetFillColorWithColor(ctx, color_ref(cursorColor, 1));
    if (_marked.length) {
        Cell plain = {.fg = colors->foreground, .line = colors->foreground, .underline = 1};
        box.size.width = [_marked sizeWithAttributes:@{NSFontAttributeName: _fonts[0]}].width;
        CGContextSetFillColorWithColor(ctx, color_ref(colors->background, 1));
        CGContextFillRect(ctx, box);
        [self drawText:_marked cell:&plain at:box.origin width:0 in:ctx];
        [self drawLines:&plain in:box context:ctx];
    } else if (!self.focused || cursor.visual_style == GHOSTTY_CURSOR_STYLE_BLOCK_HOLLOW) {
        CGContextSetStrokeColorWithColor(ctx, color_ref(cursorColor, 1));
        CGContextStrokeRectWithWidth(ctx, NSInsetRect(box, 0.5, 0.5), 1);
    } else if (cursor.visual_style == GHOSTTY_CURSOR_STYLE_BAR) CGContextFillRect(ctx, NSMakeRect(box.origin.x, top, 2, _cellHeight));
    else if (cursor.visual_style == GHOSTTY_CURSOR_STYLE_UNDERLINE) CGContextFillRect(ctx, NSMakeRect(box.origin.x, NSMaxY(box) - 2, box.size.width, 2));
}

// The text of a named link can say anything, so show where it really goes. Uses
// the last row, or the first one when the link is in the last.
- (void)drawAddress:(const GhosttyRenderStateColors *)colors in:(CGContextRef)ctx {
    Cell plain = {.fg = colors->background};
    NSUInteger room = _cols - 2;
    NSString *text = _link.absoluteString;
    if (text.length > room) text = [[text substringToIndex:room - 1] stringByAppendingString:@"…"];
    CGFloat y = _linked.lastIndex >= (NSUInteger)(_rowCount - 1) * _cols ? 0 : (_rowCount - 1) * _cellHeight;
    CGContextSetFillColorWithColor(ctx, color_ref(colors->foreground, 1));
    CGContextFillRect(ctx, NSMakeRect(0, y, (text.length + 2) * _cellWidth, _cellHeight));
    [self drawText:text cell:&plain at:NSMakePoint(_cellWidth, y) width:0 in:ctx];
}

- (void)drawRect:(NSRect)dirty {
    CGContextRef ctx = NSGraphicsContext.currentContext.CGContext;
    GhosttyRenderStateColors colors = GHOSTTY_INIT_SIZED(GhosttyRenderStateColors);
    if (!_fonts || ghostty_render_state_get(_state, GHOSTTY_RENDER_STATE_DATA_COLORS, &colors)) return;
    CGContextSetFillColorWithColor(ctx, color_ref(colors.background, 1));
    CGContextFillRect(ctx, dirty);
    uint16_t cols = 0;
    ghostty_render_state_get(_state, GHOSTTY_RENDER_STATE_DATA_COLS, &cols);
    if (cols != _cols) return;
    GhosttyRenderStateCursor cursor = [self cursor];
    GhosttyColorRgb cursorColor = colors.cursor_has_value ? colors.cursor : colors.foreground;
    ghostty_render_state_get(_state, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &_rows);
    // Images can sit behind colored cells, behind text or above it, so each layer
    // covers every row before the next one starts.
    Cell *cells = calloc((size_t)_cols * _rowCount, sizeof(Cell));
    BOOL *wanted = calloc(_rowCount, sizeof(BOOL));
    // Text being composed shows even when the program hides its cursor.
    BOOL here = (cursor.visible || _marked.length) && cursor.viewport_has_value && cursor.viewport_y < _rowCount && cursor.viewport_x < _cols;
    Cell *under = here ? &cells[cursor.viewport_y * _cols + cursor.viewport_x] : NULL;
    for (int y = 0; y < _rowCount && ghostty_render_state_row_iterator_next(_rows); y++) {
        wanted[y] = [self needsToDrawRect:NSMakeRect(0, y * _cellHeight, self.bounds.size.width, _cellHeight)];
        if (!wanted[y]) continue;
        [self readRow:&cells[y * _cols] colors:&colors];
        for (int x = 0; x < _cols; x++) if ([_linked containsIndex:y * _cols + x]) cells[y * _cols + x].underline = 1;
    }
    here = here && wanted[cursor.viewport_y];
    if (here && self.focused && cursor.visual_style == GHOSTTY_CURSOR_STYLE_BLOCK && !_marked.length) {
        under->bg = cursorColor; under->fg = _accent; under->filled = YES;
    }
    [self drawImages:GHOSTTY_IMAGE_LAYER_BELOW_BACKGROUND in:ctx];
    for (int y = 0; y < _rowCount; y++) if (wanted[y]) [self fillRow:&cells[y * _cols] at:y * _cellHeight in:ctx];
    [self drawImages:GHOSTTY_IMAGE_LAYER_BELOW_TEXT in:ctx];
    for (int y = 0; y < _rowCount; y++) if (wanted[y]) [self drawRow:&cells[y * _cols] at:y * _cellHeight in:ctx];
    [self drawImages:GHOSTTY_IMAGE_LAYER_ABOVE_TEXT in:ctx];
    if (here) [self drawCursor:cursor over:under colors:&colors in:ctx];
    if (_link && _named) [self drawAddress:&colors in:ctx];
    free(wanted);
    free(cells);
}

// What the page shows while one of its dialogs covers this view.
- (NSString *)picture {
    if (NSIsEmptyRect(self.bounds)) return @"";
    // A covered view skips refreshes, so catch up first.
    if (!self.held) ghostty_render_state_update(_state, _terminal);
    NSBitmapImageRep *image = [self bitmapImageRepForCachingDisplayInRect:self.bounds];
    // A hidden view draws nothing, and it is hidden already if the window changes size behind a dialog.
    BOOL hidden = self.hidden;
    self.hidden = NO;
    [self cacheDisplayInRect:self.bounds toBitmapImageRep:image];
    self.hidden = hidden;
    return [[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}] base64EncodedStringWithOptions:0];
}

// Input

- (void)reply:(NSString *)kind bytes:(const void *)bytes length:(size_t)length {
    if (!length || (_disabled && [kind isEqual:@"data"])) return;
    NSString *data = [[NSData dataWithBytes:bytes length:length] base64EncodedStringWithOptions:0];
    [self.web callAsyncJavaScript:@"nativeTerminal(data)" arguments:@{@"data": data} inFrame:self.frameInfo
                   inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
}

- (void)send:(NSString *)text {
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    [self reply:@"data" bytes:data.bytes length:data.length];
}

- (BOOL)mode:(GhosttyMode)mode {
    GhosttyTerminalModeConfig config = {.mode = mode};
    return ghostty_terminal_get(_terminal, GHOSTTY_TERMINAL_DATA_MODE, &config) == GHOSTTY_SUCCESS && config.value;
}

- (void)scroll:(GhosttyTerminalScrollViewportTag)tag by:(intptr_t)delta {
    ghostty_terminal_scroll_viewport(_terminal, (GhosttyTerminalScrollViewport){.tag = tag, .value = {.delta = delta}});
    [self schedule];
}

static NSString *printable(NSString *text) {
    if (!text.length) return @"";
    unichar first = [text characterAtIndex:0];
    return first < 32 || first == 127 || (first >= 0xF700 && first <= 0xF8FF) ? @"" : text;
}

- (void)encode:(NSEvent *)event action:(GhosttyKeyAction)action text:(NSString *)text {
    NSEventModifierFlags flags = event.modifierFlags;
    uint8_t kitty = 0;
    ghostty_terminal_get(_terminal, GHOSTTY_TERMINAL_DATA_KITTY_KEYBOARD_FLAGS, &kitty);
    NSEventModifierFlags held = flags & (NSEventModifierFlagShift | NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagCommand);
    // Plain terminals send the same byte for Return and Shift-Return. Claude
    // understands this sequence.
    if (event.keyCode == 36 && held == NSEventModifierFlagShift && !kitty) {
        if (action != GHOSTTY_KEY_ACTION_RELEASE) [self send:@"\x1b[13;2u"];
        return;
    }
    NSString *plain = [event charactersByApplyingModifiers:0];
    // These are the same key as Escape, Tab and Return to a plain terminal.
    NSUInteger twin = plain.length == 1 ? [@"[im" rangeOfString:plain].location : NSNotFound;
    bool apart = false;
    ghostty_terminal_get(_terminal, GHOSTTY_TERMINAL_DATA_MODIFY_OTHER_KEYS_STATE_2, &apart);
    if (held == NSEventModifierFlagControl && !kitty && !apart && twin != NSNotFound) {
        [self send:@[@"\x1b", @"\t", @"\r"][twin]];
        return;
    }
    NSData *utf8 = [printable(text) dataUsingEncoding:NSUTF8StringEncoding];
    GhosttyMods consumed = utf8.length ? mods_for(flags & (NSEventModifierFlagShift | (_meta ? 0 : NSEventModifierFlagOption))) : 0;
    ghostty_key_encoder_set_from_terminal(_keys, _terminal);
    GhosttyOptionAsAlt option = _meta ? GHOSTTY_OPTION_AS_ALT_TRUE : GHOSTTY_OPTION_AS_ALT_FALSE;
    ghostty_key_encoder_set(_keys, GHOSTTY_KEY_ENCODER_OPT_MACOS_OPTION_AS_ALT, &option);
    ghostty_key_event_set_action(_key, action);
    ghostty_key_event_set_key(_key, key_for(event.keyCode));
    ghostty_key_event_set_mods(_key, mods_for(flags));
    ghostty_key_event_set_consumed_mods(_key, consumed);
    ghostty_key_event_set_unshifted_codepoint(_key, printable(plain).length ? [plain characterAtIndex:0] : 0);
    ghostty_key_event_set_utf8(_key, (GhosttyString){.ptr = utf8.bytes, .len = utf8.length});
    uint8_t out[256];
    size_t length = 0;
    if (ghostty_key_encoder_encode(_keys, _key, out, sizeof(out), &length) == GHOSTTY_SUCCESS) [self reply:@"data" bytes:out length:length];
    ghostty_key_event_set_utf8(_key, (GhosttyString){0});
}

- (BOOL)fullScreen {
    GhosttyTerminalScreen screen = GHOSTTY_TERMINAL_SCREEN_PRIMARY;
    ghostty_terminal_get(_terminal, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &screen);
    return screen == GHOSTTY_TERMINAL_SCREEN_ALTERNATE;
}

- (void)keyDown:(NSEvent *)event {
    // Shift with Page Up or Page Down reads the history. Full-screen programs have none.
    if ((event.keyCode == 116 || event.keyCode == 121) && event.modifierFlags & NSEventModifierFlagShift && !self.fullScreen) {
        [self scroll:GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA by:event.keyCode == 116 ? 1 - _rowCount : _rowCount - 1];
        return;
    }
    [self select:NULL];
    [self scroll:GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM by:0];
    NSEventModifierFlags flags = event.modifierFlags;
    BOOL meta = _meta && flags & NSEventModifierFlagOption;
    GhosttyKeyAction action = event.isARepeat ? GHOSTTY_KEY_ACTION_REPEAT : GHOSTTY_KEY_ACTION_PRESS;
    if (!_marked.length && (meta || flags & (NSEventModifierFlagControl | NSEventModifierFlagCommand))) {
        NSEventModifierFlags text = flags & NSEventModifierFlagShift;
        [self encode:event action:action text:[event charactersByApplyingModifiers:text]];
        return;
    }
    // Input methods and dead keys compose first. Finished text is sent as is.
    BOOL composing = _marked.length > 0;
    _typed = @"";
    _collecting = YES;
    _passed = NO;
    [self interpretKeyEvents:@[event]];
    _collecting = NO;
    if (composing || _marked.length) {
        [self send:_typed];
        // Return after a dead key finishes the accent, and is still a Return. Its own
        // text repeats the accent, so send only the key.
        if (_passed && !_marked.length) [self encode:event action:action text:@""];
    } else [self encode:event action:action text:_typed.length ? _typed : event.characters];
}

- (void)keyUp:(NSEvent *)event {
    uint8_t kitty = 0;
    ghostty_terminal_get(_terminal, GHOSTTY_TERMINAL_DATA_KITTY_KEYBOARD_FLAGS, &kitty);
    if (kitty & GHOSTTY_KITTY_KEY_REPORT_EVENTS && !_marked.length) [self encode:event action:GHOSTTY_KEY_ACTION_RELEASE text:@""];
}

// The input method had no use for this key.
- (void)doCommandBySelector:(SEL)selector { _passed = YES; }
- (void)insertText:(id)value replacementRange:(NSRange)range {
    NSString *text = [value isKindOfClass:NSAttributedString.class] ? [value string] : value;
    [self unmarkText];
    if (_collecting) _typed = [_typed stringByAppendingString:text];
    else {
        [self scroll:GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM by:0];
        [self send:text];
    }
}
- (void)setMarkedText:(id)value selectedRange:(NSRange)selected replacementRange:(NSRange)range {
    _marked = [([value isKindOfClass:NSAttributedString.class] ? [value string] : value) copy];
    [self redrawRow:_cursorRow];
}
- (void)unmarkText { _marked = @""; [self redrawRow:_cursorRow]; }
- (BOOL)hasMarkedText { return _marked.length > 0; }
- (NSRange)markedRange { return _marked.length ? NSMakeRange(0, _marked.length) : NSMakeRange(NSNotFound, 0); }
- (NSRange)selectedRange { return NSMakeRange(0, 0); }
- (NSArray *)validAttributesForMarkedText { return @[]; }
- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)range actualRange:(NSRangePointer)actual { return nil; }
- (NSUInteger)characterIndexForPoint:(NSPoint)point { return 0; }
- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actual {
    GhosttyRenderStateCursor cursor = [self cursor];
    NSRect box = NSMakeRect(cursor.viewport_x * _cellWidth, cursor.viewport_y * _cellHeight, _cellWidth, _cellHeight);
    return [self.window convertRectToScreen:[self convertRect:box toView:nil]];
}

- (void)focusChanged:(GhosttyFocusEvent)event {
    [self redrawRow:_cursorRow];
    uint8_t out[8];
    size_t length = 0;
    if ([self mode:GHOSTTY_MODE_FOCUS_EVENT] && ghostty_focus_encode(event, out, sizeof(out), &length) == GHOSTTY_SUCCESS)
        [self reply:@"data" bytes:out length:length];
}
// In an inactive window, windowChanged: tells the program later.
- (BOOL)becomeFirstResponder { if (self.window.isKeyWindow) [self focusChanged:GHOSTTY_FOCUS_GAINED]; return YES; }
- (BOOL)resignFirstResponder { [self releaseCommand]; if (self.window.isKeyWindow) [self focusChanged:GHOSTTY_FOCUS_LOST]; return YES; }
- (void)viewDidMoveToWindow {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (!self.window) return;
    for (NSString *name in @[NSWindowDidBecomeKeyNotification, NSWindowDidResignKeyNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(windowChanged:) name:name object:self.window];
}
- (void)windowChanged:(NSNotification *)note {
    [self releaseCommand];
    if (self.window.firstResponder == self) [self focusChanged:self.window.isKeyWindow ? GHOSTTY_FOCUS_GAINED : GHOSTTY_FOCUS_LOST];
}

// Selection, clipboard and mouse

- (void)select:(const GhosttySelection *)selection {
    ghostty_terminal_set(_terminal, GHOSTTY_TERMINAL_OPT_SELECTION, selection);
    [self schedule];
}

- (NSString *)selectedText {
    GhosttySelection selection;
    GhosttyFormatter formatter;
    if (ghostty_terminal_get(_terminal, GHOSTTY_TERMINAL_DATA_SELECTION, &selection) || ghostty_formatter_terminal_new(NULL, &formatter, _terminal)) return nil;
    bool yes = true;
    uint8_t *text = NULL;
    size_t length = 0;
    ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_SELECTION, &selection);
    ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_UNWRAP, &yes);
    ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_TRIM, &yes);
    NSString *result = nil;
    if (ghostty_formatter_format_alloc(formatter, NULL, &text, &length) == GHOSTTY_SUCCESS) {
        result = [[NSString alloc] initWithBytes:text length:length encoding:NSUTF8StringEncoding];
        ghostty_free(NULL, text, length);
    }
    ghostty_formatter_free(formatter);
    return result;
}

// macOS checks the Edit menu on every arrow key. Commands this view leaves out
// go on to GPUI, which locks up on menu items it did not make. So answer for all
// of them here, and turn off the ones a terminal has no use for.
- (void)undo:(id)sender {}
- (void)redo:(id)sender {}
- (void)cut:(id)sender {}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    return item.action == @selector(copy:) || item.action == @selector(paste:) || item.action == @selector(selectAll:);
}

- (void)copy:(id)sender {
    NSString *text = [self selectedText];
    if (!text.length) return;
    [NSPasteboard.generalPasteboard clearContents];
    [NSPasteboard.generalPasteboard setString:text forType:NSPasteboardTypeString];
}

- (void)paste:(id)sender { [self pasteText:[NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString]]; }

- (void)pasteText:(NSString *)text {
    NSMutableData *data = [[text dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    if (!data.length) return;
    [self scroll:GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM by:0];
    NSMutableData *out = [NSMutableData dataWithLength:data.length + 32];
    size_t length = 0;
    if (ghostty_paste_encode(data.mutableBytes, data.length, [self mode:GHOSTTY_MODE_BRACKETED_PASTE], out.mutableBytes, out.length, &length) == GHOSTTY_SUCCESS)
        [self reply:@"data" bytes:out.bytes length:length];
}

- (void)selectAll:(id)sender {
    GhosttySelection selection;
    if (ghostty_terminal_select_all(_terminal, &selection) == GHOSTTY_SUCCESS) [self select:&selection];
}

- (GhosttyPoint)pointFor:(NSEvent *)event { return [self cellAt:[self convertPoint:event.locationInWindow fromView:nil]]; }
- (GhosttyPoint)cellAt:(NSPoint)p {
    GhosttyPoint point = {.tag = GHOSTTY_POINT_TAG_VIEWPORT};
    point.value.coordinate.x = MIN(_cols - 1, MAX(0, floor(p.x / _cellWidth)));
    point.value.coordinate.y = MIN(_rowCount - 1, MAX(0, floor(p.y / _cellHeight)));
    return point;
}

// Programs such as vim and Claude can take the mouse. Shift keeps it for selecting.
// Whoever gets the press also gets the moves and the release that follow it.
- (BOOL)report:(NSEvent *)event action:(GhosttyMouseAction)action button:(GhosttyMouseButton)button {
    uint32_t bit = 1u << button;
    if (action == GHOSTTY_MOUSE_ACTION_PRESS || button == GHOSTTY_MOUSE_BUTTON_UNKNOWN) {
        bool tracking = false;
        ghostty_terminal_get(_terminal, GHOSTTY_TERMINAL_DATA_MOUSE_TRACKING, &tracking);
        _reported &= ~bit;
        if (!tracking || event.modifierFlags & NSEventModifierFlagShift) return NO;
        _reported |= bit;
    } else if (!(_reported & bit)) return NO;
    if (action == GHOSTTY_MOUSE_ACTION_RELEASE) _reported &= ~bit;
    // Cells here have fractional widths, so scale to the size Herdr reports.
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    GhosttyMouseEncoderSize size = GHOSTTY_INIT_SIZED(GhosttyMouseEncoderSize);
    size.cell_width = CELL_WIDTH; size.cell_height = CELL_HEIGHT;
    size.screen_width = _cols * CELL_WIDTH; size.screen_height = _rowCount * CELL_HEIGHT;
    bool pressed = action != GHOSTTY_MOUSE_ACTION_RELEASE && button != GHOSTTY_MOUSE_BUTTON_UNKNOWN;
    ghostty_mouse_encoder_set_from_terminal(_mouse, _terminal);
    ghostty_mouse_encoder_set(_mouse, GHOSTTY_MOUSE_ENCODER_OPT_SIZE, &size);
    ghostty_mouse_encoder_set(_mouse, GHOSTTY_MOUSE_ENCODER_OPT_ANY_BUTTON_PRESSED, &pressed);
    ghostty_mouse_event_set_action(_mouseEvent, action);
    if (button == GHOSTTY_MOUSE_BUTTON_UNKNOWN) ghostty_mouse_event_clear_button(_mouseEvent);
    else ghostty_mouse_event_set_button(_mouseEvent, button);
    ghostty_mouse_event_set_mods(_mouseEvent, mods_for(event.modifierFlags));
    ghostty_mouse_event_set_position(_mouseEvent, (GhosttyMousePosition){p.x / _cellWidth * CELL_WIDTH, p.y / _cellHeight * CELL_HEIGHT});
    uint8_t out[64];
    size_t length = 0;
    if (ghostty_mouse_encoder_encode(_mouse, _mouseEvent, out, sizeof(out), &length) == GHOSTTY_SUCCESS) [self reply:@"data" bytes:out length:length];
    return YES;
}

// Links. Command-click opens one, even in a program that takes the mouse.

// Opening a link must not start a program or open a file, so allow only these.
static NSURL *safe_link(NSString *text) {
    NSURL *url = [NSURL URLWithString:text];
    return [@[@"http", @"https", @"mailto"] containsObject:url.scheme.lowercaseString ?: @""] ? url : nil;
}

- (BOOL)row:(NSInteger)y wraps:(GhosttyRowData)direction {
    GhosttyPoint point = {.tag = GHOSTTY_POINT_TAG_SCREEN};
    GhosttyGridRef ref;
    GhosttyRow row;
    bool wraps = false;
    point.value.coordinate.y = (uint32_t)y;
    return y >= 0 && !ghostty_terminal_grid_ref(_terminal, point, &ref) && !ghostty_grid_ref_row(&ref, &row) &&
        !ghostty_row_get(row, direction, &wraps) && wraps;
}

static NSString *address_at(const GhosttyGridRef *ref) {
    uint8_t text[4096];
    size_t length = 0;
    if (ghostty_grid_ref_hyperlink_uri(ref, text, sizeof(text), &length) || !length) return nil;
    return [[NSString alloc] initWithBytes:text length:length encoding:NSUTF8StringEncoding];
}

// A sentence can end right after an address, or have it in brackets.
static NSString *trimmed(NSString *text) {
    while (text.length) {
        NSString *end = [text substringFromIndex:text.length - 1];
        NSDictionary *pairs = @{@")": @"(", @"]": @"[", @"}": @"{"};
        BOOL extra = pairs[end] && [text componentsSeparatedByString:end].count > [text componentsSeparatedByString:pairs[end]].count;
        if (!extra && ![@".,;:!?'*" containsString:end]) break;
        text = [text substringToIndex:text.length - 1];
    }
    return text;
}

// Finds the link at a cell, named by the program or written out in the text.
- (NSURL *)linkAt:(GhosttyPoint)at cells:(NSIndexSet **)cells named:(BOOL *)named {
    GhosttyGridRef ref;
    GhosttyPointCoordinate spot;
    if (ghostty_terminal_grid_ref(_terminal, at, &ref) ||
        ghostty_terminal_point_from_grid_ref(_terminal, &ref, GHOSTTY_POINT_TAG_SCREEN, &spot)) return nil;
    NSString *address = address_at(&ref);
    // A long address wraps, so read the whole line, within reason.
    NSInteger first = spot.y, last = spot.y, top = (NSInteger)spot.y - at.value.coordinate.y;
    while (spot.y - first < 20 && [self row:first wraps:GHOSTTY_ROW_DATA_WRAP_CONTINUATION]) first--;
    while (last - spot.y < 20 && [self row:last wraps:GHOSTTY_ROW_DATA_WRAP]) last++;
    NSMutableString *line = [NSMutableString new];
    NSMutableArray<NSNumber *> *places = [NSMutableArray new];
    NSMutableArray<NSString *> *addresses = [NSMutableArray new];
    NSUInteger here = 0;
    for (NSInteger y = first; y <= last; y++) for (int x = 0; x < _cols; x++) {
        GhosttyPoint point = {.tag = GHOSTTY_POINT_TAG_SCREEN};
        point.value.coordinate.x = x; point.value.coordinate.y = (uint32_t)y;
        uint32_t letters[16];
        size_t count = 0;
        if (ghostty_terminal_grid_ref(_terminal, point, &ref)) return nil;
        NSString *text = ghostty_grid_ref_graphemes(&ref, letters, 16, &count) || !count ? @" " :
            [[NSString alloc] initWithBytes:letters length:count * 4 encoding:NSUTF32LittleEndianStringEncoding] ?: @" ";
        if (y == spot.y && x == spot.x) here = places.count;
        NSString *target = address ? address_at(&ref) ?: @"" : @"";
        [line appendString:text];
        for (NSUInteger i = 0; i < text.length; i++) { [places addObject:@((y - top) * _cols + x)]; [addresses addObject:target]; }
    }
    NSRange range = NSMakeRange(here, 1);
    NSURL *url = nil;
    if (address) {
        url = safe_link(address);
        while (range.location > 0 && [addresses[range.location - 1] isEqual:address]) { range.location--; range.length++; }
        while (NSMaxRange(range) < addresses.count && [addresses[NSMaxRange(range)] isEqual:address]) range.length++;
    } else {
        static NSRegularExpression *links;
        if (!links) links = [NSRegularExpression regularExpressionWithPattern:@"\\b(?:https?://|mailto:)[^\\s<>\"`\\x00-\\x1f\u2500-\u259f]+" options:NSRegularExpressionCaseInsensitive error:NULL];
        for (NSTextCheckingResult *found in [links matchesInString:line options:0 range:NSMakeRange(0, line.length)]) {
            NSString *text = trimmed([line substringWithRange:found.range]);
            range = NSMakeRange(found.range.location, text.length);
            if (NSLocationInRange(here, range)) { url = safe_link(text); break; }
        }
    }
    if (!url) return nil;
    NSMutableIndexSet *covered = [NSMutableIndexSet new];
    for (NSUInteger i = range.location; i < NSMaxRange(range); i++)
        if (places[i].integerValue >= 0 && places[i].integerValue < _cols * _rowCount) [covered addIndex:places[i].unsignedIntegerValue];
    *cells = covered;
    *named = address && ![[line substringWithRange:range] isEqual:address];
    return url;
}

- (void)findLink {
    NSIndexSet *cells = nil;
    BOOL named = NO;
    NSURL *link = _command && _inside && _cellWidth ? [self linkAt:[self cellAt:_pointer] cells:&cells named:&named] : nil;
    if ((link == _link || [link isEqual:_link]) && (cells == _linked || [cells isEqual:_linked])) return;
    BOOL changed = !link != !_link;
    _link = link; _linked = cells; _named = named;
    self.needsDisplay = YES;
    if (!changed) return;
    [self.window invalidateCursorRectsForView:self];
    [self.pointer set];
}

- (void)pointAt:(NSEvent *)event {
    _pointer = [self convertPoint:event.locationInWindow fromView:nil];
    _inside = NSPointInRect(_pointer, self.bounds);
    _command = (event.modifierFlags & NSEventModifierFlagCommand) != 0;
    [self findLink];
}

- (void)releaseCommand { _command = NO; [self findLink]; }
- (void)flagsChanged:(NSEvent *)event {
    _command = (event.modifierFlags & NSEventModifierFlagCommand) != 0;
    [self findLink];
    [super flagsChanged:event];
}
- (void)mouseExited:(NSEvent *)event { _inside = NO; [self findLink]; }
// Nothing else sets a pointer over this view, so without the arrow the hand would stay.
- (NSCursor *)pointer { return _link ? NSCursor.pointingHandCursor : NSCursor.arrowCursor; }
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:self.pointer]; }
- (void)openLink:(NSURL *)link { [NSWorkspace.sharedWorkspace openURL:link]; }

- (void)mouseDown:(NSEvent *)event {
    [self.window makeFirstResponder:self];
    [self pointAt:event];
    _opening = _link != nil;
    if (_opening) return;
    if ([self report:event action:GHOSTTY_MOUSE_ACTION_PRESS button:GHOSTTY_MOUSE_BUTTON_LEFT]) return;
    if (event.modifierFlags & NSEventModifierFlagShift && _anchor) {
        _clicks = 1;
        return [self extendTo:event];
    }
    [self select:NULL];
    // Follows its text when new output arrives or old history is dropped.
    ghostty_tracked_grid_ref_free(_anchor);
    _anchor = NULL;
    if (ghostty_terminal_grid_ref_track(_terminal, [self pointFor:event], &_anchor)) return;
    _clicks = event.clickCount;
    if (_clicks > 1) [self extendTo:event];
}

- (void)mouseDragged:(NSEvent *)event {
    if (_opening) return;
    if ([self report:event action:GHOSTTY_MOUSE_ACTION_MOTION button:GHOSTTY_MOUSE_BUTTON_LEFT]) return;
    BOOL scrolling = _drag != nil;
    _drag = event;
    [self extendTo:event];
    if (!scrolling) [self scrollWhileDragging];
}

// The word or line at one end of a selection. Blank space has neither.
- (GhosttySelection)unitAt:(GhosttyGridRef)ref towards:(GhosttyGridRef)other {
    GhosttySelection unit = {.start = ref, .end = ref}, found;
    if (_clicks == 2) {
        GhosttyTerminalSelectWordBetweenOptions options = GHOSTTY_INIT_SIZED(GhosttyTerminalSelectWordBetweenOptions);
        options.start = ref; options.end = other;
        if (ghostty_terminal_select_word_between(_terminal, &options, &found) == GHOSTTY_SUCCESS) unit = found;
    } else if (_clicks > 2) {
        GhosttyTerminalSelectLineOptions options = GHOSTTY_INIT_SIZED(GhosttyTerminalSelectLineOptions);
        options.ref = ref;
        if (ghostty_terminal_select_line(_terminal, &options, &found) == GHOSTTY_SUCCESS) unit = found;
    }
    return unit;
}

// Selects from where the button went down, by letter, word or line.
- (void)extendTo:(NSEvent *)event {
    GhosttyPoint from = {.tag = GHOSTTY_POINT_TAG_SCREEN};
    GhosttySelection ends = {0};
    if (!_anchor || ghostty_tracked_grid_ref_point(_anchor, from.tag, &from.value.coordinate) ||
        ghostty_terminal_grid_ref(_terminal, from, &ends.start) || ghostty_terminal_grid_ref(_terminal, [self pointFor:event], &ends.end)) return;
    GhosttySelectionOrder order = GHOSTTY_SELECTION_ORDER_FORWARD;
    ghostty_terminal_selection_order(_terminal, &ends, &order);
    GhosttySelection first = [self unitAt:ends.start towards:ends.end], last = [self unitAt:ends.end towards:ends.start];
    BOOL back = order == GHOSTTY_SELECTION_ORDER_REVERSE;
    ends.start = back ? first.end : first.start;
    ends.end = back ? last.start : last.end;
    [self select:&ends];
}

// Holding the button above or below the view scrolls, even with the mouse still.
- (void)scrollWhileDragging {
    if (!_drag || !self.window) return;
    CGFloat y = [self convertPoint:_drag.locationInWindow fromView:nil].y;
    if (y < 0 || y > self.bounds.size.height) {
        [self scroll:GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA by:y < 0 ? -1 : 1];
        [self extendTo:_drag];
    }
    __weak TerminalPane *pane = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 40 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [pane scrollWhileDragging]; });
}

- (void)mouseUp:(NSEvent *)event {
    _drag = nil;
    if (_opening) {
        // Moving off the link before letting go cancels, as in a browser.
        NSURL *pressed = _link;
        _opening = NO;
        [self pointAt:event];
        if (pressed && [_link isEqual:pressed]) [self openLink:pressed];
        return;
    }
    [self report:event action:GHOSTTY_MOUSE_ACTION_RELEASE button:GHOSTTY_MOUSE_BUTTON_LEFT];
}

- (void)rightMouseDown:(NSEvent *)event {
    [self.window makeFirstResponder:self];
    [self report:event action:GHOSTTY_MOUSE_ACTION_PRESS button:GHOSTTY_MOUSE_BUTTON_RIGHT];
}
- (void)rightMouseDragged:(NSEvent *)event { [self report:event action:GHOSTTY_MOUSE_ACTION_MOTION button:GHOSTTY_MOUSE_BUTTON_RIGHT]; }
- (void)rightMouseUp:(NSEvent *)event { [self report:event action:GHOSTTY_MOUSE_ACTION_RELEASE button:GHOSTTY_MOUSE_BUTTON_RIGHT]; }

static GhosttyMouseButton other_button(NSEvent *event) { return event.buttonNumber == 2 ? GHOSTTY_MOUSE_BUTTON_MIDDLE : GHOSTTY_MOUSE_BUTTON_UNKNOWN; }
- (void)otherMouseDown:(NSEvent *)event { if (other_button(event)) [self report:event action:GHOSTTY_MOUSE_ACTION_PRESS button:other_button(event)]; }
- (void)otherMouseDragged:(NSEvent *)event { if (other_button(event)) [self report:event action:GHOSTTY_MOUSE_ACTION_MOTION button:other_button(event)]; }
- (void)otherMouseUp:(NSEvent *)event { if (other_button(event)) [self report:event action:GHOSTTY_MOUSE_ACTION_RELEASE button:other_button(event)]; }

- (void)mouseMoved:(NSEvent *)event { [self pointAt:event]; [self report:event action:GHOSTTY_MOUSE_ACTION_MOTION button:GHOSTTY_MOUSE_BUTTON_UNKNOWN]; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *area in self.trackingAreas) [self removeTrackingArea:area];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect owner:self userInfo:nil]];
}

- (void)scrollWheel:(NSEvent *)event {
    _wheel += event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / _cellHeight : event.scrollingDeltaY;
    int lines = (int)_wheel;
    _wheel -= lines;
    BOOL fullScreen = self.fullScreen;
    for (int i = 0; i < abs(lines); i++) {
        if ([self report:event action:GHOSTTY_MOUSE_ACTION_PRESS button:lines > 0 ? GHOSTTY_MOUSE_BUTTON_FOUR : GHOSTTY_MOUSE_BUTTON_FIVE]) continue;
        // Full-screen programs keep no history here, so the wheel sends arrow keys.
        if (fullScreen)
            [self send:[self mode:GHOSTTY_MODE_CURSOR_KEYS] ? (lines > 0 ? @"\x1bOA" : @"\x1bOB") : (lines > 0 ? @"\x1b[A" : @"\x1b[B")];
        else [self scroll:GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA by:lines > 0 ? -1 : 1];
    }
}
@end

// One view per session panel. Only panels may ask for one: the message must come
// from a /pane/ page on our own server, never from a generated canvas.
@interface Terminals : NSObject <WKScriptMessageHandlerWithReply>
@property(weak) WKWebView *web;
@property NSMutableDictionary<NSString *, TerminalPane *> *panes;
@end

@implementation Terminals
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message
                 replyHandler:(void (^)(id, NSString *))reply {
    NSURL *from = message.frameInfo.request.URL, *page = self.web.URL;
    NSDictionary *body = message.body;
    BOOL trusted = [from.host isEqual:page.host] && [from.port isEqual:page.port] &&
        [from.path rangeOfString:@"^/pane/[a-f0-9]{64}$" options:NSRegularExpressionSearch].location != NSNotFound;
    if (!trusted || ![body isKindOfClass:NSDictionary.class]) return reply(nil, @"Not a session panel");
    NSString *op = body[@"op"];
    TerminalPane *pane = self.panes[from.path];
    if ([op isEqual:@"open"]) {
        [pane removeFromSuperview];
        pane = [[TerminalPane alloc] initWithFrame:NSZeroRect];
        if (!pane) return reply(nil, @"Terminal unavailable");
        pane.web = self.web;
        pane.frameInfo = message.frameInfo;
        self.panes[from.path] = pane;
        [self.web.superview addSubview:pane positioned:NSWindowAbove relativeTo:self.web];
        [pane setOptions:body[@"options"]];
    }
    if (!pane) return reply(nil, @"No terminal");
    if ([op isEqual:@"write"]) [pane write:[[NSData alloc] initWithBase64EncodedString:body[@"data"] options:0]];
    else if ([op isEqual:@"options"]) [pane setOptions:body[@"options"]];
    else if ([op isEqual:@"paste"]) [pane pasteText:body[@"text"]];
    else if ([op isEqual:@"focus"]) { if (!pane.hidden) [pane.window makeFirstResponder:pane]; }
    else if ([op isEqual:@"picture"]) return reply([pane picture], nil);
    else if ([op isEqual:@"place"]) {
        BOOL show = [body[@"visible"] boolValue];
        NSRect box = NSMakeRect([body[@"x"] doubleValue], [body[@"y"] doubleValue], [body[@"width"] doubleValue], [body[@"height"] doubleValue]);
        // A covered view keeps its place, so a session can start behind a dialog.
        if (!NSIsEmptyRect(box)) {
            pane.frame = [self.web convertRect:box toView:self.web.superview];
            [pane fit];
        }
        if (!show && pane.window.firstResponder == pane) [pane.window makeFirstResponder:self.web];
        if (pane.hidden == show) { pane.hidden = !show; [pane schedule]; pane.needsDisplay = YES; }
    } else if ([op isEqual:@"close"]) {
        if (pane.window.firstResponder == pane) [pane.window makeFirstResponder:self.web];
        [pane removeFromSuperview];
        [self.panes removeObjectForKey:from.path];
    }
    reply(pane.grid, nil);
}
@end

void attach_terminals(WKWebView *web) {
    // Holding a key repeats it, as terminals do, rather than offering accents.
    [NSUserDefaults.standardUserDefaults registerDefaults:@{@"ApplePressAndHoldEnabled": @NO}];
    ghostty_sys_set(GHOSTTY_SYS_OPT_DECODE_PNG, (void *)decode_png);
    Terminals *terminals = [Terminals new];
    terminals.web = web;
    terminals.panes = [NSMutableDictionary new];
    [web.configuration.userContentController addScriptMessageHandlerWithReply:terminals contentWorld:WKContentWorld.pageWorld name:@"terminal"];
}
