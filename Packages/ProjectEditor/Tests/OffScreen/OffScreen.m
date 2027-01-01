// Being linked into the tests is enough: this runs before the first of them, so no test can forget it.
//
// - Every process with these tests has a clipboard of its own, also for what AppKit itself copies and pastes.
// - On a person's Mac no window gets onto the screen, takes the keyboard or shows anything in the Dock, also when the
//   code under test asks for it. A popover stays away with the window it hangs from.

@import AppKit;
@import ObjectiveC.runtime;
#import "OffScreen.h"

bool OffScreenHasScreen(void) {
    return [NSProcessInfo.processInfo.environment[@"GITHUB_ACTIONS"] isEqualToString:@"true"];
}

/// Gives a method another body and returns the one it had.
static IMP replace(Class class, SEL selector, id body) {
    Method method = class_getInstanceMethod(class, selector);
    if (!method) {
        // A silent gap here would end on somebody's screen.
        fprintf(stderr, "OffScreen: %s has no %s any more.\n", class_getName(class), sel_getName(selector));
        abort();
    }
    IMP before = method_getImplementation(method);
    class_replaceMethod(class, selector, imp_implementationWithBlock(body), method_getTypeEncoding(method));
    return before;
}

@interface SeenWindow : NSWindow
@end

@implementation SeenWindow
- (BOOL)isVisible { return YES; }
@end

@interface KeyWindow : SeenWindow
@end

@implementation KeyWindow
- (BOOL)isKeyWindow { return YES; }
@end

static NSWindow *windowOf(Class class, NSSize size) {
    NSWindow *window = [[class alloc] initWithContentRect:(NSRect){NSZeroPoint, size} styleMask:NSWindowStyleMaskTitled
                                                  backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed = NO;
    return window;
}

NSWindow *OffScreenSeenWindow(NSSize size) { return windowOf(SeenWindow.class, size); }
NSWindow *OffScreenKeyWindow(NSSize size) { return windowOf(KeyWindow.class, size); }

// MARK: The clipboard

typedef NSPasteboard *(*Named)(id, SEL, NSPasteboardName);
/// Asked for before anything is replaced, and only to count its changes.
static NSPasteboard *realClipboard;

long OffScreenRealClipboardChanges(void) {
    return realClipboard.changeCount;
}

static void ownClipboard(void) {
    realClipboard = NSPasteboard.generalPasteboard;
    // The words last searched for and a copied style are shared between apps just like the clipboard.
    NSArray<NSPasteboardName> *shared = @[
        NSPasteboardNameGeneral, NSPasteboardNameFind, NSPasteboardNameFont, NSPasteboardNameRuler, NSPasteboardNameDrag,
    ];
    NSString *process = NSUUID.UUID.UUIDString;
    Class class = object_getClass(NSPasteboard.class);
    SEL named = @selector(pasteboardWithName:);
    __block Named realNamed;
    NSPasteboard *(^own)(id, NSPasteboardName) = ^(id self, NSPasteboardName name) {
        NSString *mine = [shared containsObject:name] ? [NSString stringWithFormat:@"tests-%@-%@", process, name] : name;
        return realNamed(self, named, mine);
    };
    realNamed = (Named)method_getImplementation(class_getInstanceMethod(class, named));
    replace(class, named, own);
    replace(class, @selector(generalPasteboard), ^(id self) {
        return own(self, NSPasteboardNameGeneral);
    });
}

// MARK: The screen

static void noWindows(void) {
    Class window = NSWindow.class;
    void (^nothing)(id) = ^(id self) {};
    void (^nothingFor)(id, id) = ^(id self, id sender) {};
    for (NSString *name in @[@"orderFrontRegardless", @"makeKeyWindow", @"makeMainWindow"]) {
        replace(window, NSSelectorFromString(name), nothing);
    }
    for (NSString *name in @[
        @"orderFront:", @"orderBack:", @"makeKeyAndOrderFront:", @"miniaturize:", @"deminiaturize:", @"toggleFullScreen:",
    ]) {
        replace(window, NSSelectorFromString(name), nothingFor);
    }
    SEL order = @selector(orderWindow:relativeTo:);
    __block void (*realOrder)(id, SEL, NSWindowOrderingMode, NSInteger);
    realOrder = (void *)replace(window, order, ^(id self, NSWindowOrderingMode mode, NSInteger other) {
        if (mode == NSWindowOut) realOrder(self, order, mode, other);
    });
    // Nobody can answer a sheet that isn't there, so it is cancelled and the test goes on.
    for (NSString *name in @[@"beginSheet:completionHandler:", @"beginCriticalSheet:completionHandler:"]) {
        replace(window, NSSelectorFromString(name), ^(id self, NSWindow *sheet, void (^done)(NSModalResponse)) {
            if (done) dispatch_async(dispatch_get_main_queue(), ^{ done(NSModalResponseCancel); });
        });
    }

    Class app = NSApplication.class;
    replace(app, @selector(runModalForWindow:), ^NSModalResponse(id self, NSWindow *asked) { return NSModalResponseAbort; });
    replace(app, @selector(activate), nothing);
    replace(app, NSSelectorFromString(@"activateIgnoringOtherApps:"), ^(id self, BOOL ignoring) {});
    replace(app, @selector(setActivationPolicy:), ^BOOL(id self, NSApplicationActivationPolicy policy) { return NO; });
    replace(app, @selector(requestUserAttention:), ^NSInteger(id self, NSRequestUserAttentionType type) { return 0; });

    replace(NSMenu.class, @selector(popUpMenuPositioningItem:atLocation:inView:),
            ^BOOL(id self, NSMenuItem *item, NSPoint place, NSView *view) { return NO; });
    replace(object_getClass(NSMenu.class), @selector(popUpContextMenu:withEvent:forView:),
            ^(id self, NSMenu *menu, NSEvent *event, NSView *view) {});
}

__attribute__((constructor)) static void start(void) {
    @autoreleasepool {
        ownClipboard();
        if (!OffScreenHasScreen()) noWindows();
    }
}
