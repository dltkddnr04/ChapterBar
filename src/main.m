#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <AVKit/AVKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <math.h>

static NSString *const playID=@"local.touchbarchapters.play";
static NSString *const itemID=@"local.touchbarchapters.timeline";
static NSString *const trayID=@"local.touchbarchapters.tray";
static NSString *quote(NSString *s) { return [NSString stringWithFormat:@"\"%@\"",[[s stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"] stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""]]; }
static NSString *evalJS(NSString *js) {
    NSString *script=[NSString stringWithFormat:@"tell application \"Safari\"\nif (count of windows) is 0 then return \"\"\nreturn do JavaScript %@ in current tab of front window\nend tell",quote(js)];
    NSDictionary *err=nil; NSAppleEventDescriptor *d=[[[NSAppleScript alloc] initWithSource:script] executeAndReturnError:&err];
    if(err) NSLog(@"Safari bridge: %@",err); return d.stringValue;
}
static NSString *fmt(double t) { NSInteger n=(NSInteger)MAX(0,floor(t)); return [NSString stringWithFormat:@"%ld:%02ld",(long)n/60,(long)n%60]; }
@interface Timeline : NSView
@property(strong) NSDictionary *state;
@property(copy) void (^command)(NSString *,double);
@property double received;
@property BOOL dragging;
@property double dragTime;
@property(strong) id touchIdentity;
@property(copy) NSString *dragVideoID;
@end
@implementation Timeline
- (NSSize)intrinsicContentSize { return NSMakeSize(555,30); }
- (BOOL)acceptsFirstResponder {return YES;}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {return YES;}
- (void)drawRect:(NSRect)dirty {
    double w=self.bounds.size.width,d=[self.state[@"duration"] doubleValue];
    [[NSColor blackColor] setFill]; NSRectFill(self.bounds);
    NSDictionary *white=@{NSFontAttributeName:[NSFont systemFontOfSize:9 weight:NSFontWeightMedium],NSForegroundColorAttributeName:NSColor.whiteColor};
    NSDictionary *dim=@{NSFontAttributeName:[NSFont systemFontOfSize:8],NSForegroundColorAttributeName:[NSColor colorWithWhite:.72 alpha:1]};
    if(d<=0){[@"YouTube · waiting" drawAtPoint:NSMakePoint(8,9) withAttributes:white];return;}
    BOOL paused=[self.state[@"paused"] boolValue]; double time=self.dragging?self.dragTime:[self.state[@"time"] doubleValue]+(paused?0:MIN(1.5,CACurrentMediaTime()-self.received)*[self.state[@"rate"] doubleValue]);time=MAX(0,MIN(d,time));
    CGFloat x=3,span=MAX(1,w-69), y=12;
    NSArray *heat=self.state[@"heatmap"];
    if(heat.count>=2){
        NSBezierPath *graph=[NSBezierPath bezierPath];
        [graph moveToPoint:NSMakePoint(x,18)];
        for(NSDictionary *point in heat){CGFloat px=MAX(0,MIN(1,[point[@"x"] doubleValue])),py=MAX(0,MIN(1,[point[@"y"] doubleValue]));[graph lineToPoint:NSMakePoint(x+span*px,18+11*py)];}
        [graph lineToPoint:NSMakePoint(x+span,18)];[graph closePath];
        [[NSColor colorWithWhite:.52 alpha:.85] setFill];[graph fill];
    }
    NSArray *cs=self.state[@"chapters"];if(!cs.count)cs=@[@{@"start":@0,@"title":@""}];
    for(NSUInteger i=0;i<cs.count;i++){
        NSDictionary *c=cs[i];double a=[c[@"start"] doubleValue],b=i+1<cs.count?[cs[i+1][@"start"] doubleValue]:d;
        CGFloat left=x+span*a/d, width=MAX(0,span*(b-a)/d-(i+1<cs.count?2:0));if(width<=0)continue;
        [[NSColor colorWithWhite:.28 alpha:1] setFill];[[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(left,y,width,5) xRadius:2 yRadius:2] fill];
        double filled=MIN(width,MAX(0,span*(time-a)/d)); if(filled>0){[[NSColor colorWithWhite:.88 alpha:1] setFill];[[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(left,y,filled,5) xRadius:2 yRadius:2] fill];}
        if(width>8){NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];style.lineBreakMode=NSLineBreakByTruncatingTail;style.alignment=NSTextAlignmentCenter;NSMutableDictionary *attr=[(time>=a&&time<b?white:dim) mutableCopy];attr[NSParagraphStyleAttributeName]=style;attr[NSFontAttributeName]=[NSFont systemFontOfSize:8 weight:(time>=a&&time<b?NSFontWeightMedium:NSFontWeightRegular)];NSString *title=c[@"title"];[title drawInRect:NSMakeRect(left,0,width,11) withAttributes:attr];}
    }
    [NSColor.whiteColor setFill];[[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x+span*time/d-3,y-1,7,7)] fill];
    [[NSString stringWithFormat:@"%@ / %@",fmt(time),fmt(d)] drawInRect:NSMakeRect(w-64,8,64,15) withAttributes:dim];
}
- (void)updateDragX:(CGFloat)x {double d=[self.state[@"duration"] doubleValue];self.dragTime=MAX(0,MIN(1,(x-3)/MAX(1,self.bounds.size.width-69)))*d;self.needsDisplay=YES;}
- (void)beginX:(CGFloat)x {
    NSLog(@"input began x=%.1f width=%.1f",x,self.bounds.size.width);
    if([self.state[@"duration"] doubleValue]<=0)return;
    if(x>self.bounds.size.width-66)return;
    self.dragVideoID=self.state[@"id"];self.dragging=YES;[self updateDragX:x];
}
- (void)endX:(CGFloat)x {
    if(!self.dragging)return;
    [self updateDragX:x];self.dragging=NO;
    if([self.dragVideoID isEqualToString:self.state[@"id"]]&&self.command){NSLog(@"input seek %.3f",self.dragTime);self.command(@"seek",self.dragTime);}
    self.dragVideoID=nil;self.needsDisplay=YES;
}
- (void)cancelInput {self.dragging=NO;self.touchIdentity=nil;self.dragVideoID=nil;self.needsDisplay=YES;}
- (void)touchesBeganWithEvent:(NSEvent *)event {
    if(self.touchIdentity)return;
    for(NSTouch *t in [event touchesMatchingPhase:NSTouchPhaseBegan inView:self]){
        if(t.type!=NSTouchTypeDirect)continue;
        self.touchIdentity=t.identity;[self beginX:[t locationInView:self].x];break;
    }
}
- (void)touchesMovedWithEvent:(NSEvent *)event {
    for(NSTouch *t in [event touchesMatchingPhase:NSTouchPhaseMoved inView:self])if([t.identity isEqual:self.touchIdentity]&&self.dragging)[self updateDragX:[t locationInView:self].x];
}
- (void)touchesEndedWithEvent:(NSEvent *)event {
    for(NSTouch *t in [event touchesMatchingPhase:NSTouchPhaseEnded inView:self])if([t.identity isEqual:self.touchIdentity]){[self endX:[t locationInView:self].x];self.touchIdentity=nil;break;}
}
- (void)touchesCancelledWithEvent:(NSEvent *)event {[self cancelInput];}
- (void)mouseDown:(NSEvent *)e {if(!self.touchIdentity)[self beginX:[self convertPoint:e.locationInWindow fromView:nil].x];}
- (void)mouseDragged:(NSEvent *)e {if(!self.touchIdentity&&self.dragging)[self updateDragX:[self convertPoint:e.locationInWindow fromView:nil].x];}
- (void)mouseUp:(NSEvent *)e {if(!self.touchIdentity)[self endX:[self convertPoint:e.locationInWindow fromView:nil].x];}

@end

// Diagnostic only: do not attach undocumented controllers to a live Safari process.
static void nativeProbe(void){
    dlopen("/System/Library/Frameworks/AVKit.framework/AVKit",RTLD_LAZY|RTLD_LOCAL);
    for(NSString *name in @[@"AVTouchBarScrubber",@"AVTouchBarPlaybackControlsProvider",@"AVValueTiming"]){
        Class c=NSClassFromString(name);NSLog(@"%@ %@",name,c?@"FOUND":@"MISSING");
        if(!c)continue;unsigned int count=0;Method *methods=class_copyMethodList(c,&count);
        for(unsigned int i=0;i<count;i++)NSLog(@"  %s %s",sel_getName(method_getName(methods[i])),method_getTypeEncoding(methods[i]));free(methods);
        if([name isEqualToString:@"AVTouchBarScrubber"]){@try{NSView *view=[[c alloc] initWithFrame:NSMakeRect(0,0,590,30)];NSLog(@"initWithFrame: %@, controller setter=%d",view,[view respondsToSelector:NSSelectorFromString(@"setPlaybackControlsController:")]);}@catch(NSException *e){NSLog(@"init failed: %@",e);}}
    }
}
@interface Delegate : NSObject <NSApplicationDelegate>
@property(strong) Timeline *timeline;
@property(strong) NSTouchBar *bar;
@property(strong) NSButton *playButton;
@property(strong) NSCustomTouchBarItem *tray;
@property(strong) NSStatusItem *status;
@property(strong) NSTimer *timer;
@property(strong) NSString *stateJS;
@property BOOL presented, polling, enabled, busy;
@property double reopenNotBefore;
@property(copy) NSString *lastStateKey;
@property(strong) dispatch_queue_t queue;
@end
@implementation Delegate
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    if([NSProcessInfo.processInfo.arguments containsObject:@"--probe-native"]){nativeProbe();[NSApp terminate:nil];return;}
    self.queue=dispatch_queue_create("local.touchbarchapters.safari",DISPATCH_QUEUE_SERIAL);
    self.stateJS=[NSString stringWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"state" withExtension:@"js"] encoding:NSUTF8StringEncoding error:nil];
    self.enabled=YES;self.timeline=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    self.timeline.allowedTouchTypes=NSTouchTypeMaskDirect;
    __weak Delegate *weakSelf=self;self.timeline.command=^(NSString *op,double t){[weakSelf send:op time:t];};
    self.bar=[NSTouchBar new]; NSCustomTouchBarItem *item=[[NSCustomTouchBarItem alloc] initWithIdentifier:itemID];item.view=self.timeline;NSCustomTouchBarItem *playItem=[[NSCustomTouchBarItem alloc] initWithIdentifier:playID];
    self.playButton=[NSButton buttonWithImage:[NSImage imageNamed:NSImageNameTouchBarPlayTemplate] target:self action:@selector(togglePlayback:)];
    self.playButton.bordered=NO;self.playButton.enabled=NO;
    self.playButton.imagePosition=NSImageOnly;self.playButton.accessibilityLabel=@"Play";
    playItem.view=self.playButton;
    self.bar.templateItems=[NSSet setWithObjects:playItem,item,nil];self.bar.defaultItemIdentifiers=@[playID,itemID];
    self.status=[NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];self.status.button.title=@"YT Bar";
    NSMenu *menu=[NSMenu new]; for(NSArray *row in @[@[@"자동 표시 전환",@"toggle:"],@[@"Touch Bar 다시 열기",@"manual:"],@[@"종료",@"quit:"]]){NSMenuItem *m=[[NSMenuItem alloc] initWithTitle:row[0] action:NSSelectorFromString(row[1]) keyEquivalent:@""];m.target=self;[menu addItem:m];}self.status.menu=menu;
    void *dfr=dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation",RTLD_LAZY|RTLD_LOCAL);
    SEL add=NSSelectorFromString(@"addSystemTrayItem:");void (*presence)(NSString *,BOOL)=dfr?dlsym(dfr,"DFRElementSetControlStripPresenceForIdentifier"):NULL;
    void (*closeBox)(BOOL)=dfr?dlsym(dfr,"DFRSystemModalShowsCloseBoxWhenFrontMost"):NULL;
    if(closeBox)closeBox(YES);
    if(presence&&[NSTouchBarItem respondsToSelector:add]){self.tray=[[NSCustomTouchBarItem alloc] initWithIdentifier:trayID];self.tray.view=[NSButton buttonWithTitle:@"YT" target:self action:@selector(manual:)];((void(*)(id,SEL,id))objc_msgSend)(NSTouchBarItem.class,add,self.tray);presence(trayID,YES);}
    self.timer=[NSTimer scheduledTimerWithTimeInterval:.20 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
}
- (BOOL)safariFront {return [NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier isEqualToString:@"com.apple.Safari"];}
- (void)restoreTray {
    if(!self.tray)return;
    void *h=dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation",RTLD_LAZY|RTLD_LOCAL);
    void (*p)(NSString *,BOOL)=h?dlsym(h,"DFRElementSetControlStripPresenceForIdentifier"):NULL;
    if(p)p(trayID,YES);
    if(h)dlclose(h);
}
- (void)show {
    if(self.presented||CACurrentMediaTime()<self.reopenNotBefore)return;
    for(NSString *name in @[@"presentSystemModalTouchBar:systemTrayItemIdentifier:",@"presentSystemModalFunctionBar:systemTrayItemIdentifier:"]){SEL s=NSSelectorFromString(name);if([NSTouchBar respondsToSelector:s]){((void(*)(id,SEL,id,id))objc_msgSend)(NSTouchBar.class,s,self.bar,self.tray?trayID:nil);self.presented=YES;NSLog(@"modal present requested: %@",name);return;}}
    NSLog(@"System modal API unavailable");self.enabled=NO;self.status.button.title=@"YT Off";
}
- (void)hide {
    if(!self.presented)return;[self dismissModal];
}
- (void)dismissModal {
    [self.timeline cancelInput];for(NSString *name in @[@"dismissSystemModalTouchBar:",@"dismissSystemModalFunctionBar:"]){SEL s=NSSelectorFromString(name);if([NSTouchBar respondsToSelector:s]){((void(*)(id,SEL,id))objc_msgSend)(NSTouchBar.class,s,self.bar);break;}}self.presented=NO;[self restoreTray];
}
- (void)tick:(id)sender {
    self.timeline.needsDisplay=YES;[self updatePlaybackButton];
    if(!self.enabled||![self safariFront]){[self hide];return;}
    if(self.polling||self.busy||!self.stateJS||CACurrentMediaTime()<self.reopenNotBefore)return;
    self.polling=YES;NSString *js=self.stateJS;
    dispatch_async(self.queue,^{@autoreleasepool{NSString *result=evalJS(js);NSData *data=[result dataUsingEncoding:NSUTF8StringEncoding];id obj=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
        dispatch_async(dispatch_get_main_queue(),^{self.polling=NO; if(self.busy)return; if(!self.enabled||![self safariFront]||![obj isKindOfClass:NSDictionary.class]||![obj[@"active"] boolValue]){self.timeline.state=nil;[self hide];return;} NSString *key=[NSString stringWithFormat:@"%@|%@|%lu|%@|names=%@|heat=%@",obj[@"id"],obj[@"source"],(unsigned long)[obj[@"chapters"] count],obj[@"diagnostics"][@"activeIndex"],obj[@"diagnostics"][@"namedCount"],obj[@"heatSource"]];if(![key isEqualToString:self.lastStateKey]){NSLog(@"state %@ diagnostics=%@",key,obj[@"diagnostics"]);self.lastStateKey=key;} if(self.timeline.dragging&&![self.timeline.dragVideoID isEqualToString:obj[@"id"]])[self.timeline cancelInput];self.timeline.state=obj;self.timeline.received=CACurrentMediaTime();[self updatePlaybackButton];[self show];});}});
}
- (void)togglePlayback:(id)sender {[self send:@"toggle" time:0];}
- (void)updatePlaybackButton {
    BOOL active=[self.timeline.state[@"active"] boolValue], paused=[self.timeline.state[@"paused"] boolValue];
    self.playButton.enabled=active&&!self.busy;
    NSImage *image=[NSImage imageNamed:paused?NSImageNameTouchBarPlayTemplate:NSImageNameTouchBarPauseTemplate];
    if(image&&self.playButton.image!=image)self.playButton.image=image;
    self.playButton.accessibilityLabel=paused?@"Play":@"Pause";
}
- (void)send:(NSString *)op time:(double)t {
    NSString *videoID=self.timeline.state[@"id"];if(!videoID||self.busy)return;
    NSData *data=[NSJSONSerialization dataWithJSONObject:@[videoID] options:0 error:nil];NSString *json=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSString *action=[op isEqualToString:@"toggle"]?@"if(v.paused)v.play().catch(()=>{});else v.pause();":[NSString stringWithFormat:@"v.currentTime=%.6f;",t];
    NSString *js=[NSString stringWithFormat:@"(()=>{if(location.hostname!=='www.youtube.com'||location.pathname!=='/watch'||new URL(location.href).searchParams.get('v')!==%@ [0])return 'stale';const v=document.querySelector('video.html5-main-video');if(!v||document.querySelector('#movie_player.ad-showing'))return 'missing';%@return 'ok';})()",json,action];
    self.busy=YES;dispatch_async(self.queue,^{@autoreleasepool{NSString *result=evalJS(js);NSLog(@"command %@ %.3f -> %@",op,t,result);dispatch_async(dispatch_get_main_queue(),^{self.busy=NO;});}});
}
- (void)toggle:(id)sender {self.enabled=!self.enabled;if(!self.enabled)[self hide];self.status.button.title=self.enabled?@"YT Bar":@"YT Off";}
- (void)manual:(id)sender {
    // The system close button can dismiss the modal without informing us.
    // Never trust our cached presented flag on an explicit reopen request.
    self.enabled=YES;self.status.button.title=@"YT Bar";
    self.reopenNotBefore=CACurrentMediaTime()+.35;
    NSLog(@"manual reopen: cached presented=%d",self.presented);
    [self dismissModal];
    // The menu item can also be invoked while another app is foreground.
    // Explicitly restore Safari; polling will validate the active video before showing.
    if(![self safariFront]){
        NSRunningApplication *safari=[NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.Safari"].firstObject;
        if(safari)[safari activateWithOptions:NSApplicationActivateIgnoringOtherApps];
        else NSLog(@"manual reopen: Safari is not running");
    }
    // The existing timer retries after the modal dismissal delay; no cached state is presented.
}
- (void)quit:(id)sender {[NSApp terminate:nil];}
- (void)applicationWillTerminate:(NSNotification *)n {
    [self.timer invalidate];[self hide];if(self.tray){SEL rm=NSSelectorFromString(@"removeSystemTrayItem:");if([NSTouchBarItem respondsToSelector:rm])((void(*)(id,SEL,id))objc_msgSend)(NSTouchBarItem.class,rm,self.tray);void *h=dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation",RTLD_LAZY|RTLD_LOCAL);void (*p)(NSString *,BOOL)=h?dlsym(h,"DFRElementSetControlStripPresenceForIdentifier"):NULL;if(p)p(trayID,NO);}
}
@end
int main(int argc,const char *argv[]){@autoreleasepool{NSApplication *app=NSApplication.sharedApplication;[app setActivationPolicy:NSApplicationActivationPolicyAccessory];__attribute__((objc_precise_lifetime)) Delegate *delegate=[Delegate new];app.delegate=delegate;[app run];}return 0;}
