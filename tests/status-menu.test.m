#import "../src/status_menu.h"
#include <assert.h>
#include <stdio.h>

@interface CBMenuTestTarget : NSObject
@property NSUInteger actions;
@end
@implementation CBMenuTestTarget
- (void)action:(NSMenuItem *)sender {self.actions++;}
@end

@interface CBDelayedRow : NSMenuItem
@property NSUInteger reads;
@property BOOL selected;
@end
@implementation CBDelayedRow
- (BOOL)isHighlighted {return self.selected;}
- (NSRect)accessibilityFrame {
    self.reads++;
    return self.reads==1?NSZeroRect:NSMakeRect(10,10,210,32);
}
@end

static void waitForRow(NSMenuItem *item){
    NSDate *until=[NSDate dateWithTimeIntervalSinceNow:.5];
    while(!item.view && until.timeIntervalSinceNow>0){
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    }
    assert(item.view&&NSHeight(item.view.frame)==24);
}

static void verifyDelayedLayout(void){
    CBStatusMenu *menu=[CBStatusMenu new];
    [menu addItemWithTitle:@"Hidden" action:NULL keyEquivalent:@""].hidden=YES;
    CBDelayedRow *item=[[CBDelayedRow alloc] initWithTitle:@"Visible" action:@selector(action:) keyEquivalent:@""];
    CBMenuTestTarget *target=[CBMenuTestTarget new];item.target=target;
    [menu addItem:item];
    item.reads=0;item.selected=YES;
    // Closing the menu before attachment must cancel the deferred check.
    [menu beginRowCheck];
    [menu endRowCheck];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.02]];
    assert(!item.reads&&!item.view);
    [menu beginRowCheck];
    waitForRow(item);
    assert(item.reads>=2);
    assert(item.view.acceptsFirstResponder);
    assert(!menu.itemArray.firstObject.view);
    [menu endRowCheck];
}

static void releaseInRow(NSMenuItem *item,CGFloat y){
    NSEvent *event=[NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:NSMakePoint(20,y)
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil eventNumber:0 clickCount:1 pressure:0];
    assert(item.view.enclosingMenuItem==item);
    [item.view mouseUp:event];
}

static void pressInRow(NSMenuItem *item,unichar key,BOOL repeat){
    NSString *s=[NSString stringWithCharacters:&key length:1];
    NSEvent *event=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil characters:s
        charactersIgnoringModifiers:s isARepeat:repeat keyCode:0];
    [item.view keyDown:event];
}

static CBDelayedRow *addRow(CBStatusMenu *menu,NSString *title,id target){
    CBDelayedRow *row=[[CBDelayedRow alloc] initWithTitle:title action:@selector(action:) keyEquivalent:@""];
    row.target=target;
    [menu addItem:row];
    return row;
}

static void verifyKeyboardEntry(void){
    CBStatusMenu *root=[CBStatusMenu new];
    CBStatusMenu *menu=[CBStatusMenu new];
    [root addItemWithTitle:@"Display" action:NULL keyEquivalent:@""].submenu=menu;
    menu.autoenablesItems=NO;
    CBMenuTestTarget *target=[CBMenuTestTarget new];
    CBDelayedRow *first=addRow(menu,@"Timeline",target);
    CBDelayedRow *second=addRow(menu,@"Wide",target);
    [menu addItem:NSMenuItem.separatorItem];
    CBDelayedRow *last=addRow(menu,@"Carousel",target);
    last.state=NSControlStateValueOn;
    menu.font=[NSFont menuFontOfSize:24];
    unichar arrow=NSRightArrowFunctionKey;
    NSString *s=[NSString stringWithCharacters:&arrow length:1];
    NSEvent *right=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:NSEventModifierFlagFunction|NSEventModifierFlagNumericPad timestamp:1
        windowNumber:0 context:nil characters:s charactersIgnoringModifiers:s isARepeat:NO keyCode:124];
    for(int pass=0;pass<4;pass++){
        first.hidden=pass==1;
        first.enabled=pass!=2;
        first.selected=second.selected=last.selected=NO;
        // Reopen after a pointer visit that installed the compact views.
        [menu prepareRowsForEvent:nil];
        assert(second.view&&last.view);
        [menu prepareRowsForEvent:right];
        [menu beginRowCheck];
        // AppKit must see native items when it processes the arrow and
        // any immediately queued Down or Return. Views skip the first item.
        assert(!first.view&&!second.view&&!last.view);
        assert(first.hidden==(pass==1)&&first.enabled==(pass!=2)&&second.enabled&&last.enabled);
        CBDelayedRow *selected=(pass==0||pass==3)?first:second;
        [menu willHighlightRow:selected];
        if(pass==3){
            selected=second;
            [menu willHighlightRow:selected];
        }
        selected.selected=YES;
        waitForRow(selected);
        assert(selected.view.acceptsFirstResponder&&!last.view.acceptsFirstResponder);
        assert(first.hidden==(pass==1)&&first.enabled==(pass!=2)&&second.enabled&&last.enabled);
        assert(last.state==NSControlStateValueOn);
        pressInRow(selected,NSCarriageReturnCharacter,NO);
        assert(target.actions==(NSUInteger)pass+1);
        [menu willHighlightRow:last];
        assert(!selected.view.acceptsFirstResponder&&last.view.acceptsFirstResponder);
        [menu endRowCheck];
    }
    assert(root.itemArray.firstObject.submenu==menu);
    puts("PASS: native keyboard entry and selection preserved through compact submenu layout");
}

