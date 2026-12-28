#import "status_menu.h"

static const CGFloat CBMenuRowHeight=24;

// Used only when AppKit actually presents oversized rows. The NSMenuItem
// remains the source of truth for validation, selection and submenus.
@interface CBMenuRow : NSView
@property BOOL stateColumn,active;
@end
@implementation CBMenuRow
- (void)drawRect:(NSRect)dirty {
    NSMenuItem *item=self.enclosingMenuItem;
    if(!item)return;
    NSRect r=self.bounds;
    BOOL selected=item.enabled&&item.highlighted;
    if(selected){
        [NSColor.selectedContentBackgroundColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r,5,0) xRadius:7 yRadius:7] fill];
    }
    NSColor *ink=!item.enabled?NSColor.disabledControlTextColor:
        (selected?NSColor.selectedMenuItemTextColor:NSColor.labelColor);
    NSDictionary *style=@{NSFontAttributeName:[NSFont menuFontOfSize:0],NSForegroundColorAttributeName:ink};
    CGFloat y=NSMidY(r);
    NSSize size=[item.title sizeWithAttributes:style];
    [item.title drawAtPoint:NSMakePoint(self.stateColumn?30:16,y-size.height/2) withAttributes:style];
    NSBezierPath *mark=[NSBezierPath bezierPath];
    if(item.state==NSControlStateValueOn){
        [mark moveToPoint:NSMakePoint(14,y)];
        [mark lineToPoint:NSMakePoint(17,y-3)];
        [mark lineToPoint:NSMakePoint(22,y+4)];
    }
    if(item.hasSubmenu){
        [mark moveToPoint:NSMakePoint(NSMaxX(r)-25,y+4)];
        [mark lineToPoint:NSMakePoint(NSMaxX(r)-21,y)];
        [mark lineToPoint:NSMakePoint(NSMaxX(r)-25,y-4)];
    }
    mark.lineWidth=1.75;mark.lineJoinStyle=NSLineJoinStyleRound;mark.lineCapStyle=NSLineCapStyleRound;
    [ink setStroke];[mark stroke];
}
- (BOOL)acceptsFirstResponder {
    // Accepting focus at menu creation would skip the submenus and
    // preselect the first command before the user moves the selection.
    NSMenuItem *item=self.enclosingMenuItem;
    return self.active&&item.enabled&&!item.hasSubmenu&&item.action;
}
- (void)activateItem {
    NSMenuItem *item=self.enclosingMenuItem;
    if(!item.enabled||item.hasSubmenu||!item.action)return;
    NSMenu *menu=item.menu;
    NSInteger index=[menu indexOfItem:item];
    if(!menu||index<0||index>=menu.numberOfItems)return;
    [menu cancelTracking];
    [menu performActionForItemAtIndex:index];
}
- (void)mouseUp:(NSEvent *)event {
    if(NSPointInRect([self convertPoint:event.locationInWindow fromView:nil],self.bounds))
        [self activateItem];
}
- (void)keyDown:(NSEvent *)event {
    NSString *characters=event.charactersIgnoringModifiers;
    unichar key=characters.length==1?[characters characterAtIndex:0]:0;
    if(!(event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption))&&
       (key==NSCarriageReturnCharacter||key==NSEnterCharacter||key==' ')){
        if(!event.isARepeat&&self.acceptsFirstResponder)[self activateItem];
        return;
    }
    [super keyDown:event];
}
@end

@interface CBStatusMenu ()
@property(strong) NSTimer *rowCheck;
@property BOOL hasChoices;
@end

