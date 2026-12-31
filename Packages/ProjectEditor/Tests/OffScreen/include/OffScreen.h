#import <AppKit/AppKit.h>

/// Whether tests may use the screen of this Mac. Only GitHub's machines are nobody's.
bool OffScreenHasScreen(void);

/// How often the real clipboard has changed. It is only counted, never read.
long OffScreenRealClipboardChanges(void);

/// A window that is on no screen and says that it can be seen. So what comes into sight in it fades and hears that it is there,
/// as on a screen.
NSWindow *_Nonnull OffScreenSeenWindow(NSSize size);

/// One that also says it has the keyboard. It never does: what is typed on this Mac doesn't reach it.
NSWindow *_Nonnull OffScreenKeyWindow(NSSize size);
