#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <AVKit/AVKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>
#import "interaction.h"
#import "adaptive_touch.h"
#import "state_validation.h"
#import "setup_wizard.h"
#import "raw_apple_events.h"

static NSString *const itemID=@"local.touchbarchapters.timeline";
static NSString *const emptyEscapeID=@"local.touchbarchapters.experimental.empty-escape";
static NSString *const trayID=@"local.touchbarchapters.tray";
static NSString *quote(NSString *s) { return [NSString stringWithFormat:@"\"%@\"",[[s stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"] stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""]]; }
// Safari's selected tab can differ from the video shown in a fullscreen Space.
// Only an actually focused, visible fullscreen watch document overrides it.
static NSString *const fullscreenPredicate=@"!!(document.fullscreenElement||document.webkitFullscreenElement||document.webkitIsFullScreen||document.querySelector('video.html5-main-video')?.webkitDisplayingFullscreen)";
static NSString *guardedJS(NSString *js,BOOL requireFullscreen,NSString *expectedDocument){
    NSString *prefix=[NSString stringWithFormat:@"(()=>{const fs=%@;const focused=document.hasFocus()&&document.visibilityState==='visible';if(document.visibilityState!=='visible'||(fs&&!focused)||(%@&&!fs))return '';",fullscreenPredicate,requireFullscreen?@"true":@"false"];
    if(expectedDocument){
        NSData *data=[NSJSONSerialization dataWithJSONObject:@[expectedDocument] options:0 error:nil];
        NSString *json=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if(!json)return @"'stale'";
        return [NSString stringWithFormat:@"%@if(!focused||window.__chapterBarDocumentToken!==%@ [0])return 'stale';return (%@);})()",prefix,json,js];
    }
    return [NSString stringWithFormat:@"%@const raw=(%@);const state=JSON.parse(raw);if(state.active){if(!window.__chapterBarDocumentToken)window.__chapterBarDocumentToken=window.crypto?.randomUUID?.()||Date.now().toString(36)+'-'+Math.random().toString(36).slice(2)+'-'+Math.random().toString(36).slice(2);state.documentToken=window.__chapterBarDocumentToken;state.fullscreenTarget=fs;}return JSON.stringify(state);})()",prefix,js];
}
// All bridge calls execute on the same serial queue. Cache only the route;
// every direct request still checks the document token and current focus.
static NSInteger cbFullscreenWindow=0,cbFullscreenTab=0;
static NSString *const cbRouteMiss=@"__chapterbar_route_miss__";
static NSString *evalDirectJS(NSString *js,BOOL *failed,NSString *expectedDocument,NSString *routeDocument,BOOL fullscreen,BOOL residentReader){
    if(!routeDocument.length||(fullscreen&&(cbFullscreenWindow<=0||cbFullscreenTab<=0)))return cbRouteMiss;
    NSData *data=[NSJSONSerialization dataWithJSONObject:@[routeDocument] options:0 error:nil];
    NSString *json=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];if(!json)return cbRouteMiss;
    // The miss sentinel is emitted before the command executes. Never retry
    // an ambiguous Apple Event failure that may have performed a side effect.
    NSString *guard=[NSString stringWithFormat:@"(()=>{const fs=%@;if(fs!==%@||document.visibilityState!=='visible'||!document.hasFocus()||window.__chapterBarDocumentToken!==%@ [0]||%@)return '%@';return (%@);})()",fullscreenPredicate,fullscreen?@"true":@"false",json,residentReader?@"typeof window.__chapterBarStateReaderV3!=='function'":@"false",cbRouteMiss,guardedJS(js,fullscreen,expectedDocument)];
    // The ordinary-window raw route is exactly the F4-tested specifier.
    // Do not replay ambiguous errors; only the explicit pre-execution miss
    // sentinel can trigger the legacy route discovery.
    if(!fullscreen){
        NSString *error=nil,*result=CBRaw(guard,&error);
        if(failed)*failed=error!=nil||result==nil;
        if(error)NSLog(@"Safari raw bridge: %@",error);
        return result;
    }
    NSString *target=fullscreen?[NSString stringWithFormat:@"tab %ld of window id %ld",(long)cbFullscreenTab,(long)cbFullscreenWindow]:@"current tab of front window";
    NSString *script=[NSString stringWithFormat:@"tell application \"Safari\"\nwith timeout of 5 seconds\nif (count of windows) is 0 then return \"%@\"\ntry\nreturn do JavaScript %@ in %@\non error errMsg number errNum\nif errNum is -1728 or errNum is -1719 then return \"%@\"\nerror errMsg number errNum\nend try\nend timeout\nend tell",cbRouteMiss,quote(guard),target,cbRouteMiss];
    NSDictionary *err=nil;NSAppleEventDescriptor *d=[[[NSAppleScript alloc] initWithSource:script] executeAndReturnError:&err];
    if(failed)*failed=err!=nil;
    if(err)NSLog(@"Safari direct bridge: %@",err);
    return d.stringValue;
}
static NSString *evalJS(NSString *js,BOOL *failed,NSString *expectedDocument,NSString *routeDocument,BOOL fullscreen,NSString *fastJS) {
    if(routeDocument.length){
        BOOL directFailed=NO;
        NSString *result=evalDirectJS(fastJS?:js,&directFailed,expectedDocument,routeDocument,fullscreen,fastJS!=nil);
        // Read-only recovery may rediscover after any transport failure.
        // Commands still never replay after an ambiguous failure.
        if(!tb_rediscover_route(expectedDocument!=nil,[result isEqualToString:cbRouteMiss],directFailed)){
            if(failed)*failed=directFailed;return result;
        }
        cbFullscreenWindow=0;cbFullscreenTab=0;
    }
    NSString *probe=[NSString stringWithFormat:@"(()=>location.hostname==='www.youtube.com'&&location.pathname==='/watch'&&%@&&document.hasFocus()&&document.visibilityState==='visible'?'focused':'other')()",fullscreenPredicate];
    NSString *script=[NSString stringWithFormat:
        @"tell application \"Safari\"\n"
         "with timeout of 5 seconds\n"
         "if (count of windows) is 0 then return \"\"\n"
         "set chosenWindow to 0\n"
         "set chosenIndex to 0\n"
         "set winIDs to id of every window\n"
         "repeat with widRef in winIDs\n"
         "set wid to contents of widRef\n"
         "try\n"
         "set tabURLs to URL of every tab of window id wid\n"
         "repeat with ti from 1 to count of tabURLs\n"
         "set u to item ti of tabURLs\n"
         "if u is not missing value then\n"
         "if u starts with \"https://www.youtube.com/watch\" then\n"
         "try\n"
         "set q to do JavaScript %@ in tab ti of window id wid\n"
         "if q is \"focused\" then\n"
         "if chosenIndex is not 0 then return \"\"\n"
         "set chosenWindow to wid\n"
         "set chosenIndex to ti as integer\n"
         "end if\n"
         "on error errMsg number errNum\n"
         "if errNum is not -1728 and errNum is not -1719 then error errMsg number errNum\n"
         "end try\n"
         "end if\n"
         "end if\n"
         "end repeat\n"
         "on error errMsg number errNum\n"
         "if errNum is not -1728 and errNum is not -1719 then error errMsg number errNum\n"
         "end try\n"
         "end repeat\n"
         "if chosenIndex is not 0 then\n"
         "set responseText to do JavaScript %@ in tab chosenIndex of window id chosenWindow\n"
         "return {chosenWindow, chosenIndex, responseText}\n"
         "end if\n"
         "set responseText to do JavaScript %@ in current tab of front window\n"
         "return {0, 0, responseText}\n"
         "end timeout\n"
         "end tell",quote(probe),quote(guardedJS(js,YES,expectedDocument)),quote(guardedJS(js,NO,expectedDocument))];
    NSDictionary *err=nil; NSAppleEventDescriptor *d=[[[NSAppleScript alloc] initWithSource:script] executeAndReturnError:&err];
    if(failed)*failed=err!=nil;
    if(err) NSLog(@"Safari bridge: %@",err);
    if(d.numberOfItems==3){
        cbFullscreenWindow=[d descriptorAtIndex:1].int32Value;cbFullscreenTab=[d descriptorAtIndex:2].int32Value;
        return [d descriptorAtIndex:3].stringValue;
    }
    cbFullscreenWindow=0;cbFullscreenTab=0;return d.stringValue;
}
static NSString *fmt(double t) { NSInteger n=(NSInteger)MAX(0,floor(t)); return [NSString stringWithFormat:@"%ld:%02ld",(long)n/60,(long)n%60]; }
// Shared upper-row text treatment. Fade the text and its shadow together.
static void drawUpperLabel(NSString *label,NSRect rect,NSDictionary *attributes,CGFloat alpha){
    if(alpha<=0||NSWidth(rect)<=0)return;
    [NSGraphicsContext saveGraphicsState];
    CGContextRef context=NSGraphicsContext.currentContext.CGContext;
    NSShadow *shadow=[NSShadow new];
    shadow.shadowOffset=NSZeroSize;
    shadow.shadowBlurRadius=4.0;
    shadow.shadowColor=[NSColor colorWithWhite:0 alpha:.9];
    [shadow set];
    CGContextSetAlpha(context,alpha);
    CGContextBeginTransparencyLayer(context,NULL);
    [label drawInRect:rect withAttributes:attributes];
    CGContextEndTransparencyLayer(context);
    [NSGraphicsContext restoreGraphicsState];
}
@interface Timeline : NSView
@property(strong) NSDictionary *state;
@property(strong) NSImage *heatImage;
@property(copy) NSString *heatImageKey;
@property(copy) void (^command)(NSString *,double,NSString *);
@property(copy) NSString *scrubGesture;
@property double lastScrubSend;
- (void)sendScrubPreview;
@property double received;
@property BOOL dragging;
@property double dragTime, originX, inputBeganAt;
@property TBTouchModel touchModel;
@property double inputThreshold;
@property BOOL moved, pendingSeek;
@property double pendingTime, pendingSince, pendingDeadline;
@property(copy) NSString *pendingVideoID;
@property(strong) id touchIdentity;
@property(copy) NSString *dragVideoID;
@property TBTimeFade timeFade;
@property TBChapterFade chapterFade;
@property(copy) NSString *shownChapterTitle;
@property(copy) NSString *otherChapterTitle;
@property(strong) NSTimer *timeFadeTimer;
- (void)persistTouchModel;
- (void)resetTouchLearning;
- (void)expireTouchLearning;
- (void)cancelInput;
@end
@implementation Timeline
- (instancetype)initWithFrame:(NSRect)frame {
    if((self=[super initWithFrame:frame])){
        tb_touch_init(&_touchModel);
        NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
        NSDictionary *saved=[defaults dictionaryForKey:@"adaptiveTouchModelV2"];
        NSArray *samples=[saved[@"samples"] isKindOfClass:NSArray.class]?saved[@"samples"]:@[];
        double now=NSDate.date.timeIntervalSince1970;
        NSUInteger start=samples.count>TB_TOUCH_WINDOW?samples.count-TB_TOUCH_WINDOW:0;
        for(NSUInteger i=start;i<samples.count;i++){
            id v=samples[i];if(![v isKindOfClass:NSDictionary.class])continue;
            id duration=v[@"duration"],stamp=v[@"timestamp"];
            if(![duration isKindOfClass:NSNumber.class]||![stamp isKindOfClass:NSNumber.class])continue;
            double age=now-[stamp doubleValue];
            if(age>=0&&age<=TB_TOUCH_MAX_AGE)tb_touch_append(&_touchModel,[duration doubleValue],[stamp doubleValue]);
        }
        double target=0,stored=[saved[@"threshold"] isKindOfClass:NSNumber.class]?[saved[@"threshold"] doubleValue]:0;
        if(tb_touch_estimate(&_touchModel,&target)&&isfinite(stored)&&stored>=TB_TOUCH_MIN_THRESHOLD&&stored<=TB_TOUCH_MAX_THRESHOLD)_touchModel.threshold=stored;
        // V1 has no sample timestamps and cannot safely be migrated.
        [defaults removeObjectForKey:@"adaptiveTouchDurationsV1"];
        [defaults removeObjectForKey:@"adaptiveTouchThresholdV1"];
        [self persistTouchModel];
    }
    return self;
}
- (void)persistTouchModel {
    NSMutableArray *samples=[NSMutableArray arrayWithCapacity:_touchModel.count];
    size_t first=(_touchModel.next+TB_TOUCH_WINDOW-_touchModel.count)%TB_TOUCH_WINDOW;
    for(size_t i=0;i<_touchModel.count;i++){
        size_t j=(first+i)%TB_TOUCH_WINDOW;
        [samples addObject:@{@"duration":@(_touchModel.samples[j]),@"timestamp":@(_touchModel.timestamps[j])}];
    }
    [NSUserDefaults.standardUserDefaults setObject:@{@"samples":samples,@"threshold":@(tb_touch_threshold(&_touchModel))} forKey:@"adaptiveTouchModelV2"];
}
- (void)resetTouchLearning {
    [self cancelInput];tb_touch_init(&_touchModel);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"adaptiveTouchModelV2"];
    NSLog(@"touch learning reset: %.1fms",TB_LONG_PRESS_SECONDS*1000);
}
- (void)expireTouchLearning {
    if(tb_touch_prune(&_touchModel,NSDate.date.timeIntervalSince1970))[self persistTouchModel];
}
- (void)observeTouch:(double)held {
    double now=NSDate.date.timeIntervalSince1970;
    BOOL expired=tb_touch_prune(&_touchModel,now);
    BOOL observed=tb_touch_observe(&_touchModel,self.moved,held,now);
    if(expired||observed)[self persistTouchModel];
}
- (void)resetChapterFade {tb_chapter_reset(&_chapterFade);self.shownChapterTitle=nil;self.otherChapterTitle=nil;}
- (void)stopTimeFadeTimer { [self.timeFadeTimer invalidate];self.timeFadeTimer=nil; }
- (void)updateTimeFadeTimer:(BOOL)needed {
    if(!needed||!self.window){[self stopTimeFadeTimer];return;}
    if(self.timeFadeTimer)return;
    __weak Timeline *weakSelf=self;
    self.timeFadeTimer=[NSTimer timerWithTimeInterval:1.0/60.0 repeats:YES block:^(NSTimer *timer){
        Timeline *view=weakSelf;if(!view||!view.window){[timer invalidate];if(view.timeFadeTimer==timer)view.timeFadeTimer=nil;return;}view.needsDisplay=YES;
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.timeFadeTimer forMode:NSRunLoopCommonModes];
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];[self stopTimeFadeTimer];tb_time_fade_reset(&_timeFade);[self resetChapterFade];self.needsDisplay=YES;
}
- (void)clearPending {self.pendingSeek=NO;self.pendingVideoID=nil;}
- (void)clearState {
    [self cancelInput];[self clearPending];[self stopTimeFadeTimer];
    tb_time_fade_reset(&_timeFade);[self resetChapterFade];
    self.state=nil;self.heatImage=nil;self.heatImageKey=nil;self.received=0;self.needsDisplay=YES;
}
- (void)acceptState:(NSDictionary *)obj {
    double now=CACurrentMediaTime();
    if(![self.state[@"id"] isEqualToString:obj[@"id"]]||![self.state[@"documentToken"] isEqualToString:obj[@"documentToken"]]){[self clearState];}
    else if([self.state[@"chapters"] count]!=[obj[@"chapters"] count]){[self cancelInput];[self resetChapterFade];}
    if([obj[@"scrubbing"] boolValue]||[obj[@"scrubSettling"] boolValue]){[self cancelInput];[self clearPending];}
    if(self.pendingSeek){
        if(![self.pendingVideoID isEqualToString:obj[@"id"]]||now>self.pendingDeadline){NSLog(@"seek hold ended: expired or video changed");[self clearPending];}
        else if(![obj[@"seeking"] boolValue]&&tb_seek_confirmed([obj[@"time"] doubleValue],self.pendingTime,0,0,YES)){NSLog(@"seek confirmed %.3f",[obj[@"time"] doubleValue]);[self clearPending];}
    }
    NSString *token=[obj[@"heatToken"] isKindOfClass:NSString.class]?obj[@"heatToken"]:@"";
    NSString *encoded=[obj[@"heatImage"] isKindOfClass:NSString.class]?obj[@"heatImage"]:nil;
    // An omitted image is valid only for the exact raster already decoded here.
    if(!token.length||![token isEqualToString:self.heatImageKey]||!self.heatImage){
        NSData *data=encoded.length?[[NSData alloc] initWithBase64EncodedString:encoded options:0]:nil;
        self.heatImage=data?[[NSImage alloc] initWithData:data]:nil;
        self.heatImageKey=self.heatImage&&token.length?token:nil;
    }
    NSString *oldSource=self.state[@"scrubSource"],*newSource=obj[@"scrubSource"];
    if(([obj[@"scrubbing"] boolValue]||[obj[@"scrubSettling"] boolValue])&&![oldSource isEqual:newSource])NSLog(@"scrub source=%@ preview=%@ actual=%@",newSource,obj[@"scrubTime"],obj[@"time"]);
    self.state=obj;self.received=now;self.needsDisplay=YES;
}
- (NSSize)intrinsicContentSize { return NSMakeSize(555,30); }
- (BOOL)acceptsFirstResponder {return YES;}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {return YES;}
- (void)drawRect:(NSRect)dirty {
    double w=self.bounds.size.width,d=[self.state[@"duration"] doubleValue];
    [[NSColor blackColor] setFill]; NSRectFill(self.bounds);
    NSDictionary *white=@{NSFontAttributeName:[NSFont systemFontOfSize:9 weight:NSFontWeightMedium],NSForegroundColorAttributeName:NSColor.whiteColor};
    NSDictionary *dim=@{NSFontAttributeName:[NSFont systemFontOfSize:8],NSForegroundColorAttributeName:[NSColor colorWithWhite:.72 alpha:1]};
    if(w<8){[self stopTimeFadeTimer];return;}
    if(d<=0){[self stopTimeFadeTimer];tb_time_fade_reset(&_timeFade);[self resetChapterFade];[@"YouTube · waiting" drawAtPoint:NSMakePoint(8,9) withAttributes:white];return;}
    BOOL externalScrub=[self.state[@"scrubbing"] boolValue]||[self.state[@"scrubSettling"] boolValue];
    BOOL paused=[self.state[@"paused"] boolValue], seeking=[self.state[@"seeking"] boolValue]||externalScrub||(self.state[@"advancing"]&&![self.state[@"advancing"] boolValue]);
    double elapsed=CACurrentMediaTime()-self.received;
    // A delayed or missing live update must not extrapolate far ahead of the media clock.
    if(self.state[@"advancing"])elapsed=fmin(elapsed,.25);
    double time=externalScrub?[self.state[@"scrubTime"] doubleValue]:self.dragging?self.dragTime:self.pendingSeek?self.pendingTime:tb_display_time([self.state[@"time"] doubleValue],d,[self.state[@"rate"] doubleValue],elapsed,paused,seeking);time=tb_clamp(time,0,d);
    CGFloat x=tb_axis_left(),span=tb_axis_span(w), y=11;
    // The time label shares the upper overlay row, not timeline width.
    NSString *timeLabel=[NSString stringWithFormat:@"%@ / %@",fmt(time),fmt(d)];
    // Reserve a stable width across digit changes (e.g. 9:59 -> 10:00).
    NSDictionary *clock=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:9 weight:NSFontWeightRegular],NSForegroundColorAttributeName:[NSColor colorWithWhite:.72 alpha:1]};
    NSString *maxTimeLabel=[NSString stringWithFormat:@"%@ / %@",fmt(d),fmt(d)];
    CGFloat timeWidth=ceil([maxTimeLabel sizeWithAttributes:clock].width)+2;
    double frameNow=CACurrentMediaTime();
    NSArray *cs=self.state[@"chapters"];if(!cs.count)cs=@[@{@"start":@0,@"title":@""}];
    if(self.heatImage){
        // Keep the calibrated full-video raster on its original time axis.
        // Clip its visible area to exactly the same segments as the progress bar.
        NSBezierPath *mask=[NSBezierPath bezierPath];
        for(NSUInteger i=0;i<cs.count;i++){
            double a=[cs[i][@"start"] doubleValue],b=i+1<cs.count?[cs[i+1][@"start"] doubleValue]:d;
            double prev=i>0?[cs[i-1][@"start"] doubleValue]:a,next=i+2<cs.count?[cs[i+2][@"start"] doubleValue]:d;
            TBSegment seg=tb_segment(x,span,d,a,b,prev,next);
            if(seg.width>0)[mask appendBezierPathWithRect:NSMakeRect(seg.left,y+7,seg.width,11)];
        }
        [NSGraphicsContext saveGraphicsState];
        [mask addClip];
        [self.heatImage drawInRect:NSMakeRect(x,y+7,span,11) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        [NSGraphicsContext restoreGraphicsState];
    }
    NSString *activeChapter=@""; CGFloat activeCenter=x+span*time/d; NSUInteger currentChapter=NSNotFound;
    id activeIndex=self.state[@"diagnostics"][@"activeIndex"];
    BOOL hasChapterIndex=[activeIndex isKindOfClass:NSNumber.class] && [self.state[@"chapters"] count]>0;
    for(NSUInteger i=0;i<cs.count;i++){
        NSDictionary *c=cs[i];double a=[c[@"start"] doubleValue],b=i+1<cs.count?[cs[i+1][@"start"] doubleValue]:d;
        double prev=i>0?[cs[i-1][@"start"] doubleValue]:a,next=i+2<cs.count?[cs[i+2][@"start"] doubleValue]:d;
        TBSegment seg=tb_segment(x,span,d,a,b,prev,next);
        CGFloat left=seg.left,width=seg.width;
        [[NSColor colorWithWhite:.28 alpha:1] setFill];[[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(left,y,width,5) xRadius:2 yRadius:2] fill];
        double filled=tb_segment_fill(seg,activeCenter); if(filled>0){[[NSColor colorWithWhite:.88 alpha:1] setFill];[[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(left,y,filled,5) xRadius:2 yRadius:2] fill];}
        BOOL current=time>=a&&(time<b||(i+1==cs.count&&time<=d));
        if(current){currentChapter=i;activeChapter=[c[@"title"] isKindOfClass:NSString.class]?c[@"title"]:@""; if(!activeChapter.length&&!externalScrub&&!self.dragging&&!self.pendingSeek&&hasChapterIndex&&[activeIndex integerValue]==(NSInteger)i) {id t=self.state[@"diagnostics"][@"activeTitle"];if([t isKindOfClass:NSString.class])activeChapter=t;}}
    }
    // Keep both text snapshots while exchanging the active/inactive roles.
    long activeLabelIndex=([self.state[@"chapters"] count]>0&&currentChapter!=NSNotFound)?(long)currentChapter:-1;
    TBChapterKey requested={activeLabelIndex,activeChapter.hash};
    TBChapterFade before=_chapterFade;
    // For an exceptionally wide incoming title, keep both exchanging titles
    // at zero until the old clock has actually completed its fade-out.
    if(_chapterFade.phase==TB_CHAPTER_IN&&_chapterFade.alpha<=1e-9&&tb_time_should_draw(_timeFade)){
        NSString *incoming=self.shownChapterTitle?:@"";
        double incomingWidth=incoming.length?ceil([incoming sizeWithAttributes:white].width)+2:0;
        if(!tb_title_can_share_clock(span,fmin(span,incomingWidth),timeWidth,6))_chapterFade.last=frameNow;
    }
    BOOL chapterAnimating=tb_chapter_step(&_chapterFade,requested,frameNow);
    if(!before.initialized){self.shownChapterTitle=activeChapter;self.otherChapterTitle=activeChapter;}
    else if(before.phase==TB_CHAPTER_OUT&&_chapterFade.phase==TB_CHAPTER_IN){
        NSString *old=self.shownChapterTitle;self.shownChapterTitle=self.otherChapterTitle;self.otherChapterTitle=old;
    }else if(before.phase!=TB_CHAPTER_OUT&&_chapterFade.phase==TB_CHAPTER_OUT){self.otherChapterTitle=activeChapter;}
    for(NSUInteger i=0;i<cs.count;i++){
        double a=[cs[i][@"start"] doubleValue],b=i+1<cs.count?[cs[i+1][@"start"] doubleValue]:d;
        double prev=i>0?[cs[i-1][@"start"] doubleValue]:a,next=i+2<cs.count?[cs[i+2][@"start"] doubleValue]:d;
        TBSegment seg=tb_segment(x,span,d,a,b,prev,next);
        CGFloat left=seg.left,width=seg.width;
        double alpha=tb_chapter_bottom_alpha(_chapterFade,(long)i);
        if(width<=8||alpha<=0)continue;
        NSString *title=[cs[i][@"title"] isKindOfClass:NSString.class]?cs[i][@"title"]:@"";
        if(_chapterFade.phase!=TB_CHAPTER_STABLE&&(long)i==_chapterFade.other.index)title=self.otherChapterTitle?:@"";
        NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];style.lineBreakMode=NSLineBreakByTruncatingTail;style.alignment=NSTextAlignmentCenter;
        NSMutableDictionary *attr=[dim mutableCopy];attr[NSParagraphStyleAttributeName]=style;attr[NSForegroundColorAttributeName]=[NSColor colorWithWhite:.72 alpha:alpha];
        [title drawInRect:NSMakeRect(left,0,width,10) withAttributes:attr];
    }
    NSString *visibleTitle=self.shownChapterTitle?:@"";
    CGFloat titleWidth=visibleTitle.length?ceil([visibleTitle sizeWithAttributes:white].width)+2:0;
    TBOverlayLayout overlay=tb_overlay_layout(x,span,activeCenter,titleWidth,timeWidth,6);
    [NSColor.whiteColor setFill];[[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(tb_playhead_left(x+span*time/d,w),y-1,7,7)] fill];
    TBTimeSide desired=overlay.side;
    BOOL warmup=NO;
    // Anticipate normal playback crossing into a chapter that needs the other
    // side. Fade out before the boundary so the new chapter never gets covered.
    double rate=[self.state[@"rate"] doubleValue];
    if(!paused&&!seeking&&!self.dragging&&!self.pendingSeek&&rate>0&&currentChapter!=NSNotFound&&currentChapter+1<cs.count){
        NSUInteger next=currentChapter+1;double a=[cs[next][@"start"] doubleValue];
        double until=(a-time)/rate;
        if(until>=0&&until<=TB_TIME_WARMUP){
            NSString *nextTitle=cs[next][@"title"]?:@"";
            double nextWidth=nextTitle.length?ceil([nextTitle sizeWithAttributes:white].width)+2:0;
            TBOverlayLayout nextOverlay=tb_overlay_layout(x,span,x+span*a/d,nextWidth,timeWidth,6);
            if(nextOverlay.side!=overlay.side){warmup=YES;if(until<=TB_TIME_PREFLIGHT)desired=TB_TIME_HIDDEN;}
        }
    }
    // The title follows the playhead; begin the clock fade before its moving bounds collide.
    if(!paused&&!seeking&&!self.dragging&&!self.pendingSeek&&rate>0&&titleWidth>0){
        double ahead=fmin(d,time+rate*TB_TIME_PREFLIGHT);
        TBOverlayLayout predicted=tb_overlay_layout(x,span,x+span*ahead/d,titleWidth,timeWidth,6);
        if(predicted.side!=overlay.side)desired=TB_TIME_HIDDEN;
    }
    // During a chapter exchange, preflight the incoming title even on a paused
    // or manually scrubbed video. The old clock starts fading with the labels.
    if(_chapterFade.phase==TB_CHAPTER_OUT&&tb_time_should_draw(_timeFade)){
        NSString *incoming=self.otherChapterTitle?:@"";
        double incomingWidth=incoming.length?ceil([incoming sizeWithAttributes:white].width)+2:0;
        TBOverlayLayout nextOverlay=tb_overlay_layout(x,span,activeCenter,incomingWidth,timeWidth,6);
        if(!tb_time_side_fits(nextOverlay,_timeFade.side,x,span,timeWidth,6))desired=TB_TIME_HIDDEN;
    }
    BOOL animating=tb_time_fade_step(&_timeFade,desired,frameNow);
    [self updateTimeFadeTimer:animating||warmup||chapterAnimating||(!paused&&!seeking&&rate!=0&&time<d)];
    // Never discard nonzero clock alpha because its previous side collides.
    // Draw that side until the fade state reaches zero, then change sides.
    if(tb_time_should_draw(_timeFade)){
        BOOL right=_timeFade.side==TB_TIME_RIGHT;
        NSMutableParagraphStyle *timeStyle=[NSMutableParagraphStyle new];timeStyle.alignment=right?NSTextAlignmentRight:NSTextAlignmentLeft;timeStyle.lineBreakMode=NSLineBreakByTruncatingTail;
        NSMutableDictionary *timeAttr=[clock mutableCopy];timeAttr[NSParagraphStyleAttributeName]=timeStyle;timeAttr[NSForegroundColorAttributeName]=NSColor.whiteColor;
        drawUpperLabel(timeLabel,NSMakeRect(right?x+span-timeWidth:x,18,timeWidth,12),timeAttr,_timeFade.alpha);
    }
    // Keep title full-width, and temporarily constrain only its position while
    // the clock is still visible. Once alpha is zero, release the constraint.
    overlay=tb_overlay_during_fade(overlay,_timeFade,x,span,timeWidth,6);
    if(visibleTitle.length&&_chapterFade.alpha>0){
        // The active label has priority over the time label.
        NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];style.lineBreakMode=NSLineBreakByTruncatingTail;style.alignment=NSTextAlignmentCenter;
        NSMutableDictionary *attr=[white mutableCopy];attr[NSParagraphStyleAttributeName]=style;
        drawUpperLabel(visibleTitle,NSMakeRect(overlay.titleX,18,overlay.titleWidth,12),attr,_chapterFade.alpha);
    }
}
- (void)updateDragX:(CGFloat)x {if(!isfinite(x))return;double d=[self.state[@"duration"] doubleValue];self.dragTime=tb_time(x,self.bounds.size.width,d);self.moved=tb_dragged(self.originX,x,self.moved);self.needsDisplay=YES;}
- (void)sendScrubPreview {
    if(!self.dragging||!self.moved||!self.command||![self.dragVideoID isEqualToString:self.state[@"id"]]||[self.state[@"scrubbing"] boolValue])return;
    if(!self.scrubGesture)self.scrubGesture=NSUUID.UUID.UUIDString;
    // Throttle only accepted bridge requests, not attempts dropped while busy.
    self.command(@"scrubPreview",self.dragTime,self.scrubGesture);
}
- (void)beginX:(CGFloat)x {
    NSLog(@"input began x=%.1f width=%.1f",x,self.bounds.size.width);
    if([self.state[@"duration"] doubleValue]<=0||self.bounds.size.width<8||!isfinite(x)||[self.state[@"scrubbing"] boolValue])return;
    self.scrubGesture=nil;self.lastScrubSend=0;
    [self expireTouchLearning];
    self.dragVideoID=self.state[@"id"];self.dragging=YES;self.originX=x;self.inputBeganAt=CACurrentMediaTime();self.inputThreshold=self.touchIdentity?tb_touch_threshold(&_touchModel):TB_LONG_PRESS_SECONDS;self.moved=NO;[self updateDragX:x];
}
- (void)endX:(CGFloat)x at:(double)timestamp {
    if(!self.dragging)return;
    if(!isfinite(x)||self.bounds.size.width<8){[self cancelInput];return;}
    [self updateDragX:x];self.dragging=NO;
    if([self.dragVideoID isEqualToString:self.state[@"id"]]&&self.command){
        NSArray *chapters=self.state[@"chapters"];NSUInteger n=chapters.count;double *starts=n?calloc(n,sizeof(double)):NULL;
        if(starts)for(NSUInteger i=0;i<n;i++)starts[i]=[chapters[i][@"start"] doubleValue];
        double held=timestamp-self.inputBeganAt;
        BOOL precise=self.moved||(isfinite(held)&&held>=self.inputThreshold);
        double target=tb_target(self.dragTime,precise,starts,starts?n:0);free(starts);
        NSLog(@"input %@ %.3f -> %.3f (held %.0fms, threshold %.0fms)",self.moved?@"drag":precise?@"long-press":@"tap",self.dragTime,target,held*1000,self.inputThreshold*1000);
        if(self.touchIdentity&&n>0)[self observeTouch:held];
        if(self.moved&&!self.scrubGesture)self.scrubGesture=NSUUID.UUID.UUIDString;
        self.command(self.scrubGesture?@"scrubEnd":@"seek",target,self.scrubGesture);
    }
    self.scrubGesture=nil;self.dragVideoID=nil;self.needsDisplay=YES;
}
- (void)cancelInput {
    NSString *gesture=self.scrubGesture;self.scrubGesture=nil;
    self.dragging=NO;self.touchIdentity=nil;self.dragVideoID=nil;self.needsDisplay=YES;
    if(gesture&&self.command)self.command(@"scrubCancel",0,gesture);
}
- (void)touchesBeganWithEvent:(NSEvent *)event {
    if(self.touchIdentity)return;
    for(NSTouch *t in [event touchesMatchingPhase:NSTouchPhaseBegan inView:self]){
        if(t.type!=NSTouchTypeDirect)continue;
        self.touchIdentity=t.identity;[self beginX:[t locationInView:self].x];self.inputBeganAt=event.timestamp;break;
    }
}
- (void)touchesMovedWithEvent:(NSEvent *)event {
    for(NSTouch *t in [event touchesMatchingPhase:NSTouchPhaseMoved inView:self])if([t.identity isEqual:self.touchIdentity]&&self.dragging){[self updateDragX:[t locationInView:self].x];[self sendScrubPreview];}
}
- (void)touchesEndedWithEvent:(NSEvent *)event {
    for(NSTouch *t in [event touchesMatchingPhase:NSTouchPhaseEnded inView:self])if([t.identity isEqual:self.touchIdentity]){[self endX:[t locationInView:self].x at:event.timestamp];self.touchIdentity=nil;break;}
}
- (void)touchesCancelledWithEvent:(NSEvent *)event {[self cancelInput];}
- (void)mouseDown:(NSEvent *)e {if(!self.touchIdentity)[self beginX:[self convertPoint:e.locationInWindow fromView:nil].x];}
- (void)mouseDragged:(NSEvent *)e {if(!self.touchIdentity&&self.dragging){[self updateDragX:[self convertPoint:e.locationInWindow fromView:nil].x];[self sendScrubPreview];}}
- (void)mouseUp:(NSEvent *)e {if(!self.touchIdentity)[self endX:[self convertPoint:e.locationInWindow fromView:nil].x at:CACurrentMediaTime()];}

