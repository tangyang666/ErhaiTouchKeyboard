// SPDX-License-Identifier: BSD-2-Clause-Patent
// The local Swift panel replaces KeyView. Keep TouchKeyboard.m's palette contract.
#import "GlassFocus.h"
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <InputMethodKit/InputMethodKit.h>

static void (^changed)(GlassFocus, NSRect);
static __weak id current;
static NSUInteger generation;

void GlassObserve(void (^handler)(GlassFocus, NSRect)) {
    changed = [handler copy];
}

void GlassForget(void) {
    ++generation;
    current = nil;
}

@interface TouchKeyboardController : IMKInputController
@end

@implementation TouchKeyboardController
- (void)activateServer:(id)sender {
    id<IMKTextInput> client = sender;
    current = self;
    const NSUInteger token = ++generation;
    changed(GlassFocusChanging, NSZeroRect);
    // The client can be busy changing focus. Never request the contents of its document.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (token != generation) return;
        NSRect caret = NSZeroRect;
        BOOL field = NO;
        @try {
            field = client && client.length != INT_MAX &&
                    ![client.validAttributesForMarkedText containsObject:@"__NSUsesFloatingInputWindow"];
            if (field) [client attributesForCharacterIndex:0 lineHeightRectangle:&caret];
        } @catch (NSException *exception) {
            // An IMK client can disconnect during the synchronous query.
            field = NO;
        }
        if (token == generation) changed(field ? GlassFocusField : GlassFocusEmpty, caret);
    });
}

- (void)deactivateServer:(id)sender {
    (void)sender;
    if (current != self) return;
    GlassForget();
    const NSUInteger token = generation;
    changed(GlassFocusChanging, NSZeroRect);
    // v0.16.0 measured up to 260 ms between fields. Delay only the visual dismissal.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (token == generation) changed(GlassFocusEmpty, NSZeroRect);
    });
}
@end

static IMKServer *server;

BOOL GlassCanTerminate(void) {
    return [server paletteWillTerminate];
}

#if !ERHAI_SIMULATED
@interface NSEvent (ErhaiTouchKeyboard)
+ (id)addBackgroundTouchMonitorWithHandler:(void (^)(void))handler;
@end

BOOL GlassServe(BOOL (^allowed)(void)) {
    static id monitor;
    NSBundle *app = NSBundle.mainBundle;
    server = [[IMKServer alloc] initWithName:[app objectForInfoDictionaryKey:@"InputMethodConnectionName"]
                            bundleIdentifier:app.bundleIdentifier];
    if (!server) return NO;
    // As in TouchKeyboard.m, let AppKit re-evaluate a web view's first responder after a tap.
    monitor = [NSEvent addBackgroundTouchMonitorWithHandler:^{
        for (NSNumber *after in @[@0.25, @(NSEvent.doubleClickInterval + 0.1)])
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(after.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (!allowed()) return;
                const pid_t front = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
                if (front <= 0) return;
                NSAppleEventDescriptor *nothing = [NSAppleEventDescriptor
                    appleEventWithEventClass:kASAppleScriptSuite eventID:kASLaunchEvent
                    targetDescriptor:[NSAppleEventDescriptor descriptorWithProcessIdentifier:front]
                    returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
                [nothing sendEventWithOptions:NSAppleEventSendNoReply | NSAppleEventSendNeverInteract timeout:0 error:nil];
            });
    }];
    if (!monitor) NSLog(@"Touch focus refresh is unavailable");
    return YES;
}
#endif
