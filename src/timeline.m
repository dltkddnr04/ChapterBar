#import "timeline.h"
#import <QuartzCore/QuartzCore.h>
#import <ImageIO/ImageIO.h>
static NSImage *CBDecodeHeat(NSString *encoded){
    if(!encoded.length||encoded.length>2*1024*1024)return nil;
    NSData *data=[[NSData alloc] initWithBase64EncodedString:encoded options:0];if(!data)return nil;
    CGImageSourceRef source=CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL);if(!source)return nil;
    NSDictionary *props=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source,0,NULL));
    NSUInteger w=[props[(__bridge NSString *)kCGImagePropertyPixelWidth] unsignedIntegerValue],h=[props[(__bridge NSString *)kCGImagePropertyPixelHeight] unsignedIntegerValue];
    NSImage *image=nil;
    if(CGImageSourceGetType(source)&&CFEqual(CGImageSourceGetType(source),CFSTR("public.png"))&&CGImageSourceGetCount(source)==1&&w>0&&w<=2400&&h>0&&h<=100){
        CGImageRef raster=CGImageSourceCreateImageAtIndex(source,0,NULL);
        if(raster){image=[[NSImage alloc] initWithCGImage:raster size:NSMakeSize(w,h)];CGImageRelease(raster);}
    }
    CFRelease(source);return image;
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
@interface CBRenderPlane:NSView
@property(weak) Timeline *owner;
@property BOOL staticPlane;
@end
@implementation CBRenderPlane
- (BOOL)isOpaque{return self.staticPlane;}
- (NSView *)hitTest:(NSPoint)point{return nil;}
- (void)drawRect:(NSRect)dirty{if(self.staticPlane)[self.owner drawStatic];else [self.owner drawDynamic];}
@end
@implementation Timeline
- (void)setNeedsDisplay:(BOOL)flag{[super setNeedsDisplay:flag];if(flag)self.dynamicView.needsDisplay=YES;}
- (void)setFrameSize:(NSSize)size{[super setFrameSize:size];self.staticView.frame=self.bounds;self.dynamicView.frame=self.bounds;self.staticView.needsDisplay=YES;self.dynamicView.needsDisplay=YES;}
- (void)drawRect:(NSRect)dirty{} // parent is only the input surface