@end

// Default on verified Apple-silicon architecture; opt out with --show-close-box.
// Restricted to Apple silicon, whose Touch Bar Macs have a physical Escape key.
@interface EmptyEscapeView : NSView
@end
@implementation EmptyEscapeView
- (NSSize)intrinsicContentSize { return NSMakeSize(0,30); }
- (BOOL)acceptsFirstResponder { return NO; }
@end
static BOOL closeExperimentRequested(void) {
#if defined(__arm64__) || defined(__aarch64__)
    NSArray *args=NSProcessInfo.processInfo.arguments;
    return ![args containsObject:@"--show-close-box"];
#else
    return NO;
#endif
}
static BOOL configureEmptyEscape(NSTouchBar *bar) {
    SEL set=NSSelectorFromString(@"setEscapeKeyReplacementItemIdentifier:");
    SEL get=NSSelectorFromString(@"escapeKeyReplacementItemIdentifier");
    SEL getItem=NSSelectorFromString(@"escapeKeyReplacementItem");
    SEL setItem=NSSelectorFromString(@"setEscapeKeyReplacementItem:");
    NSSet *original=bar.templateItems;
    @try {
        NSCustomTouchBarItem *empty=[[NSCustomTouchBarItem alloc] initWithIdentifier:emptyEscapeID];
        empty.view=[[EmptyEscapeView alloc] initWithFrame:NSMakeRect(0,0,0,30)];
        bar.templateItems=[original setByAddingObject:empty];
        if([bar respondsToSelector:set]) ((void(*)(id,SEL,id))objc_msgSend)(bar,set,emptyEscapeID);
        else if([bar respondsToSelector:setItem]) ((void(*)(id,SEL,id))objc_msgSend)(bar,setItem,empty);
        else {bar.templateItems=original;NSLog(@"close experiment: replacement setter unavailable");return NO;}
        id identifier=[bar respondsToSelector:get]?((id(*)(id,SEL))objc_msgSend)(bar,get):nil;
        id item=[bar respondsToSelector:getItem]?((id(*)(id,SEL))objc_msgSend)(bar,getItem):nil;
        NSLog(@"close experiment: replacement identifier=%@ item=%@ (request only)",identifier,item?NSStringFromClass([item class]):@"nil");
        if([identifier isEqual:emptyEscapeID]||([item isKindOfClass:NSTouchBarItem.class]&&[[item identifier] isEqual:emptyEscapeID]))return YES;
    } @catch(NSException *e) {NSLog(@"close experiment: replacement rejected %@",e);}
    @try {
        if([bar respondsToSelector:set]) ((void(*)(id,SEL,id))objc_msgSend)(bar,set,nil);
        else if([bar respondsToSelector:setItem]) ((void(*)(id,SEL,id))objc_msgSend)(bar,setItem,nil);
        bar.templateItems=original;
    } @catch(NSException *e){NSLog(@"close experiment: reset failed %@",e);}
    return NO;
}
// Read-only diagnostics confined to the window hosting our own panel.
static void inspectCloseViews(NSView *view, NSUInteger depth, NSUInteger *count) {
    if(!view||depth>24||*count>=512)return;
    (*count)++;
    NSString *name=NSStringFromClass(view.class);
    SEL selector=NSSelectorFromString(@"isSystemCloseButton");
    if([view respondsToSelector:selector]) {
        BOOL close=((BOOL(*)(id,SEL))objc_msgSend)(view,selector);
        NSLog(@"close inspection: %@ systemClose=%d hidden=%d frame=%@",name,close,view.hidden,NSStringFromRect(view.frame));
    } else if([name localizedCaseInsensitiveContainsString:@"TouchBar"] || [name localizedCaseInsensitiveContainsString:@"CloseButton"]) {
        NSLog(@"close inspection: %@ hidden=%d frame=%@",name,view.hidden,NSStringFromRect(view.frame));
    }
    for(NSView *sub in view.subviews)inspectCloseViews(sub,depth+1,count);
}