static void verifyMenu(NSArray<NSString *> *labels,BOOL topLevel){
    CBStatusMenu *menu=[CBStatusMenu new];
    menu.autoenablesItems=NO;
    CBMenuTestTarget *target=[CBMenuTestTarget new];
    for(NSString *title in labels){
        if(!title.length){[menu addItem:NSMenuItem.separatorItem];continue;}
        [menu addCommand:title target:target action:@selector(action:)];
    }
    NSMenuItem *first=menu.itemArray.firstObject;
    NSMenuItem *last=menu.itemArray.lastObject;
    if(topLevel){
        first.enabled=NO;
        [menu itemAtIndex:2].submenu=[[CBStatusMenu alloc] initWithTitle:@"Display Mode"];
    }else first.state=NSControlStateValueOn;
    CGFloat native=menu.size.height;
    last.hidden=YES;
    CGFloat pitch=native-menu.size.height;
    last.hidden=NO;
    [menu prepareRowsForEvent:nil];
    CGFloat original=menu.size.height;
    if(pitch<=24)assert(!first.view&&original==native);
    // Increase the line box without changing the visible 13pt title.
    // On macOS 27 the same eight items now measure 299pt instead of 235pt.
    NSUInteger count=0;
    for(NSMenuItem *item in menu.itemArray){
        if(item.separatorItem)continue;
        item.view=nil;count++;
        NSMutableAttributedString *label=[[NSMutableAttributedString alloc] initWithString:item.title
             attributes:@{NSFontAttributeName:[NSFont menuFontOfSize:13]}];
        [label appendAttributedString:[[NSAttributedString alloc] initWithString:@"\u200b"
             attributes:@{NSFontAttributeName:[NSFont menuFontOfSize:22]}]];
        item.attributedTitle=label;
    }
    // Older AppKit versions may ignore zero-width characters for sizing.
    if(menu.size.height<=original+1){
        for(NSMenuItem *item in menu.itemArray)if(!item.separatorItem)item.attributedTitle=nil;
        menu.font=[NSFont menuFontOfSize:24];
    }
    CGFloat expanded=menu.size.height;
    NSFont *expandedFont=menu.font;
    NSArray *expandedTitles=[menu.itemArray valueForKey:@"attributedTitle"];
    [menu prepareRowsForEvent:nil];
    assert(menu.size.height<expanded);
    assert(menu.size.height==native+(24-pitch)*count);
    for(NSMenuItem *item in menu.itemArray){
        if(item.separatorItem){assert(!item.view);continue;}
        assert(NSHeight(item.view.frame)==24);
        assert(item.target==target && item.action==@selector(action:));
    }
    if(topLevel)assert(!first.enabled && [menu itemAtIndex:2].hasSubmenu);
    else assert(first.state==NSControlStateValueOn);
    CGFloat height=menu.size.height;
    last.hidden=YES;
    [menu prepareRowsForEvent:nil];
    assert(menu.size.height==height-24);
    last.hidden=NO;
    [menu prepareRowsForEvent:nil];
    assert(menu.size.height==height);
    releaseInRow(last,25);
    last.enabled=NO;
    releaseInRow(last,12);
    if(topLevel)releaseInRow([menu itemAtIndex:2],12);
    assert(target.actions==0);
    last.enabled=YES;
    releaseInRow(last,12);
    assert(target.actions==1);
    [menu performActionForItemAtIndex:menu.numberOfItems-1];
    assert(target.actions==2);
    assert(!last.view.acceptsFirstResponder);
    if(topLevel){
        [menu willHighlightRow:first];
        assert(!first.view.acceptsFirstResponder);
        [menu willHighlightRow:[menu itemAtIndex:2]];
        assert(![menu itemAtIndex:2].view.acceptsFirstResponder);
    }
    [menu willHighlightRow:last];
    assert(last.view.acceptsFirstResponder);
    pressInRow(last,NSCarriageReturnCharacter,YES);
    assert(target.actions==2);
    pressInRow(last,NSCarriageReturnCharacter,NO);
    pressInRow(last,NSEnterCharacter,NO);
    pressInRow(last,' ',NO);
    assert(target.actions==5);
    [menu willHighlightRow:nil];
    assert(!last.view.acceptsFirstResponder);
    pressInRow(last,NSCarriageReturnCharacter,NO);
    assert(target.actions==5);
    // The same menu is reused across openings. Alternate row metrics,
    // including consecutive repeats, to catch stale views and stale height.
    for(NSNumber *expandedRow in @[@NO,@YES,@NO,@YES,@YES,@NO,@NO,@YES,@NO]){
        BOOL wide=expandedRow.boolValue;
        menu.font=wide?expandedFont:[NSFont menuFontOfSize:0];
        NSUInteger i=0;
        for(NSMenuItem *item in menu.itemArray){
            id title=expandedTitles[i++];
            if(!item.separatorItem)item.attributedTitle=wide&&title!=NSNull.null?title:nil;
        }
        [menu prepareRowsForEvent:nil];
        [menu beginRowCheck];
        assert(menu.size.height==(wide?height:original));
        if(wide)assert(NSHeight(last.view.frame)==24);
        else if(pitch<=24)assert(!last.view);
        [menu endRowCheck];
    }
}

