// SPDX-License-Identifier: BSD-2-Clause-Patent
// Compile this test alone with ERHAI_SIMULATED. No server, real client or HID.
#if !ERHAI_SIMULATED
#error This test must not register a palette
#endif
#import "../Sources/GlassFocus.m"
#include <assert.h>

@interface Palette : NSObject
@property BOOL paletteWillTerminate;
@end
@implementation Palette
@end

@interface Field : NSObject
@property NSInteger length;
@property NSArray *validAttributesForMarkedText;
@property BOOL disconnected;
@property NSRect rect;
@end

@implementation Field
- (NSDictionary *)attributesForCharacterIndex:(NSUInteger)i lineHeightRectangle:(NSRect *)rect {
    assert(i == 0);
    if (self.disconnected) [NSException raise:NSPortReceiveException format:@"client quit"];
    *rect = self.rect;
    return @{};
}
@end

static void runFor(double seconds) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void) {
    @autoreleasepool {
        TouchKeyboardController *a = [TouchKeyboardController new], *b = [TouchKeyboardController new];
        Palette *palette = [Palette new];
        server = (IMKServer *)palette;
        assert(!GlassCanTerminate());
        palette.paletteWillTerminate = YES;
        assert(GlassCanTerminate());
        server = nil;
        Field *field = [Field new];
        field.rect = NSMakeRect(240, 86, 0, 22);
        __block int resets = 0, fields = 0, empty = 0;
        GlassObserve(^(GlassFocus state, NSRect rect) {
            switch (state) {
                case GlassFocusChanging: ++resets; break;
                case GlassFocusField: assert(NSEqualRects(field.rect, rect)); ++fields; break;
                case GlassFocusEmpty: ++empty; break;
            }
        });
        [a activateServer:field];
        [b activateServer:field];
        [a deactivateServer:field];
        assert(resets == 2 && !fields);
        runFor(0.04);
        assert(fields == 1 && !empty);
        [b deactivateServer:field];
        assert(resets == 3 && !empty);
        [a activateServer:field];
        runFor(0.34);
        assert(fields == 2 && !empty);
        [a deactivateServer:field];
        runFor(0.34);
        assert(empty == 1);
        field.length = INT_MAX;
        [a activateServer:field];
        runFor(0.04);
        field.length = 0;
        field.validAttributesForMarkedText = @[@"__NSUsesFloatingInputWindow"];
        [a activateServer:field];
        runFor(0.04);
        field.validAttributesForMarkedText = @[];
        field.disconnected = YES;
        [a activateServer:field];
        runFor(0.04);
        assert(empty == 4 && fields == 2);
        field.disconnected = NO;
        [b activateServer:field];
        GlassForget();
        runFor(0.04);
        assert(empty == 4 && fields == 2);
        puts("PASS IMK exit veto, ordering, delayed handoff, zero-width caret, Finder, absent/disconnected fields, withdrawal");
    }
    return 0;
}
