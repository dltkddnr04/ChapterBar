#ifndef CB_PLATFORM_H
#define CB_PLATFORM_H
#import <Cocoa/Cocoa.h>
#import "timeline.h"
BOOL closeExperimentRequested(void);
BOOL configureEmptyEscape(NSTouchBar *bar);
CGFloat preferredPanelWidth(BOOL emptyEscapeConfigured);
BOOL CBVoidCall(id target,SEL selector,NSArray *arguments);
id CBObjectCall(id target,SEL selector);
BOOL CBModalPlacement(id target,SEL selector,id bar,id link);
BOOL CBTrayPresence(NSString *identifier,BOOL visible);
BOOL CBCloseBox(BOOL visible);
@interface PlaybackPanel : NSView
@property(strong) NSButton *button;
@property(strong) Timeline *timeline;
@property NSSize lastLoggedSize;
@property CGFloat widthBudget;
@property CGFloat baseWidthBudget;
@property BOOL compactInsetsEnabled;
@property NSUInteger attachmentGeneration;
@property(copy) void (^attachmentChanged)(BOOL);
@end
#endif