// The remote compositor can clip an oversized item without negotiating its
// width. Use the measured safe budget for the compact strip on the tested Mac.
static CGFloat preferredPanelWidth(BOOL emptyEscapeConfigured) {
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
@interface PlaybackPanel : NSView
@property(strong) NSButton *button;
@property(strong) Timeline *timeline;
@property NSSize lastLoggedSize;
@property CGFloat widthBudget;
@property CGFloat baseWidthBudget;
@property BOOL compactInsetsEnabled;
@property NSUInteger attachmentGeneration;
@end
@implementation PlaybackPanel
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
    if(self.window && [NSProcessInfo.processInfo.arguments containsObject:@"--inspect-close-box"]) {
        __weak PlaybackPanel *weakSelf=self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.2*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            PlaybackPanel *panel=weakSelf;if(!panel.window)return;
            NSLog(@"close inspection: window=%@ frame=%@",NSStringFromClass(panel.window.class),NSStringFromRect(panel.window.frame));
            NSView *root=panel;while(root.superview)root=root.superview;
            NSUInteger count=0;inspectCloseViews(root,0,&count);NSLog(@"close inspection: visited=%lu",(unsigned long)count);
        });
    }
}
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
// Monochrome area heatmap, two chapters and enlarged playhead.
// Compact menu-bar spacing; preserve a circular 5.25 pt playhead.
static NSImage *chapterBarStatusImage(BOOL enabled){
    NSImage *image=[NSImage imageWithSize:NSMakeSize(24,18) flipped:NO drawingHandler:^BOOL(NSRect rect){
        [NSGraphicsContext saveGraphicsState];
        NSAffineTransform *transform=[NSAffineTransform transform];
        NSAffineTransformStruct matrix={.m11=2.0/3.0,.m12=0,.m21=0,.m22=-.75,.tX=0,.tY=18};
        transform.transformStruct=matrix;[transform concat];
        CGFloat alpha=enabled?1:.35;
        [[NSColor colorWithWhite:0 alpha:alpha] setFill];
        NSBezierPath *heat=[NSBezierPath bezierPath];
        [heat moveToPoint:NSMakePoint(1,11)];
        [heat curveToPoint:NSMakePoint(8,5) controlPoint1:NSMakePoint(4,11) controlPoint2:NSMakePoint(4,5)];
        [heat curveToPoint:NSMakePoint(13,5) controlPoint1:NSMakePoint(12,5) controlPoint2:NSMakePoint(11,8)];
        [heat curveToPoint:NSMakePoint(18,2) controlPoint1:NSMakePoint(15,2) controlPoint2:NSMakePoint(16,0)];
        [heat curveToPoint:NSMakePoint(23.6667,8) controlPoint1:NSMakePoint(20,4) controlPoint2:NSMakePoint(21,8)];
        [heat curveToPoint:NSMakePoint(30,3) controlPoint1:NSMakePoint(26.3334,8) controlPoint2:NSMakePoint(28,2)];
        [heat curveToPoint:NSMakePoint(35,10) controlPoint1:NSMakePoint(32,4) controlPoint2:NSMakePoint(33,9)];
        [heat lineToPoint:NSMakePoint(35,12)];[heat lineToPoint:NSMakePoint(1,12)];[heat closePath];
        [NSGraphicsContext saveGraphicsState];
        NSBezierPath *mask=[NSBezierPath bezierPath];
        [mask appendBezierPathWithRect:NSMakeRect(1,0,21.1667,12)];
        [mask appendBezierPathWithRect:NSMakeRect(25.1667,0,9.8333,12)];
        [mask addClip];[heat fill];[NSGraphicsContext restoreGraphicsState];
        [[NSColor colorWithWhite:0 alpha:alpha*.45] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1,16,21.1667,2.5) xRadius:1.25 yRadius:1.25] fill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(25.1667,16,9.8333,2.5) xRadius:1.25 yRadius:1.25] fill];
        if(enabled){
            [[NSColor blackColor] setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1,16,11.3333,2.5) xRadius:1.25 yRadius:1.25] fill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(8.3958,13.75,7.875,7)] fill];
        }
        [NSGraphicsContext restoreGraphicsState];
        return YES;
    }];
    image.template=YES;
    return image;
}
// Run only the updater bundled in the current signed app, with separate argv
// (never a shell command assembled from a remote release response).
typedef void (^UpdateResult)(int,NSString *);
static void runUpdateTask(NSString *script,NSArray<NSString *> *arguments,UpdateResult completion){
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        @autoreleasepool {
            NSTask *task=[NSTask new];task.launchPath=@"/bin/bash";
            task.arguments=[@[script] arrayByAddingObjectsFromArray:arguments];
            NSPipe *pipe=[NSPipe pipe];task.standardOutput=pipe;task.standardError=pipe;
            NSError *error=nil;
            if(![task launchAndReturnError:&error]){
                dispatch_async(dispatch_get_main_queue(),^{completion(-1,error.localizedDescription?:@"실행 실패");});return;
            }
            [pipe.fileHandleForWriting closeFile];
            NSData *data=[pipe.fileHandleForReading readDataToEndOfFile];
            [task waitUntilExit];
            NSString *raw=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            NSString *output=[(raw?:@"") stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            int result=task.terminationStatus;
            dispatch_async(dispatch_get_main_queue(),^{completion(result,output);});
        }
    });
}
@interface Delegate : NSObject <NSApplicationDelegate, NSMenuDelegate>
@property(strong) Timeline *timeline;
@property(strong) NSTouchBar *bar;
@property(strong) NSButton *playButton;
@property(strong) NSView *nativeButtonOwner;
@property(strong) NSImage *playIcon,*pauseIcon;
@property NSInteger lastPlaybackIcon;
@property NSUInteger commandEpoch, presentationEpoch;
@property(strong) NSCustomTouchBarItem *tray;
@property(strong) NSStatusItem *status;
@property(strong) NSMenuItem *modeMenuItem,*reopenMenuItem,*updateMenuItem;
@property BOOL updating;
@property(strong) CBSetupWizard *setupWizard;
@property(strong) NSTimer *timer;
@property(strong) NSString *stateJS,*scrubJS,*combinedJS;
@property double lastPollAt,lastFullPollAt,targetUncertainSince;
@property double lastPreviewAt,lastPreviewTarget;
@property(copy) NSString *lastPreviewGesture;
@property BOOL targetUncertain;
@property BOOL presented, polling, enabled, busy;
@property BOOL emptyEscapeConfigured;
@property double reopenNotBefore, bridgeRetryAt;
@property unsigned int bridgeFailures;
@property(copy) dispatch_block_t pendingCommand;
@property(copy) NSString *lastStateKey;
@property(strong) dispatch_queue_t queue;
@end
@implementation Delegate
- (NSString *)versionLabel {
    NSString *version=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return version.length?[NSString stringWithFormat:@"ChapterBar v%@",version]:@"ChapterBar";
}
- (void)updateNotice:(NSString *)title detail:(NSString *)detail {
    [NSApp activateIgnoringOtherApps:YES];
    NSAlert *alert=[NSAlert new];alert.messageText=title;alert.informativeText=detail?:@"";
    [alert addButtonWithTitle:@"확인"];[alert runModal];
}
- (void)setUpdateBusy:(BOOL)busy title:(NSString *)title {
    self.updating=busy;self.updateMenuItem.title=title?:@"업데이트 확인…";
    self.updateMenuItem.action=busy?NULL:@selector(checkUpdate:);
    self.updateMenuItem.enabled=!busy;
}
- (void)checkUpdate:(id)sender {
    if(self.updating)return;
    NSString *script=[NSBundle.mainBundle pathForResource:@"update" ofType:@"sh"];
    NSString *current=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    NSString *app=NSBundle.mainBundle.bundlePath;
    if(!script.length||!current.length){[self updateNotice:@"업데이트 확인 실패" detail:@"설치 파일을 다시 확인해 주세요."];return;}
    [self setUpdateBusy:YES title:@"업데이트 확인 중…"];
    runUpdateTask(script,@[@"check"],^(int status,NSString *output){
        NSRegularExpression *version=[NSRegularExpression regularExpressionWithPattern:@"^[0-9]+\\.[0-9]+\\.[0-9]+$" options:0 error:nil];
        if(status!=0||![version numberOfMatchesInString:output options:0 range:NSMakeRange(0,output.length)]){
            [self setUpdateBusy:NO title:nil];[self updateNotice:@"업데이트 확인 실패" detail:output];return;
        }
        if([output compare:current options:NSNumericSearch]!=NSOrderedDescending){
            [self setUpdateBusy:NO title:nil];[self updateNotice:@"현재 최신 버전입니다" detail:[self versionLabel]];return;
        }
        [NSApp activateIgnoringOtherApps:YES];
        NSAlert *alert=[NSAlert new];alert.messageText=[NSString stringWithFormat:@"ChapterBar v%@ 업데이트",output];
        alert.informativeText=[NSString stringWithFormat:@"v%@ → v%@\n앱을 자동으로 재시작합니다.",current,output];
        [alert addButtonWithTitle:@"업데이트"];[alert addButtonWithTitle:@"취소"];
        if([alert runModal]!=NSAlertFirstButtonReturn){[self setUpdateBusy:NO title:nil];return;}
        [self setUpdateBusy:YES title:@"다운로드 및 검증 중…"];
        runUpdateTask(script,@[@"prepare",app,current,output],^(int result,NSString *stage){
            NSString *parent=app.stringByDeletingLastPathComponent;
            NSString *expected=[parent stringByAppendingPathComponent:@".chapterbar-update."];
            NSString *helper=[stage stringByAppendingPathComponent:@"update.sh"];
            if(result!=0||![stage hasPrefix:expected]||![NSFileManager.defaultManager fileExistsAtPath:helper]){
                [self setUpdateBusy:NO title:nil];[self updateNotice:@"업데이트 준비 실패" detail:stage];return;
            }
            // The copied helper is outside the app bundle and survives its replacement.
            NSTask *task=[NSTask new];task.launchPath=@"/bin/bash";
            task.arguments=@[helper,@"apply",app,current,output,[NSString stringWithFormat:@"%d",NSProcessInfo.processInfo.processIdentifier]];
            NSString *log=[stage stringByAppendingPathComponent:@"update.log"];
            [NSFileManager.defaultManager createFileAtPath:log contents:nil attributes:@{NSFilePosixPermissions:@0600}];
            NSFileHandle *handle=[NSFileHandle fileHandleForWritingAtPath:log];
            if(handle){task.standardOutput=handle;task.standardError=handle;}
            NSError *error=nil;
            if(![task launchAndReturnError:&error]){
                [handle closeFile];[self setUpdateBusy:NO title:nil];[self updateNotice:@"업데이트 시작 실패" detail:error.localizedDescription];return;
            }
            [handle closeFile];
            [NSApp terminate:nil];
        });
    });
}
- (void)resetTouchLearning:(id)sender {[self.timeline resetTouchLearning];}
- (void)showSetup:(id)sender {
    if(!self.setupWizard)self.setupWizard=[[CBSetupWizard alloc] initWithQueue:self.queue];
    [self invalidatePresentation];[self.setupWizard show];
}
- (void)updateStatusMenu {
    // enabled is the user's auto-display preference, not the unreliable cached
    // private modal visibility. Keep explicit recovery available while enabled.
    self.modeMenuItem.title=self.enabled?@"순정 Touch Bar로 돌아가기":@"ChapterBar 활성화";
    self.modeMenuItem.action=self.enabled?@selector(returnToSystem:):@selector(toggle:);
    self.reopenMenuItem.hidden=!self.enabled;
}
- (void)menuNeedsUpdate:(NSMenu *)menu {
    if(menu==self.status.menu){[self.timeline expireTouchLearning];[self updateStatusMenu];}
}
- (void)updateStatusIcon {
    NSStatusBarButton *button=self.status.button;
    NSString *label=[NSString stringWithFormat:@"%@ — %@",[self versionLabel],self.enabled?@"On":@"Off"];
    button.title=@"";button.imagePosition=NSImageOnly;
    button.image=chapterBarStatusImage(self.enabled);
    button.toolTip=label;button.accessibilityLabel=label;
    [self updateStatusMenu];
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    if([NSProcessInfo.processInfo.arguments containsObject:@"--probe-native"]){nativeProbe();[NSApp terminate:nil];return;}
    self.queue=dispatch_queue_create("local.touchbarchapters.safari",DISPATCH_QUEUE_SERIAL);
    self.stateJS=[NSString stringWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"state" withExtension:@"js"] encoding:NSUTF8StringEncoding error:nil];
    self.scrubJS=[NSString stringWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"scrub" withExtension:@"js"] encoding:NSUTF8StringEncoding error:nil];
    self.combinedJS=[NSString stringWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"combined" withExtension:@"js"] encoding:NSUTF8StringEncoding error:nil];
    if(!self.stateJS.length||!self.scrubJS.length||!self.combinedJS.length){NSLog(@"Missing bridge JS; rebuild the application");[NSApp terminate:nil];return;}
    self.enabled=YES;self.timeline=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    self.timeline.allowedTouchTypes=NSTouchTypeMaskDirect;
    __weak Delegate *weakSelf=self;self.timeline.command=^(NSString *op,double t,NSString *gesture){[weakSelf send:op time:t gesture:gesture];};
    self.bar=[NSTouchBar new]; NSCustomTouchBarItem *item=[[NSCustomTouchBarItem alloc] initWithIdentifier:itemID];
    // Use AVKit's own private button factory, retaining the originating scrubber.
    if(![NSProcessInfo.processInfo.arguments containsObject:@"--appkit-button"]){ @try {
        dlopen("/System/Library/Frameworks/AVKit.framework/AVKit",RTLD_LAZY|RTLD_LOCAL);
        Class cls=NSClassFromString(@"AVTouchBarScrubber");SEL make=NSSelectorFromString(@"_makePlayButton");
        if(cls){self.nativeButtonOwner=[[cls alloc] initWithFrame:NSMakeRect(0,0,555,30)];
            if([self.nativeButtonOwner respondsToSelector:make]){
                id native=((id(*)(id,SEL))objc_msgSend)(self.nativeButtonOwner,make);
                if([native isKindOfClass:NSButton.class]){
                    self.playButton=native;[self.playButton removeFromSuperview];
                    for(NSString *binding in @[@"value",@"enabled",@"target",@"argument",@"image",@"alternateImage",@"state",@"objectValue"]){if([self.playButton infoForBinding:binding])[self.playButton unbind:binding];}
                    self.playButton.target=self;self.playButton.action=@selector(togglePlayback:);
                    NSLog(@"play button: AVKit factory %@",NSStringFromClass(self.playButton.class));
                }
            }
        }
    }@catch(NSException *e){NSLog(@"AVKit button factory failed: %@",e);self.playButton=nil;self.nativeButtonOwner=nil;} }
    if(!self.playButton){self.playButton=[NSButton buttonWithImage:[NSImage imageNamed:NSImageNameTouchBarPlayTemplate] target:self action:@selector(togglePlayback:)];self.playButton.bordered=YES;NSLog(@"play button: AppKit fallback (not original AVKit)");}
    // Keep the AVKit-created button/bezel, but make Safari state the only
    // authority for the icon, independent of the NSButton cell toggle state.
    self.playIcon=[NSImage imageNamed:NSImageNameTouchBarPlayTemplate];
    self.pauseIcon=[NSImage imageNamed:NSImageNameTouchBarPauseTemplate];
    if(@available(macOS 11.0,*)){
        if(!self.playIcon)self.playIcon=[NSImage imageWithSystemSymbolName:@"play.fill" accessibilityDescription:@"Play"];
        if(!self.pauseIcon)self.pauseIcon=[NSImage imageWithSystemSymbolName:@"pause.fill" accessibilityDescription:@"Pause"];
    }
    [self.playButton setButtonType:NSButtonTypeMomentaryPushIn];
    self.playButton.imagePosition=NSImageOnly;
    self.playButton.state=NSControlStateValueOff;
    self.lastPlaybackIcon=-1;
    NSLog(@"play icon assets: play=%@ pause=%@",self.playIcon?@"available":@"missing",self.pauseIcon?@"available":@"missing");
    self.playButton.enabled=NO;
    self.playButton.accessibilityLabel=@"Play";
    PlaybackPanel *panel=[[PlaybackPanel alloc] initWithFrame:NSMakeRect(0,0,600,30)];
    panel.widthBudget=600;
    panel.button=self.playButton;panel.timeline=self.timeline;
    // The panel owns frame layout. Never let the standalone button's fitting size
    // compete with the timeline at NSTouchBar's item level.
    self.playButton.translatesAutoresizingMaskIntoConstraints=YES;
    self.timeline.translatesAutoresizingMaskIntoConstraints=YES;
    [panel addSubview:self.playButton];[panel addSubview:self.timeline];
    [panel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [panel setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    panel.needsLayout=YES;[panel layoutSubtreeIfNeeded];
    item.view=panel;item.visibilityPriority=NSTouchBarItemPriorityHigh;
    self.bar.templateItems=[NSSet setWithObject:item];self.bar.defaultItemIdentifiers=@[itemID];
    if(closeExperimentRequested())self.emptyEscapeConfigured=configureEmptyEscape(self.bar);
    else if([NSProcessInfo.processInfo.arguments containsObject:@"--experimental-hide-close-box"])NSLog(@"close experiment: disabled (architecture or explicit show-close-box)");
    panel.baseWidthBudget=preferredPanelWidth(self.emptyEscapeConfigured);
    panel.widthBudget=panel.baseWidthBudget;
    panel.compactInsetsEnabled=self.emptyEscapeConfigured&&panel.baseWidthBudget==676.0&&![NSProcessInfo.processInfo.arguments containsObject:@"--legacy-outer-margins"];
    for(NSString *arg in NSProcessInfo.processInfo.arguments)if([arg hasPrefix:@"--panel-width="])panel.compactInsetsEnabled=NO;
    [panel invalidateIntrinsicContentSize];
    [panel setFrameSize:NSMakeSize(panel.widthBudget,30)];
    [panel layoutSubtreeIfNeeded];
    NSLog(@"panel budget: %.1f (empty escape=%d)",panel.widthBudget,self.emptyEscapeConfigured);
    self.status=[NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];[self updateStatusIcon];
    NSMenu *menu=[NSMenu new];menu.delegate=self;
    NSMenuItem *versionItem=[[NSMenuItem alloc] initWithTitle:[self versionLabel] action:NULL keyEquivalent:@""];
    versionItem.enabled=NO;[menu addItem:versionItem];
    self.updateMenuItem=[[NSMenuItem alloc] initWithTitle:@"업데이트 확인…" action:@selector(checkUpdate:) keyEquivalent:@""];
    self.updateMenuItem.target=self;[menu addItem:self.updateMenuItem];
    NSMenuItem *setupItem=[[NSMenuItem alloc] initWithTitle:@"Safari 연결 설정…" action:@selector(showSetup:) keyEquivalent:@""];setupItem.target=self;[menu addItem:setupItem];
    NSMenuItem *resetTouch=[[NSMenuItem alloc] initWithTitle:@"터치 학습 초기화" action:@selector(resetTouchLearning:) keyEquivalent:@""];resetTouch.target=self;[menu addItem:resetTouch];[menu addItem:NSMenuItem.separatorItem];
    self.modeMenuItem=[[NSMenuItem alloc] initWithTitle:@"" action:@selector(toggle:) keyEquivalent:@""];
    self.modeMenuItem.target=self;[menu addItem:self.modeMenuItem];
    self.reopenMenuItem=[[NSMenuItem alloc] initWithTitle:@"Touch Bar 다시 열기" action:@selector(manual:) keyEquivalent:@""];
    self.reopenMenuItem.target=self;[menu addItem:self.reopenMenuItem];
    NSMenuItem *quitItem=[[NSMenuItem alloc] initWithTitle:@"ChapterBar 종료" action:@selector(quit:) keyEquivalent:@""];
    quitItem.target=self;[menu addItem:quitItem];
    self.status.menu=menu;[self updateStatusMenu];
    void *dfr=dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation",RTLD_LAZY|RTLD_LOCAL);
    SEL add=NSSelectorFromString(@"addSystemTrayItem:");void (*presence)(NSString *,BOOL)=dfr?dlsym(dfr,"DFRElementSetControlStripPresenceForIdentifier"):NULL;
    void (*closeBox)(BOOL)=dfr?dlsym(dfr,"DFRSystemModalShowsCloseBoxWhenFrontMost"):NULL;
    BOOL showCloseBox=!self.emptyEscapeConfigured||[NSProcessInfo.processInfo.arguments containsObject:@"--show-close-box"];
    if(closeBox){closeBox(showCloseBox);NSLog(@"system close box requested: %@",showCloseBox?@"visible":@"hidden");}
    else NSLog(@"system close box API unavailable");
    BOOL showTray=[NSProcessInfo.processInfo.arguments containsObject:@"--show-tray"]||[NSProcessInfo.processInfo.arguments containsObject:@"--keep-tray-link"];
    if(showTray&&presence&&[NSTouchBarItem respondsToSelector:add]){self.tray=[[NSCustomTouchBarItem alloc] initWithIdentifier:trayID];self.tray.view=[NSButton buttonWithTitle:@"CB" target:self action:@selector(manual:)];((void(*)(id,SEL,id))objc_msgSend)(NSTouchBarItem.class,add,self.tray);presence(trayID,YES);}
    else if(presence){presence(trayID,NO);NSLog(@"ChapterBar tray: hidden; menu bar reopen remains available");}
    self.timer=[NSTimer timerWithTimeInterval:(1.0/60.0) target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(frontApplicationChanged:) name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(activeSpaceChanged:) name:NSWorkspaceActiveSpaceDidChangeNotification object:nil];
    if([NSProcessInfo.processInfo.arguments containsObject:@"--setup"])[self showSetup:nil];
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
    NSArray *args=NSProcessInfo.processInfo.arguments;
    BOOL legacy=(![args containsObject:@"--experimental-placement"]&&!self.emptyEscapeConfigured)||[args containsObject:@"--legacy-modal"], showClose=!self.emptyEscapeConfigured||[args containsObject:@"--show-close-box"];
    if(self.emptyEscapeConfigured){
        void *h=dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation",RTLD_LAZY|RTLD_LOCAL);
        void (*closeBox)(BOOL)=h?dlsym(h,"DFRSystemModalShowsCloseBoxWhenFrontMost"):NULL;
        if(closeBox)closeBox(NO);if(h)dlclose(h);
        NSLog(@"close experiment: presenting with empty replacement; frontmost=%@",NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier);
    }
    if(!legacy&&!showClose){
        void *h=dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation",RTLD_LAZY|RTLD_LOCAL);
        void (*closeBox)(BOOL)=h?dlsym(h,"DFRSystemModalShowsCloseBoxWhenFrontMost"):NULL;
        if(closeBox)closeBox(NO);
        NSString *link=[args containsObject:@"--keep-tray-link"]&&self.tray?trayID:nil;
        for(NSString *name in @[@"presentSystemModalTouchBar:placement:systemTrayItemIdentifier:",@"presentSystemModalFunctionBar:placement:systemTrayItemIdentifier:"]){
            SEL sel=NSSelectorFromString(name);if(![NSTouchBar respondsToSelector:sel])continue;
            NSMethodSignature *sig=[NSTouchBar methodSignatureForSelector:sel];
            if(sig.numberOfArguments!=5||strcmp(sig.methodReturnType,@encode(void))!=0)continue;
            const char *placement=[sig getArgumentTypeAtIndex:3];
            if(strcmp(placement,@encode(long long))!=0&&strcmp(placement,@encode(long))!=0&&strcmp(placement,@encode(unsigned long long))!=0&&strcmp(placement,@encode(unsigned long))!=0)continue;
            ((void(*)(id,SEL,id,long long,id))objc_msgSend)(NSTouchBar.class,sel,self.bar,0,link);
            self.presented=YES;NSLog(@"modal present requested: %@ placement=0 trayLink=%@ closeBox=hidden (request only)",name,link?:@"none");if(h)dlclose(h);return;
        }
        if(h)dlclose(h);NSLog(@"explicit placement unavailable; falling back to original modal");
    }
    for(NSString *name in @[@"presentSystemModalTouchBar:systemTrayItemIdentifier:",@"presentSystemModalFunctionBar:systemTrayItemIdentifier:"]){SEL s=NSSelectorFromString(name);if([NSTouchBar respondsToSelector:s]){((void(*)(id,SEL,id,id))objc_msgSend)(NSTouchBar.class,s,self.bar,self.tray?trayID:nil);self.presented=YES;NSLog(@"modal present requested: %@",name);return;}}
    NSLog(@"System modal API unavailable");self.enabled=NO;[self updateStatusIcon];
}
- (void)hide {
    if(!self.presented)return;[self dismissModal];
}
- (void)dismissModal {
    [self.timeline cancelInput];for(NSString *name in @[@"dismissSystemModalTouchBar:",@"dismissSystemModalFunctionBar:"]){SEL s=NSSelectorFromString(name);if([NSTouchBar respondsToSelector:s]){((void(*)(id,SEL,id))objc_msgSend)(NSTouchBar.class,s,self.bar);break;}}self.presented=NO;[self restoreTray];
}
// Focus/enable transitions invalidate any outstanding sample without losing the
// in-flight command's completion (which independently owns the busy flag).
- (void)invalidatePresentation {
    BOOL hadTarget=self.timeline.state!=nil||self.presented||self.targetUncertain;
    self.presentationEpoch++;self.pendingCommand=nil;self.lastPollAt=0;self.lastFullPollAt=0;
    // Cancel input without dispatching a command to a departing document.
    self.targetUncertain=YES;[self.timeline clearState];self.lastStateKey=nil;
    if(hadTarget)[self dismissModal];
    self.targetUncertain=NO;self.targetUncertainSince=0;
    [self updatePlaybackButton];
}
- (void)activeSpaceChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(),^{
        if(!self.enabled||self.setupWizard.isRunning)return;
        NSLog(@"Safari Space changed: invalidate presentation and target");
        BOOL hadTarget=self.timeline.state!=nil||self.presented||self.targetUncertain;
        [self invalidatePresentation];
        if(!hadTarget)[self dismissModal];
        [self resetBridgeBackoff];
        self.reopenNotBefore=fmax(self.reopenNotBefore,CACurrentMediaTime()+.20);
    });
}
- (void)acceptSafariState:(NSDictionary *)obj {
    NSDictionary *old=self.timeline.state;
    // The private modal API reports a request, not actual visibility.
    // Fullscreen changes and tab reactivation can dismiss the modal without
    // changing our cached flag. Re-arm once per observed context transition.
    BOOL sameDocument=[old[@"documentToken"] isEqual:obj[@"documentToken"]];
    BOOL sameMode=[old[@"fullscreenTarget"] isEqual:obj[@"fullscreenTarget"]];
    BOOL sameRevision=[old[@"presentationRevision"] isEqual:obj[@"presentationRevision"]];
    if(tb_rearm_presentation(old!=nil,sameDocument,sameMode,sameRevision,self.targetUncertain)){
        NSLog(@"Safari presentation context changed: doc=%d mode=%d revision=%d",sameDocument,sameMode,sameRevision);
        self.presentationEpoch++;self.pendingCommand=nil;self.targetUncertain=YES;
        [self dismissModal];[self.timeline clearPending];
        self.reopenNotBefore=fmax(self.reopenNotBefore,CACurrentMediaTime()+.12);
    }
    self.targetUncertain=NO;self.targetUncertainSince=0;
    [self.timeline acceptState:obj];[self updatePlaybackButton];[self show];
}
- (void)frontApplicationChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(),^{
        if(![self safariFront])[self invalidatePresentation];
        else {[self resetBridgeBackoff];[self tick:nil];}
    });
}
- (void)resetBridgeBackoff {self.bridgeFailures=0;self.bridgeRetryAt=0;}
- (void)recordBridgeResult:(BOOL)failed {
    if(!failed){[self resetBridgeBackoff];return;}
    if(self.bridgeFailures<5)self.bridgeFailures++;
    self.bridgeRetryAt=CACurrentMediaTime()+tb_bridge_backoff(self.bridgeFailures);
}
- (void)tick:(id)sender {
    if(self.setupWizard.isRunning)return;
    if(!self.enabled||![self safariFront]){
        if(self.timeline.state||self.presented)[self invalidatePresentation];
        return;
    }
    self.timeline.needsDisplay=YES;[self updatePlaybackButton];
    // A stationary drag still renews the page-side recovery lease.
    [self.timeline sendScrubPreview];
    if(self.timeline.pendingSeek&&CACurrentMediaTime()>self.timeline.pendingDeadline&&!self.busy){[self.timeline clearPending];NSLog(@"seek confirmation timeout");}
    if(self.polling||self.busy||!self.stateJS||CACurrentMediaTime()<fmax(self.reopenNotBefore,self.bridgeRetryAt))return;
    double pollNow=CACurrentMediaTime();
    BOOL browserScrub=[self.timeline.state[@"scrubbing"] boolValue]||[self.timeline.state[@"scrubSettling"] boolValue];
    BOOL interactive=browserScrub||[self.timeline.state[@"seeking"] boolValue]||self.timeline.pendingSeek||self.timeline.dragging;
    if(self.timeline.dragging&&self.timeline.moved&&pollNow-self.lastPreviewAt<.45)return;
    if(pollNow-self.lastPollAt<tb_poll_interval(self.timeline.state!=nil,self.targetUncertain,interactive,[self.timeline.state[@"paused"] boolValue]))return;
    BOOL fast=self.timeline.state&&!self.targetUncertain&&pollNow-self.lastFullPollAt<(interactive?2.0:1.0);
    NSString *routeDocument=self.timeline.state&&!self.targetUncertain?self.timeline.state[@"documentToken"]:nil;
    BOOL routeFullscreen=[self.timeline.state[@"fullscreenTarget"] boolValue];
    self.lastPollAt=pollNow;if(!fast)self.lastFullPollAt=pollNow;
    NSString *known=self.timeline.heatImage?self.timeline.heatImageKey?:@"":@"";
    NSData *tokenData=[NSJSONSerialization dataWithJSONObject:@[known] options:0 error:nil];
    NSString *tokenJSON=[[NSString alloc] initWithData:tokenData encoding:NSUTF8StringEncoding];
    NSString *js=[self.stateJS stringByReplacingOccurrencesOfString:@"/*CHAPTERBAR_HEAT_TOKEN*/ \"\"" withString:[tokenJSON?:@"[\"\"]" stringByAppendingString:@"[0]"]];
    // Install the command function once, in the same document as the reader.
    js=[NSString stringWithFormat:@"(()=>{window.__chapterBarLiveEnabled=false;window.__chapterBarCommandV1=(%@);window.__chapterBarCombinedV1=(%@);return (%@);})()",self.scrubJS,self.combinedJS,js];
    // Full metadata refresh uses the cached raw route too. A missing reader
    // falls back to full discovery without executing a side effect.
    NSString *fastJS=routeDocument.length?[NSString stringWithFormat:@"window.__chapterBarStateReaderV3(%@ [0],%@)",tokenJSON?:@"[\"\"]",fast?@"true":@"false"]:nil;
    self.polling=YES;NSUInteger epoch=self.commandEpoch, presentation=self.presentationEpoch;
    dispatch_async(self.queue,^{@autoreleasepool{
        BOOL failed=NO;NSString *result=evalJS(js,&failed,nil,routeDocument,routeFullscreen,fastJS);NSData *data=[result dataUsingEncoding:NSUTF8StringEncoding];
        id obj=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
        dispatch_async(dispatch_get_main_queue(),^{
            self.polling=NO;
            if(self.busy||epoch!=self.commandEpoch||presentation!=self.presentationEpoch)return;
            [self recordBridgeResult:failed];
            if(!self.enabled||![self safariFront]){[self invalidatePresentation];return;}
            // During fullscreen Space changes Safari may briefly return no
            // focused document. Retain the last display for a bounded grace
            // period, but block all commands until identity is verified again.
            if(!failed&&!result.length&&self.timeline.state){
                if(!self.targetUncertain){
                    self.targetUncertain=YES;self.targetUncertainSince=CACurrentMediaTime();
                    self.presentationEpoch++;self.pendingCommand=nil;
                    [self.timeline cancelInput];[self.timeline clearPending];
                    [self updatePlaybackButton];
                }
                if(CACurrentMediaTime()-self.targetUncertainSince<.65)return;
            }
            if(!tb_valid_state(obj)){[self invalidatePresentation];self.lastPollAt=CACurrentMediaTime();return;}
            BOOL modeChanged=![self.timeline.state[@"fullscreenTarget"] isEqual:obj[@"fullscreenTarget"]];
            if(self.targetUncertain||modeChanged){self.lastPollAt=0;self.lastFullPollAt=0;}
            NSString *key=[NSString stringWithFormat:@"%@|%@|%lu|%@|names=%@|heat=%@|calibration=%@",obj[@"id"],obj[@"source"],(unsigned long)[obj[@"chapters"] count],obj[@"diagnostics"][@"activeIndex"],obj[@"diagnostics"][@"namedCount"],obj[@"heatSource"],obj[@"diagnostics"][@"heatGeometry"]?:obj[@"diagnostics"][@"heatCalibration"]];
            if(![key isEqualToString:self.lastStateKey]){NSLog(@"state %@ diagnostics=%@",key,obj[@"diagnostics"]);self.lastStateKey=key;}
            if(![self.timeline.state[@"documentToken"] isEqualToString:obj[@"documentToken"]]||![self.timeline.state[@"fullscreenTarget"] isEqual:obj[@"fullscreenTarget"]])NSLog(@"FULLSCREEN target mode=%@ video=%@",[obj[@"fullscreenTarget"] boolValue]?@"focused-fullscreen":@"selected-tab",obj[@"id"]);
            [self acceptSafariState:obj];
            if([obj[@"scrubbing"] boolValue]||[obj[@"scrubSettling"] boolValue]||[obj[@"seeking"] boolValue]||self.timeline.pendingSeek)
                dispatch_async(dispatch_get_main_queue(),^{if(presentation==self.presentationEpoch)[self tick:nil];});
        });
    }});
}
- (void)togglePlayback:(id)sender {[self send:@"toggle" time:0 gesture:nil];}
- (void)updatePlaybackButton {
    BOOL active=[self.timeline.state[@"active"] boolValue], paused=[self.timeline.state[@"paused"] boolValue];
    self.playButton.enabled=active&&!self.targetUncertain&&!self.busy&&!self.timeline.dragging&&![self.timeline.state[@"scrubbing"] boolValue];
    if(!active)return;
    NSImage *image=paused?self.playIcon:self.pauseIcon;
    // Both normal and alternate images agree; the native button's internal
    // highlighted/on state cannot substitute a stale icon.
    if(image){
        if(self.playButton.image!=image)self.playButton.image=image;
        if(self.playButton.alternateImage!=image)self.playButton.alternateImage=image;
        if(self.playButton.state!=NSControlStateValueOff)self.playButton.state=NSControlStateValueOff;
    }
    self.playButton.accessibilityLabel=paused?@"Play":@"Pause";
    if(self.lastPlaybackIcon!=(NSInteger)paused){
        self.lastPlaybackIcon=(NSInteger)paused;self.playButton.needsDisplay=YES;
        NSLog(@"playback icon: %@ (Safari paused=%d, asset=%@)",paused?@"play":@"pause",paused,image?@"available":@"missing");
    }
}
- (void)send:(NSString *)op time:(double)t gesture:(NSString *)gesture {
    if(self.setupWizard.isRunning||self.targetUncertain)return;
    NSString *videoID=self.timeline.state[@"id"],*documentToken=self.timeline.state[@"documentToken"];if(!videoID||!documentToken.length||!self.enabled||![self safariFront]||!isfinite(t))return;
    BOOL preview=[op isEqualToString:@"scrubPreview"], ending=[op isEqualToString:@"scrubEnd"], cancel=[op isEqualToString:@"scrubCancel"];
    BOOL seek=[op isEqualToString:@"seek"]||ending;
    if(self.busy&&!seek&&!preview&&!cancel)return;
    if(preview&&([self.timeline.state[@"scrubbing"] boolValue]||self.busy))return;
    if(seek||preview)t=tb_clamp(t,0,[self.timeline.state[@"duration"] doubleValue]);
    if(preview){
        double now=CACurrentMediaTime();
        if([self.lastPreviewGesture isEqualToString:gesture]){
            double interval=fabs(t-self.lastPreviewTarget)<1e-6?.40:0;
            if(now-self.lastPreviewAt<interval)return;
        }
        self.lastPreviewAt=now;self.lastPreviewTarget=t;self.lastPreviewGesture=gesture;
    }
    BOOL routeFullscreen=[self.timeline.state[@"fullscreenTarget"] boolValue];
    NSUInteger epoch=++self.commandEpoch, presentation=self.presentationEpoch;
    if(seek){self.timeline.pendingSeek=YES;self.timeline.pendingVideoID=videoID;self.timeline.pendingTime=t;self.timeline.pendingSince=CACurrentMediaTime();self.timeline.pendingDeadline=self.timeline.pendingSince+5;self.timeline.needsDisplay=YES;}
    NSData *data=[NSJSONSerialization dataWithJSONObject:@[op,videoID,@(t),gesture?:@""] options:0 error:nil];NSString *json=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if(!json||!self.scrubJS.length)return;
    NSString *known=self.timeline.heatImage?self.timeline.heatImageKey?:@"":@"";
    NSData *meta=[NSJSONSerialization dataWithJSONObject:@[known,documentToken] options:0 error:nil];
    NSString *params=[[NSString alloc] initWithData:meta encoding:NSUTF8StringEncoding];if(!params)return;
    BOOL full=CACurrentMediaTime()-self.lastFullPollAt>=2.0;
    // Keep steady-state messages short, just as in the measured F4 path.
    NSString *invoke=[NSString stringWithFormat:@"window.__chapterBarCombinedV1(window.__chapterBarCommandV1,window.__chapterBarStateReaderV3,%@,%@[0],%@,%@[1],%@)",json,params,fullscreenPredicate,params,full?@"false":@"true"];
    NSString *direct=[NSString stringWithFormat:@"(()=>{if(typeof window.__chapterBarCommandV1!=='function'||typeof window.__chapterBarCombinedV1!=='function')return '%@';return (%@);})()",cbRouteMiss,invoke];
    // Only a proven pre-execution route miss reaches this bootstrapping path.
    NSString *js=[NSString stringWithFormat:@"(()=>{window.__chapterBarLiveEnabled=false;window.__chapterBarCommandV1=(%@);window.__chapterBarCombinedV1=(%@);if(typeof window.__chapterBarStateReaderV3!=='function')(%@);return (%@);})()",self.scrubJS,self.combinedJS,self.stateJS,invoke];
    // Keep at most one running Apple Event and one replaceable latest seek.
    // Check the epoch immediately before dispatching the event, not merely on reply.
    dispatch_block_t start=^{
        self.busy=YES;[self updatePlaybackButton];
        dispatch_async(self.queue,^{@autoreleasepool{
            __block BOOL allowed=NO;
            dispatch_sync(dispatch_get_main_queue(),^{
                allowed=tb_command_allowed(epoch,self.commandEpoch,presentation,self.presentationEpoch,
                    self.enabled&&!self.targetUncertain,[self safariFront],([videoID isEqualToString:self.timeline.state[@"id"]]&&[documentToken isEqualToString:self.timeline.state[@"documentToken"]]),
                    CACurrentMediaTime()>=self.bridgeRetryAt);
            });
            BOOL failed=NO;NSString *result=allowed?evalJS(js,&failed,documentToken,documentToken,routeFullscreen,direct):nil;
            id decoded=result.length?[NSJSONSerialization JSONObjectWithData:[result dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil]:nil;
            NSDictionary *reply=[decoded isKindOfClass:NSDictionary.class]?decoded:nil;
            NSString *commandResult=[reply[@"result"] isKindOfClass:NSString.class]?reply[@"result"]:nil;
            if(allowed&&!preview)NSLog(@"command %@ %.3f -> %@",op,t,commandResult);
            dispatch_async(dispatch_get_main_queue(),^{
                if(allowed&&presentation==self.presentationEpoch)[self recordBridgeResult:failed];
                if(epoch==self.commandEpoch&&presentation==self.presentationEpoch&&seek){
                    if(![commandResult isEqualToString:@"ok"]){[self.timeline clearPending];NSLog(@"seek command skipped or rejected");}
                    else {self.timeline.pendingSince=CACurrentMediaTime();self.timeline.pendingDeadline=self.timeline.pendingSince+3;}
                }
                if(allowed&&epoch==self.commandEpoch&&presentation==self.presentationEpoch&&self.enabled&&[self safariFront]){
                    id state=reply[@"state"];
                    if(tb_valid_state(state)&&[state[@"id"] isEqual:videoID]&&[state[@"documentToken"] isEqual:documentToken]){
                        self.lastPollAt=CACurrentMediaTime();if(full)self.lastFullPollAt=self.lastPollAt;
                        [self acceptSafariState:state];
                    }else {self.lastPollAt=0;self.lastFullPollAt=0;}
                }
                dispatch_block_t next=self.pendingCommand;self.pendingCommand=nil;self.busy=NO;
                if(preview&&epoch==self.commandEpoch&&presentation==self.presentationEpoch&&[commandResult isEqualToString:@"browser-owned"]){[self.timeline cancelInput];}
                if(next)next();else if(preview){[self.timeline sendScrubPreview];[self updatePlaybackButton];}else [self tick:nil];
            });
        }});
    };
    if(self.busy)self.pendingCommand=start;else start();
}
- (void)toggle:(id)sender {self.enabled=!self.enabled;if(!self.enabled)[self invalidatePresentation];else {[self resetBridgeBackoff];[self tick:nil];}[self updateStatusIcon];}
- (void)returnToSystem:(id)sender {
    self.enabled=NO;[self updateStatusIcon];BOOL wasPresented=self.presented;[self invalidatePresentation];if(!wasPresented)[self dismissModal];
}
- (void)manual:(id)sender {
    // The system close button can dismiss the modal without informing us.
    // Never trust our cached presented flag on an explicit reopen request.
    self.enabled=YES;[self updateStatusIcon];
    self.reopenNotBefore=0;[self resetBridgeBackoff];
    NSLog(@"manual reopen: cached presented=%d",self.presented);
    BOOL wasPresented=self.presented;[self invalidatePresentation];if(!wasPresented)[self dismissModal];
    // The menu item can also be invoked while another app is foreground.
    // Explicitly restore Safari; polling will validate the active video before showing.
    if(![self safariFront]){
        NSRunningApplication *safari=[NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.Safari"].firstObject;
        if(safari)[safari activateWithOptions:NSApplicationActivateIgnoringOtherApps];
        else NSLog(@"manual reopen: Safari is not running");
    }
    // Always validate a fresh sample before reopening; the active tab may have changed.
    dispatch_async(dispatch_get_main_queue(),^{[self tick:nil];});
}
- (void)quit:(id)sender {[NSApp terminate:nil];}
- (void)applicationWillTerminate:(NSNotification *)n {
    self.enabled=NO;self.presentationEpoch++;self.pendingCommand=nil;
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];[self.timer invalidate];[self.timeline stopTimeFadeTimer];[self hide];if(self.tray){SEL rm=NSSelectorFromString(@"removeSystemTrayItem:");if([NSTouchBarItem respondsToSelector:rm])((void(*)(id,SEL,id))objc_msgSend)(NSTouchBarItem.class,rm,self.tray);void *h=dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation",RTLD_LAZY|RTLD_LOCAL);void (*p)(NSString *,BOOL)=h?dlsym(h,"DFRElementSetControlStripPresenceForIdentifier"):NULL;if(p)p(trayID,NO);}
}
@end
int main(int argc,const char *argv[]){@autoreleasepool{NSApplication *app=NSApplication.sharedApplication;[app setActivationPolicy:NSApplicationActivationPolicyAccessory];__attribute__((objc_precise_lifetime)) Delegate *delegate=[Delegate new];app.delegate=delegate;[app run];}return 0;}
