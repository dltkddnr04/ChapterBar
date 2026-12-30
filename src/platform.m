#import "platform.h"
#import <objc/runtime.h>
#import <dlfcn.h>
#import <string.h>
static NSString *const emptyEscapeID=@"local.touchbarchapters.experimental.empty-escape";
static const char *unqualified(const char *s){while(*s&&strchr("rnNoORV",*s))s++;return s;}
static BOOL objectType(const char *s){return *unqualified(s)=='@';}
BOOL CBVoidCall(id target,SEL sel,NSArray *args){
    @try{
        NSMethodSignature *sig=[target methodSignatureForSelector:sel];
        if(!sig||strcmp(unqualified(sig.methodReturnType),@encode(void))||sig.numberOfArguments!=args.count+2)return NO;
        NSInvocation *inv=[NSInvocation invocationWithMethodSignature:sig];inv.target=target;inv.selector=sel;
        for(NSUInteger i=0;i<args.count;i++){if(!objectType([sig getArgumentTypeAtIndex:i+2]))return NO;__unsafe_unretained id arg=args[i]==NSNull.null?nil:args[i];[inv setArgument:&arg atIndex:i+2];}
        [inv invoke];return YES;
    }@catch(NSException *e){NSLog(@"Private API %@ rejected: %@",NSStringFromSelector(sel),e.name);return NO;}
}
id CBObjectCall(id target,SEL sel){
    @try{NSMethodSignature *sig=[target methodSignatureForSelector:sel];if(!sig||sig.numberOfArguments!=2||!objectType(sig.methodReturnType))return nil;
        NSInvocation *inv=[NSInvocation invocationWithMethodSignature:sig];inv.target=target;inv.selector=sel;[inv invoke];__unsafe_unretained id value=nil;[inv getReturnValue:&value];return value;
    }@catch(NSException *e){NSLog(@"Private API %@ rejected: %@",NSStringFromSelector(sel),e.name);return nil;}
}
BOOL CBModalPlacement(id target,SEL sel,id bar,id link){
    @try{NSMethodSignature *sig=[target methodSignatureForSelector:sel];if(!sig||sig.numberOfArguments!=5||strcmp(unqualified(sig.methodReturnType),@encode(void))||!objectType([sig getArgumentTypeAtIndex:2])||!objectType([sig getArgumentTypeAtIndex:4]))return NO;
        const char *t=unqualified([sig getArgumentTypeAtIndex:3]);if(!*t||!strchr("qQlLiIsS",*t)||t[1])return NO;
        NSInvocation *inv=[NSInvocation invocationWithMethodSignature:sig];inv.target=target;inv.selector=sel;__unsafe_unretained id b=bar,l=link;uint64_t zero=0;[inv setArgument:&b atIndex:2];[inv setArgument:&zero atIndex:3];[inv setArgument:&l atIndex:4];[inv invoke];return YES;
    }@catch(NSException *e){NSLog(@"Private modal placement rejected: %@",e.name);return NO;}
}
// C symbols have no runtime type encodings. Keep the known ABI in one place;
// missing symbols fail closed. These calls remain platform-version dependent.
BOOL CBTrayPresence(NSString *identifier,BOOL visible){void *h=dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation",RTLD_LAZY|RTLD_LOCAL);if(!h)return NO;void (*p)(NSString *,BOOL)=dlsym(h,"DFRElementSetControlStripPresenceForIdentifier");if(p)p(identifier,visible);dlclose(h);return p!=NULL;}
BOOL CBCloseBox(BOOL visible){void *h=dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation",RTLD_LAZY|RTLD_LOCAL);if(!h)return NO;void (*p)(BOOL)=dlsym(h,"DFRSystemModalShowsCloseBoxWhenFrontMost");if(p)p(visible);dlclose(h);return p!=NULL;}
@interface EmptyEscapeView : NSView
@end
@implementation EmptyEscapeView
- (NSSize)intrinsicContentSize { return NSMakeSize(0,30); }
- (BOOL)acceptsFirstResponder { return NO; }
@end
BOOL closeExperimentRequested(void) {
#if defined(__arm64__) || defined(__aarch64__)
    NSArray *args=NSProcessInfo.processInfo.arguments;
    return ![args containsObject:@"--show-close-box"];
#else
    return NO;
#endif
}
BOOL configureEmptyEscape(NSTouchBar *bar) {
    SEL set=NSSelectorFromString(@"setEscapeKeyReplacementItemIdentifier:");
    SEL get=NSSelectorFromString(@"escapeKeyReplacementItemIdentifier");
    SEL getItem=NSSelectorFromString(@"escapeKeyReplacementItem");
    SEL setItem=NSSelectorFromString(@"setEscapeKeyReplacementItem:");
    NSSet *original=bar.templateItems;
    @try {
        NSCustomTouchBarItem *empty=[[NSCustomTouchBarItem alloc] initWithIdentifier:emptyEscapeID];
        empty.view=[[EmptyEscapeView alloc] initWithFrame:NSMakeRect(0,0,0,30)];
        bar.templateItems=[original setByAddingObject:empty];
        if(CBVoidCall(bar,set,@[emptyEscapeID])){}
        else if(CBVoidCall(bar,setItem,@[empty])){}
        else {bar.templateItems=original;NSLog(@"close experiment: replacement setter unavailable");return NO;}
        id identifier=CBObjectCall(bar,get);
        id item=CBObjectCall(bar,getItem);
        NSLog(@"close experiment: replacement identifier=%@ item=%@ (request only)",identifier,item?NSStringFromClass([item class]):@"nil");
        if([identifier isEqual:emptyEscapeID]||([item isKindOfClass:NSTouchBarItem.class]&&[[item identifier] isEqual:emptyEscapeID]))return YES;
    } @catch(NSException *e) {NSLog(@"close experiment: replacement rejected %@",e);}
    @try {
        if(!CBVoidCall(bar,set,@[NSNull.null]))CBVoidCall(bar,setItem,@[NSNull.null]);
        bar.templateItems=original;
    } @catch(NSException *e){NSLog(@"close experiment: reset failed %@",e);}
    return NO;
}
// The remote compositor can clip an oversized item without negotiating its
// width. Use the measured safe budget for the compact strip on the tested Mac.
CGFloat preferredPanelWidth(BOOL emptyEscapeConfigured) {
    NSArray *args=NSProcessInfo.processInfo.arguments;
    BOOL tray=[args containsObject:@"--show-tray"]||[args containsObject:@"--keep-tray-link"];
    BOOL legacy=[args containsObject:@"--legacy-modal"]||[args containsObject:@"--legacy-panel-width"];
    double budget=tb_panel_budget(emptyEscapeConfigured,tray,legacy);
    for(NSString *arg in args)if([arg hasPrefix:@"--panel-width="]){
        double width=[[arg substringFromIndex:14] doubleValue];
        if(isfinite(width)&&width>=300)return fmin(width,budget);
    }
    return budget;
}
// Match only the measured, local zero-width Escape wrapper. Do not alter the
// Control Strip or an unknown host. Return success only when the panel is flush.
static BOOL compactEscapeInsets(NSView *panel){
    @try {
        NSView *bar=panel;
        while(bar&&![NSStringFromClass(bar.class) isEqualToString:@"NSTouchBarView"])bar=bar.superview;
        NSView *host=bar.superview;
        if(!host||![NSStringFromClass(host.class) isEqualToString:@"NSFunctionRowBackgroundColorView"])return NO;
        if(fabs(NSWidth(host.bounds)-685)>0.5)return NO;
        for(NSView *v in host.subviews){
            if(![v isKindOfClass:NSStackView.class])continue;
            NSStackView *stack=(NSStackView *)v;
            NSArray<NSView *> *items=stack.arrangedSubviews;
            if(stack.orientation!=NSUserInterfaceLayoutOrientationHorizontal||items.count!=1)continue;
            NSView *empty=items.firstObject;
            if(![empty isKindOfClass:EmptyEscapeView.class]||fabs(NSWidth(empty.bounds))>0.5)continue;
            NSEdgeInsets e=stack.edgeInsets;
            if(fabs(e.left)>0.1||fabs(e.top)>0.1||fabs(e.bottom)>0.1)continue;
            BOOL alreadyZero=fabs(e.right)<0.01&&fabs(NSWidth(stack.frame))<0.5;
            if(!alreadyZero){
                if(fabs(e.right-8)>0.1||fabs(NSWidth(stack.frame)-8)>0.5)continue;
                e.right=0;stack.edgeInsets=e;
                [stack setNeedsUpdateConstraints:YES];[host setNeedsLayout:YES];[host layoutSubtreeIfNeeded];
            }
            NSRect r=[panel convertRect:panel.bounds toView:host];
            BOOL flush=fabs(stack.edgeInsets.right)<0.01&&fabs(NSWidth(stack.frame))<0.5&&fabs(NSMinX(r)-NSMinX(host.bounds))<0.5&&NSWidth(bar.frame)>=684;
            if(!flush&&!alreadyZero){
                e.right=8;stack.edgeInsets=e;
                [stack setNeedsUpdateConstraints:YES];[host setNeedsLayout:YES];[host layoutSubtreeIfNeeded];
            }
            return flush;
        }
    } @catch(NSException *e){NSLog(@"outer margins: %@",e);}
    return NO;
}
// A single item prevents the system from dropping the rightmost timeline independently.
@implementation PlaybackPanel
- (NSView *)hitTest:(NSPoint)point {
    // A departing panel remains attached briefly after its target is retired.
    if(self.layer&&self.layer.opacity==0)return nil;
    return [super hitTest:point];
}
- (NSSize)intrinsicContentSize { return NSMakeSize(self.widthBudget,30); }
- (void)layout {
    [super layout];
    CGFloat w=fmin(NSWidth(self.bounds),self.widthBudget), h=NSHeight(self.bounds);
    TBPanelLayout layout=tb_panel_layout(w);
    CGFloat buttonWidth=layout.buttonWidth,left=layout.timelineX;
    self.button.frame=NSMakeRect(0,0,buttonWidth,h);
    self.timeline.frame=NSMakeRect(left,0,layout.timelineWidth,h);
    if(!NSEqualSizes(self.lastLoggedSize,self.bounds.size)){
        self.lastLoggedSize=self.bounds.size;
        NSLog(@"panel layout: bounds=%.1fx%.1f budget=%.1f effective=%.1f button=%.1f timeline=%.1f",NSWidth(self.bounds),h,self.widthBudget,w,buttonWidth,NSWidth(self.timeline.frame));
    }
}
- (void)setFrameSize:(NSSize)size { [super setFrameSize:size]; self.needsLayout=YES; }
- (void)applyWidthBudget:(CGFloat)budget {
    if(self.widthBudget==budget)return;
    self.widthBudget=budget;
    [self invalidateIntrinsicContentSize];
    [self setFrameSize:NSMakeSize(budget,30)];
    [self layoutSubtreeIfNeeded];
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow]; self.needsLayout=YES;
    NSUInteger generation=++self.attachmentGeneration;
    NSLog(@"panel window: %@",self.window?@"attached":@"detached");
    if(self.attachmentChanged)self.attachmentChanged(self.window!=nil);
    // Each presentation can get a fresh host. Start from the safe width and
    // reclaim 8pt only after verifying that this host actually removed its inset.
    if(self.baseWidthBudget>0)[self applyWidthBudget:self.baseWidthBudget];
    if(self.window&&self.compactInsetsEnabled){
        __weak PlaybackPanel *weakSelf=self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.2*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            PlaybackPanel *panel=weakSelf;
            if(!panel.window||panel.attachmentGeneration!=generation)return;
            BOOL compact=compactEscapeInsets(panel);
            [panel applyWidthBudget:tb_panel_expanded_budget(panel.baseWidthBudget,compact)];
            NSLog(@"outer margins: %@; panel budget=%.1f",compact?@"compact":@"safe fallback",panel.widthBudget);
        });
    }

}
@end