- (instancetype)initWithFrame:(NSRect)frame {
    if((self=[super initWithFrame:frame])){
        self.wantsLayer=YES;
        CBRenderPlane *back=[[CBRenderPlane alloc] initWithFrame:self.bounds];back.owner=self;back.staticPlane=YES;back.wantsLayer=YES;back.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
        CBRenderPlane *front=[[CBRenderPlane alloc] initWithFrame:self.bounds];front.owner=self;front.wantsLayer=YES;front.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
        self.staticView=back;self.dynamicView=front;[self addSubview:back];[self addSubview:front];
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
    [super viewDidMoveToWindow];[self stopTimeFadeTimer];tb_time_fade_reset(&_timeFade);[self resetChapterFade];self.staticView.needsDisplay=YES;self.needsDisplay=YES;
}
- (void)clearPending {BOOL wasPending=self.pendingSeek;self.pendingSeek=NO;self.pendingVideoID=nil;if(wasPending)self.needsDisplay=YES;}
- (void)clearState {
    [self cancelInput];[self clearPending];[self stopTimeFadeTimer];
    tb_time_fade_reset(&_timeFade);[self resetChapterFade];
    self.state=nil;self.heatImage=nil;self.heatImageKey=nil;self.geometrySegments=nil;self.geometryMask=nil;self.geometryTrack=nil;self.geometryChapters=nil;self.received=0;self.staticView.needsDisplay=YES;self.needsDisplay=YES;
}
- (void)acceptState:(NSDictionary *)obj {
    double now=CACurrentMediaTime();
    NSDictionary *oldState=self.state;NSImage *oldHeat=self.heatImage;
    if(![self.state[@"id"] isEqualToString:obj[@"id"]]||![self.state[@"documentToken"] isEqualToString:obj[@"documentToken"]]){[self clearState];}
    else if([self.state[@"chapters"] count]!=[obj[@"chapters"] count]){[self cancelInput];[self resetChapterFade];}
    if([obj[@"scrubbing"] boolValue]||[obj[@"scrubSettling"] boolValue]){[self cancelInput];[self clearPending];}
    if(self.pendingSeek){
        if(![self.pendingVideoID isEqualToString:obj[@"id"]]||now>self.pendingDeadline){NSLog(@"seek hold ended: expired or video changed");[self clearPending];}
        else if(![obj[@"seeking"] boolValue]&&tb_seek_confirmed([obj[@"time"] doubleValue],self.pendingTime,now-self.pendingSince,[obj[@"rate"] doubleValue],[obj[@"paused"] boolValue])){NSLog(@"seek confirmed %.3f",[obj[@"time"] doubleValue]);[self clearPending];}
    }
    NSString *token=[obj[@"heatToken"] isKindOfClass:NSString.class]?obj[@"heatToken"]:@"";
    NSString *encoded=[obj[@"heatImage"] isKindOfClass:NSString.class]?obj[@"heatImage"]:nil;
    // An omitted image is valid only for the exact raster already decoded here.
    if(!token.length||![token isEqualToString:self.heatImageKey]||!self.heatImage){
        self.heatImage=CBDecodeHeat(encoded);
        self.heatImageKey=self.heatImage&&token.length?token:nil;
    }
    NSString *oldSource=self.state[@"scrubSource"],*newSource=obj[@"scrubSource"];
    if(([obj[@"scrubbing"] boolValue]||[obj[@"scrubSettling"] boolValue])&&![oldSource isEqual:newSource])NSLog(@"scrub source=%@ preview=%@ actual=%@",newSource,obj[@"scrubTime"],obj[@"time"]);
    BOOL redraw=![self.state isEqualToDictionary:obj]||self.dragging||self.pendingSeek;
    self.state=obj;self.received=now;if(oldHeat!=self.heatImage||![oldState[@"chapters"] isEqual:obj[@"chapters"]]||![oldState[@"duration"] isEqual:obj[@"duration"]])self.staticView.needsDisplay=YES;if(redraw)self.needsDisplay=YES;
}
- (NSSize)intrinsicContentSize { return NSMakeSize(555,30); }
- (BOOL)acceptsFirstResponder {return YES;}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {return YES;}
- (NSArray *)prepareGeometry {
    double w=self.bounds.size.width,d=[self.state[@"duration"] doubleValue],x=tb_axis_left(),span=tb_axis_span(w),y=11;
    NSArray *cs=self.state[@"chapters"];if(!cs.count)cs=@[@{@"start":@0,@"title":@""}];
    if(![self.geometryChapters isEqualToArray:cs]||self.geometryWidth!=w||self.geometryDuration!=d||!self.geometrySegments){
        NSMutableData *geometry=[NSMutableData dataWithLength:cs.count*sizeof(TBSegment)];
        TBSegment *segments=geometry.mutableBytes;NSBezierPath *mask=[NSBezierPath bezierPath],*track=[NSBezierPath bezierPath];
        for(NSUInteger i=0;i<cs.count;i++){
            double a=[cs[i][@"start"] doubleValue],b=i+1<cs.count?[cs[i+1][@"start"] doubleValue]:d;
            double prev=i>0?[cs[i-1][@"start"] doubleValue]:a,next=i+2<cs.count?[cs[i+2][@"start"] doubleValue]:d;
            TBSegment seg=tb_segment(x,span,d,a,b,prev,next);
            segments[i]=seg;
            if(seg.width>0){[mask appendBezierPathWithRect:NSMakeRect(seg.left,y+7,seg.width,11)];[track appendBezierPathWithRoundedRect:NSMakeRect(seg.left,y,seg.width,5) xRadius:2 yRadius:2];}
        }
        self.geometryChapters=cs;self.geometryWidth=w;self.geometryDuration=d;self.geometrySegments=geometry;self.geometryMask=mask;self.geometryTrack=track;
    }
    return cs;
}
- (void)drawStatic {
    [[NSColor blackColor] setFill];NSRectFill(self.bounds);
    double w=self.bounds.size.width,d=[self.state[@"duration"] doubleValue],x=tb_axis_left(),span=tb_axis_span(w),y=11;
    if(w<8||d<=0)return;
    [self prepareGeometry];
    if(self.heatImage){
        [NSGraphicsContext saveGraphicsState];
        [self.geometryMask addClip];
        [self.heatImage drawInRect:NSMakeRect(x,y+7,span,11) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        [NSGraphicsContext restoreGraphicsState];
    }
    [[NSColor colorWithWhite:.28 alpha:1] setFill];[self.geometryTrack fill];
}
- (void)drawDynamic {
    double w=self.bounds.size.width,d=[self.state[@"duration"] doubleValue];
    [[NSColor clearColor] setFill];NSRectFillUsingOperation(self.bounds,NSCompositingOperationCopy);
    static NSDictionary *white,*dim,*clock;static NSParagraphStyle *bottomStyle;static dispatch_once_t once;
    dispatch_once(&once,^{white=@{NSFontAttributeName:[NSFont systemFontOfSize:9 weight:NSFontWeightMedium],NSForegroundColorAttributeName:NSColor.whiteColor};dim=@{NSFontAttributeName:[NSFont systemFontOfSize:8],NSForegroundColorAttributeName:[NSColor colorWithWhite:.72 alpha:1]};clock=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:9 weight:NSFontWeightRegular],NSForegroundColorAttributeName:[NSColor colorWithWhite:.72 alpha:1]};NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];style.lineBreakMode=NSLineBreakByTruncatingTail;style.alignment=NSTextAlignmentCenter;bottomStyle=[style copy];});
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
    NSString *maxTimeLabel=[NSString stringWithFormat:@"%@ / %@",fmt(d),fmt(d)];
    CGFloat timeWidth=ceil([maxTimeLabel sizeWithAttributes:clock].width)+2;
    double frameNow=CACurrentMediaTime();
    NSArray *cs=[self prepareGeometry];
    const TBSegment *cachedSegments=self.geometrySegments.bytes;
    NSString *activeChapter=@""; CGFloat activeCenter=x+span*time/d; NSUInteger currentChapter=NSNotFound;
    id activeIndex=self.state[@"diagnostics"][@"activeIndex"];
    BOOL hasChapterIndex=[activeIndex isKindOfClass:NSNumber.class] && [self.state[@"chapters"] count]>0;
    for(NSUInteger i=0;i<cs.count;i++){
        NSDictionary *c=cs[i];double a=[c[@"start"] doubleValue],b=i+1<cs.count?[cs[i+1][@"start"] doubleValue]:d;
        TBSegment seg=cachedSegments[i];
        CGFloat left=seg.left;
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
        TBSegment seg=cachedSegments[i];
        CGFloat left=seg.left,width=seg.width;
        double alpha=tb_chapter_bottom_alpha(_chapterFade,(long)i);
        if(width<=8||alpha<=0)continue;
        NSString *title=[cs[i][@"title"] isKindOfClass:NSString.class]?cs[i][@"title"]:@"";
        if(_chapterFade.phase!=TB_CHAPTER_STABLE&&(long)i==_chapterFade.other.index)title=self.otherChapterTitle?:@"";
        NSMutableDictionary *attr=[dim mutableCopy];attr[NSParagraphStyleAttributeName]=bottomStyle;attr[NSForegroundColorAttributeName]=[NSColor colorWithWhite:.72 alpha:alpha];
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
    [self updateTimeFadeTimer:animating||warmup||chapterAnimating||self.dragging||(!paused&&!seeking&&rate!=0&&time<d)];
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