static void verifyToggleColumn(void){
    CBStatusMenu *menu=[CBStatusMenu new];
    menu.autoenablesItems=NO;
    CBMenuTestTarget *target=[CBMenuTestTarget new];
    NSMenuItem *check=[menu addCommand:@"업데이트 확인…" target:target action:@selector(action:)];
    NSMenuItem *toggle=[menu addChoice:@"자동 업데이트" target:target action:@selector(action:)];
    menu.font=[NSFont menuFontOfSize:24]; // exercise the compact path
    for(NSNumber *enabled in @[@NO,@YES,@NO]){
        toggle.state=enabled.boolValue?NSControlStateValueOn:NSControlStateValueOff;
        [menu prepareRowsForEvent:nil];
        for(NSMenuItem *item in @[check,toggle]){
            assert(NSHeight(item.view.frame)==24);
            assert([[item.view valueForKey:@"stateColumn"] boolValue]);
        }
    }
    puts("PASS: compact update menu reserves the checkmark column when automatic updates are off");
}
int main(void){@autoreleasepool{
    [NSApplication sharedApplication];
    verifyMenu(@[@"ChapterBar v0.4.1",@"",@"표시 모드",@"재생바 구성",@"시간 표시",@"",@"설정",@"업데이트",
                 @"",@"ChapterBar 활성화",@"ChapterBar 종료"],YES);
    verifyMenu(@[@"Timeline",@"Wide",@"Chapter Carousel"],NO);
    verifyMenu(@[@"현재 재생 시간",@"남은 시간",@"",@"Touch Bar 시간 표시 잠금"],NO);
    verifyMenu(@[@"재생바",@"챕터명",@"히트맵"],NO);
    verifyDelayedLayout();
    verifyKeyboardEntry();
    verifyToggleColumn();
    puts("PASS: compact status menu rows, separators, submenus, state, visibility and actions");
    return 0;
}}
