#import <Cocoa/Cocoa.h>

// Keep AppKit's normal menu rows. Some presentations add eight points of
// vertical padding to each item without changing the text or separators.
@interface CBStatusMenu : NSMenu
- (NSMenuItem *)addCommand:(NSString *)title target:(id)target action:(SEL)action;
- (NSMenuItem *)addChoice:(NSString *)title target:(id)target action:(SEL)action;
- (void)prepareRowsForEvent:(NSEvent *)event;
- (void)willHighlightRow:(NSMenuItem *)item;
- (void)beginRowCheck;
- (void)endRowCheck;
@end
