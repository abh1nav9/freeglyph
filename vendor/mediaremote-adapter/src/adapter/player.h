// Added by FreeGlyph.
#import <Foundation/Foundation.h>

// Streams a list of every application that has media, and the details of one of them:
// the pinned one while it has media, otherwise the now playing application.
void streamPlayers(NSString *pinned);
// macOS sends every command to the active application, whatever target is asked for, so check before sending.
BOOL isActiveApp(NSString *bundleIdentifier);
