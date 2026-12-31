#include <stdbool.h>

/// Whether tests may use the screen of this Mac. Only GitHub's machines are nobody's.
bool OffScreenHasScreen(void);

/// How often the real clipboard has changed. It is only counted, never read.
long OffScreenRealClipboardChanges(void);