@implementation CBStatusMenu
- (NSMenuItem *)addCommand:(NSString *)title target:(id)target action:(SEL)action {
    NSMenuItem *item=[[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];
    item.target=target;
    [self addItem:item];
    return item;
}
- (NSMenuItem *)addChoice:(NSString *)title target:(id)target action:(SEL)action {
    // Reserve the same leading column when every toggle is off.
    self.hasChoices=YES;
    return [self addCommand:title target:target action:action];
}
- (NSMenuItem *)firstVisibleRow {
    for(NSMenuItem *item in self.itemArray)if(!item.hidden&&!item.separatorItem)return item;
    return nil;
}
- (void)useCompactRowsWithWidth:(CGFloat)width {
    BOOL stateColumn=self.hasChoices;
    NSFont *font=[NSFont menuFontOfSize:0];
    for(NSMenuItem *item in self.itemArray){
        if(!item.hidden&&item.state!=NSControlStateValueOff)stateColumn=YES;
    }
    for(NSMenuItem *item in self.itemArray){
        if(item.separatorItem||item.hidden)continue;
        CGFloat text=ceil([item.title sizeWithAttributes:@{NSFontAttributeName:font}].width);
        width=fmax(width,(stateColumn?30:16)+text+(item.hasSubmenu?36:16));
    }
    for(NSMenuItem *item in self.itemArray){
        if(item.separatorItem||item.hidden||item.view)continue;
        CBMenuRow *row=[[CBMenuRow alloc] initWithFrame:NSMakeRect(0,0,width,CBMenuRowHeight)];
        // A late size correction can run after keyboard navigation began.
        row.active=item.highlighted;
        row.stateColumn=stateColumn;row.autoresizingMask=NSViewWidthSizable;
        item.view=row;
    }
}
- (void)prepareRowsForEvent:(NSEvent *)event {
    for(NSMenuItem *item in self.itemArray)
        if([item.view isKindOfClass:CBMenuRow.class])item.view=nil;
    // On keyboard entry AppKit advances twice if the first selectable
    // item already has a view. Let it select and handle queued keys on
    // native items. The live size check preserves that selection.
    if(self.supermenu&&event.type==NSEventTypeKeyDown)return;
    // Measure a single row before presentation. The difference cancels
    // out OS-dependent menu insets, separators and hidden commands.
    NSMenuItem *sample=self.firstVisibleRow;
    if(!sample||sample.view)return;
    NSSize size=self.size;
    sample.view=[[NSView alloc] initWithFrame:NSMakeRect(0,0,size.width,CBMenuRowHeight)];
    BOOL expanded=self.size.height<size.height-.5;
    sample.view=nil;
    if(expanded)[self useCompactRowsWithWidth:size.width];
}
- (void)willHighlightRow:(NSMenuItem *)item {
    for(NSMenuItem *command in self.itemArray){
        if(![command.view isKindOfClass:CBMenuRow.class])continue;
        CBMenuRow *view=(CBMenuRow *)command.view;
        if(view.active==(command==item))continue;
        view.active=command==item;
        view.needsDisplay=YES;
    }
}
- (void)endRowCheck {
    [self.rowCheck invalidate];self.rowCheck=nil;
}
- (void)scheduleRowCheck:(NSInteger)attempt {
    __weak CBStatusMenu *weakSelf=self;
    NSTimer *check=[NSTimer timerWithTimeInterval:attempt?1./60:0 repeats:NO block:^(NSTimer *timer) {
        CBStatusMenu *menu=weakSelf;
        if(menu.rowCheck!=timer)return;
        NSRect frame=menu.firstVisibleRow.accessibilityFrame;
        if(menu.rowCheck!=timer)return;
        menu.rowCheck=nil;
        if(NSHeight(frame)<=0&&attempt<2)[menu scheduleRowCheck:attempt+1];
        else if(NSHeight(frame)>CBMenuRowHeight+.5)[menu useCompactRowsWithWidth:NSWidth(frame)];
    }];
    self.rowCheck=check;
    [NSRunLoop.mainRunLoop addTimer:check forMode:NSRunLoopCommonModes];
}
- (void)beginRowCheck {
    [self endRowCheck];
    // Reading live frames inside menuNeedsUpdate: can reopen a menu
    // recursively. Check after attachment in case actual padding differs.
    NSMenuItem *sample=self.firstVisibleRow;
    if(sample&&!sample.view)[self scheduleRowCheck:0];
}
@end
