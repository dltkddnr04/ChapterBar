#import <os/log.h>
#import "timeline.h"
#import <QuartzCore/QuartzCore.h>
#import <ImageIO/ImageIO.h>
#import <CoreText/CoreText.h>
#import "time_format.h"
static CGImageRef CBDecodeHeat(NSString *encoded){
    if(!encoded.length||encoded.length>2*1024*1024)return NULL;
    NSData *data=[[NSData alloc] initWithBase64EncodedString:encoded options:0];if(!data)return NULL;
    CGImageSourceRef source=CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL);if(!source)return NULL;
    NSDictionary *props=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source,0,NULL));
    NSUInteger w=[props[(__bridge NSString *)kCGImagePropertyPixelWidth] unsignedIntegerValue],h=[props[(__bridge NSString *)kCGImagePropertyPixelHeight] unsignedIntegerValue];
    CGImageRef image=NULL;
    if(CGImageSourceGetType(source)&&CFEqual(CGImageSourceGetType(source),CFSTR("public.png"))&&CGImageSourceGetCount(source)==1&&w>0&&w<=2400&&h>0&&h<=100){
        image=CGImageSourceCreateImageAtIndex(source,0,(__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageSourceShouldCacheImmediately:@YES});
    }
    CFRelease(source);return image;
}
NSArray *CBTimelineChapters(NSDictionary *state){
    NSArray *chapters=state[@"chapters"];
    if(chapters.count)return chapters;
    static NSArray *single;static dispatch_once_t once;
    dispatch_once(&once,^{single=@[@{@"start":@0,@"title":@""}];});
    return single;
}
static NSString *fmt(uint64_t seconds,uint64_t total){
    char buffer[CB_CLOCK_BUFFER];cb_clock_format(buffer,sizeof(buffer),seconds,total);
    return [NSString stringWithUTF8String:buffer];
}
// Literal periods keep the dots on the same baseline in Latin and CJK text.
static NSString *const CBTouchDots=@"...";
NSString *CBFitTitle(NSString *title,CGFloat width,NSDictionary *font){
    if([title sizeWithAttributes:font].width<=width)return title;
    if(!title.length||width<=0)return @"";
    NSUInteger lo=0,hi=title.length;
    while(lo<hi){
        NSUInteger mid=lo+(hi-lo)/2;
        NSRange cluster=[title rangeOfComposedCharacterSequenceAtIndex:mid];
        NSString *prefix=[title substringToIndex:NSMaxRange(cluster)];
        if([[prefix stringByAppendingString:CBTouchDots] sizeWithAttributes:font].width<=width)lo=NSMaxRange(cluster);
        else hi=cluster.location;
    }
    if(!lo){
        NSString *first=[title substringWithRange:[title rangeOfComposedCharacterSequenceAtIndex:0]];
        return [first sizeWithAttributes:font].width<=width?first:@"";
    }
    return [[title substringToIndex:lo] stringByAppendingString:CBTouchDots];
}
// Shared upper-row text treatment. Fade the text and its shadow together.
static void drawUpperLabel(NSString *label,NSRect rect,NSDictionary *attributes,CGFloat alpha){
    if(alpha<=0||NSWidth(rect)<=0)return;
    [NSGraphicsContext saveGraphicsState];
    CGContextRef context=NSGraphicsContext.currentContext.CGContext;
    static NSShadow *shadow;static dispatch_once_t once;
    dispatch_once(&once,^{
        shadow=[NSShadow new];
        shadow.shadowOffset=NSZeroSize;
        shadow.shadowBlurRadius=4.0;
        shadow.shadowColor=[NSColor colorWithWhite:0 alpha:.9];
    });
    [shadow set];
    CGContextSetAlpha(context,alpha);
    // Isolate only the label's drawing area. The shadow is applied to
    // the completed layer and may still extend outside this rect.
    CGContextBeginTransparencyLayerWithRect(context,NSInsetRect(rect,-1,-1),NULL);
    [label drawInRect:rect withAttributes:attributes];
    CGContextEndTransparencyLayer(context);
    [NSGraphicsContext restoreGraphicsState];
}
// Rasterize only fixed content, at the destination backing resolution.
// A missing or oversized bitmap falls back to the original vector drawing.
static NSBitmapImageRep *CBRenderStrip(NSSize size,CGFloat scale,void (^draw)(void)){
    NSInteger w=ceil(size.width*scale),h=ceil(size.height*scale);
    if(w<=0||w>16384||h<=0||h>256)return nil;
    NSBitmapImageRep *strip=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    if(!strip)return nil;
    strip.size=NSMakeSize(w/scale,h/scale);
    NSGraphicsContext *g=[NSGraphicsContext graphicsContextWithBitmapImageRep:strip];
    if(!g)return nil;
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext=g;
    CGContextClearRect(g.CGContext,(NSRect){NSZeroPoint,strip.size});
    draw();
    [NSGraphicsContext restoreGraphicsState];
    return strip;
}
@interface CBRenderPlane:NSView
@property(weak) Timeline *owner;
@property BOOL staticPlane;
@end
@implementation CBRenderPlane
- (BOOL)isOpaque{return self.staticPlane;}
- (NSView *)hitTest:(NSPoint)point{return nil;}
- (void)drawRect:(NSRect)dirty{if(self.staticPlane)[self.owner drawStatic];else [self.owner drawDynamic];}
- (void)scrollFrame:(CADisplayLink *)link API_AVAILABLE(macos(14.0)){
    // A display link retains its target. The plane only holds a weak owner.
    Timeline *view=self.owner;
    if(!view.window){[link invalidate];return;}
    view.needsDisplay=YES;
}
@end
// Only a small, display-only interface crosses the Swift/AppKit boundary.
@protocol CBReadingSurface
- (CGFloat)readingWidthForTotal:(NSString *)total;
- (CGFloat)readingInsetForRemaining:(BOOL)remaining;
- (void)updateReading:(NSString *)text elapsed:(NSInteger)seconds remaining:(BOOL)remaining animate:(BOOL)animate;
- (void)resetReading;
@end
// Keep the unchanging duration out of the dynamic track backing store.
@interface CBDurationView:NSView
@property(copy) NSString *text,*total;
@property(copy) NSDictionary *attributes;
@property NSSize textSize;
@end
@implementation CBDurationView
- (NSView *)hitTest:(NSPoint)point{return nil;}
- (void)drawRect:(NSRect)dirty {
    [self.text drawAtPoint:NSMakePoint(0,NSMidY(self.bounds)-self.textSize.height*.5)
            withAttributes:self.attributes];
}
@end
@interface Timeline ()
@property(strong) CADisplayLink *scrollLink API_AVAILABLE(macos(14.0));
@property(strong) NSBitmapImageRep *labelStrip,*suffixStrip;
@property(copy) NSString *suffixText;
@property NSRect suffixRect;
@property CGFloat suffixScale;
@property(strong) NSData *labelGeometry,*progressGeometry;
@property(strong) NSBitmapImageRep *wideHeatStrip;
@property(weak) NSImage *wideHeatSource;
@property(weak) NSBezierPath *wideHeatMask;
@property CGFloat wideHeatScale;
@property(strong) NSBitmapImageRep *playedStrip,*trackStrip;
@property CGFloat progressScale;
@property(strong) NSMutableIndexSet *emptyLabels;
@property long labelFirst,labelSecond;
@property(strong) CBDurationView *durationView;
@property(copy) NSString *cachedClock,*cachedTotal,*cachedReading;
@property uint64_t cachedElapsed,cachedDuration;
@property BOOL cachedRemaining;
@property(copy) NSString *sentReading;
@property NSInteger sentSeconds;
@property BOOL sentRemaining,sentAnimate;
@property NSRect sentRect;
@property CGFloat sentAlpha;
@property(strong) NSDictionary *sentAttributes;
@property(strong) NSView<CBReadingSurface> *readingSurface;
@property NSInteger readingSeconds;
@property BOOL readingCanRoll;
@property double clockFrom,clockStarted,clockPhase;
@property BOOL displayedRemaining;
@property uint64_t clockTotalSeconds;
@property(copy) NSString *clockTotalLabel;
@property CGFloat clockReservedWidth;
@property(strong) NSCache<NSString *,NSNumber *> *titleWidths,*bottomWidths,*firstGlyphWidths;
@property(strong) NSCache<NSString *,NSArray *> *bottomFits;
@property(strong) NSOperationQueue *heatDecodeQueue;
@property(copy) NSString *heatDecodeToken;
@property NSUInteger heatDecodeGeneration;
@property double heatDecodeRetryAt;
@property(strong) NSImage *heatPrevious;
@property(strong) NSTimer *heatFadeTimer;
@property double heatFadeStart;
@end
@implementation Timeline
- (void)selectRemainingTime:(BOOL)remaining {
    self.clockTracking=NO;
    if(self.remainingTime==remaining)return;
    self.remainingTime=remaining;
    self.needsDisplay=YES;
    if(self.clockChanged)self.clockChanged(remaining);
}
- (NSString *)clockAt:(double)time duration:(double)duration total:(NSString *)label {
    // A gesture owns the coordinate map, including its clock boundary.
    // Continue showing each new time, then apply only the latest format.
    BOOL remaining=_modeClockHeld&&_cachedClock?_displayedRemaining:_remainingTime;
    if(remaining!=_displayedRemaining){
        double now=CACurrentMediaTime();
        _clockFrom=_clockFading?cb_clock_phase(_clockFrom,_displayedRemaining,now-_clockStarted):(_displayedRemaining?1:-1);
        _clockStarted=now;
        _clockFading=(_renderedMode==CB_MODE_TIMELINE||!_readingSurface)&&_cachedClock&&self.window&&!self.reduceScrollMotion;
        _displayedRemaining=remaining;
    }
    double target=remaining?1:-1;
    self.clockPhase=self.clockFading?cb_clock_phase(self.clockFrom,remaining,CACurrentMediaTime()-self.clockStarted):target;
    if(self.clockPhase==target)self.clockFading=NO;
    BOOL shown=self.clockPhase>0;
    if(self.readingSurface && self.renderedMode!=CB_MODE_TIMELINE){
        self.readingSeconds=(NSInteger)cb_clock_seconds(time);
        self.readingCanRoll=!self.dragging&&!self.carouselScrubbing&&!self.pendingSeek&&
            ![self.state[@"scrubbing"] boolValue]&&![self.state[@"scrubSettling"] boolValue]&&
            ![self.state[@"seeking"] boolValue]&&!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    }
    uint64_t total=cb_clock_seconds(duration);
    uint64_t elapsed=cb_clock_seconds(time);
    if(!_cachedClock || elapsed!=_cachedElapsed || total!=_cachedDuration ||
       shown!=_cachedRemaining || ![_cachedTotal isEqualToString:label]){
        _cachedElapsed=elapsed;_cachedDuration=total;_cachedRemaining=shown;
        _cachedTotal=[label copy];
        _cachedReading=[NSString stringWithFormat:@"%@%@",shown?@"−":@"",fmt(cb_clock_reading(time,total,shown),total)];
        _cachedClock=[NSString stringWithFormat:@"%@ / %@",_cachedReading,label];
    }
    return _cachedClock;
}
static CGFloat CBLeadingInk(NSString *text,NSDictionary *attributes){
    NSAttributedString *s=[[NSAttributedString alloc] initWithString:text attributes:attributes];
    CTLineRef line=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)s);
    CGFloat left=CTLineGetBoundsWithOptions(line,kCTLineBoundsUseGlyphPathBounds).origin.x;
    CFRelease(line);
    return fmax(0,left);
}
- (CBClockWidths)clockWidthsForTotal:(NSString *)total attributes:(NSDictionary *)attributes {
    NSString *suffix=[@" / " stringByAppendingString:total];
    CGFloat tail=1+[suffix sizeWithAttributes:attributes].width;
    if(_readingSurface){
        // Match the whole-point divider in drawClockLabel:. Keep the host
        // still even as the adjacent track expands into the empty sign cell.
        CGFloat full=ceil(tail)+[_readingSurface readingWidthForTotal:total];
        return (CBClockWidths){ceil(full)+1,full-[_readingSurface readingInsetForRemaining:NO],
                                           full-[_readingSurface readingInsetForRemaining:YES]};
    }
    CGFloat full=tail+[[@"−" stringByAppendingString:total] sizeWithAttributes:attributes].width;
    CGFloat elapsed=tail+[total sizeWithAttributes:attributes].width;
    return (CBClockWidths){ceil(full)+1,elapsed-CBLeadingInk(@"0",attributes),full-CBLeadingInk(@"−",attributes)};
}
- (void)resetReadingSurface {
    if(self.readingSurface && !self.readingSurface.hidden){
        self.readingSurface.hidden=YES;
        self.durationView.hidden=YES;
        _sentReading=nil;
        [self.readingSurface resetReading];
    }
}
// The duration and its blurred shadow are stationary in Timeline. Preserve
// the fractional text origin even when the clock switches sides. During a
// fade, continue to composite at the exact requested opacity.
- (void)drawTimelineSuffix:(NSString *)suffix rect:(NSRect)rect attributes:(NSDictionary *)attr alpha:(CGFloat)alpha {
    CGFloat scale=CGContextConvertSizeToDeviceSpace(NSGraphicsContext.currentContext.CGContext,CGSizeMake(1,0)).width;
    if(alpha==1&&scale>=1&&scale<=4&&floor(scale)==scale){
        NSRect bounds=NSIntegralRect(NSInsetRect(rect,-10,-10));
        NSRect label=NSOffsetRect(rect,-NSMinX(bounds),-NSMinY(bounds));
        if(!_suffixStrip||_suffixScale!=scale||!NSEqualRects(label,_suffixRect)||![_suffixText isEqualToString:suffix]){
            _suffixStrip=CBRenderStrip(bounds.size,scale,^{drawUpperLabel(suffix,label,attr,1);});
            _suffixText=suffix;_suffixRect=label;_suffixScale=scale;
        }
        if([_suffixStrip drawInRect:bounds fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
                  fraction:1 respectFlipped:YES hints:nil])return;
    }
    drawUpperLabel(suffix,rect,attr,alpha);
}
- (void)drawClockLabel:(NSString *)label rect:(NSRect)rect attributes:(NSDictionary *)attributes alpha:(CGFloat)alpha upper:(BOOL)upper {
    if(alpha<=0||NSWidth(rect)<=0){[self resetReadingSurface];return;}
    if(!upper && _readingSurface && label==_cachedClock){
        NSView<CBReadingSurface> *surface=_readingSurface;
        CGFloat visibility=alpha*fabs(_clockPhase);
        BOOL animate=_readingCanRoll&&!surface.hidden&&!_clockFading&&visibility==1;
        BOOL remaining=_clockPhase>0;
        BOOL update=surface.hidden || _sentReading!=_cachedReading || _sentSeconds!=_readingSeconds ||
                    _sentRemaining!=remaining || _sentAnimate!=animate;
        if(!update && !_clockFading && _sentAlpha==alpha && NSEqualRects(_sentRect,rect) &&
           _sentAttributes==attributes)return;
        _sentAlpha=alpha;_sentRect=rect;_sentAttributes=attributes;
        CBDurationView *suffix=_durationView;
        if(![suffix.total isEqualToString:_cachedTotal] || suffix.attributes!=attributes){
            suffix.attributes=attributes;
            suffix.total=_cachedTotal;
            suffix.text=[@" / " stringByAppendingString:_cachedTotal];
            suffix.textSize=[suffix.text sizeWithAttributes:attributes];
            suffix.needsDisplay=YES;
        }
        // Keep the SwiftUI host on whole points, including the right edge.
        CGFloat divider=floor(NSMaxX(rect)-1-suffix.textSize.width);
        NSRect tail=NSMakeRect(divider,NSMinY(rect),suffix.textSize.width+1,NSHeight(rect));
        NSRect frame=NSMakeRect(NSMinX(rect),NSMinY(rect),fmax(0,divider-NSMinX(rect)),NSHeight(rect));
        if(!NSEqualRects(suffix.frame,tail))suffix.frame=tail;
        if(suffix.alphaValue!=alpha)suffix.alphaValue=alpha;
        if(suffix.hidden)suffix.hidden=NO;
        if(!NSEqualRects(surface.frame,frame))surface.frame=frame;
        if(surface.alphaValue!=visibility)surface.alphaValue=visibility;
        if(update){
            [surface updateReading:_cachedReading elapsed:_readingSeconds remaining:remaining animate:animate];
            _sentReading=_cachedReading;_sentSeconds=_readingSeconds;
            _sentRemaining=remaining;_sentAnimate=animate;
        }
        if(surface.hidden)surface.hidden=NO;
        return;
    }
    NSRange split=[label rangeOfString:@" / "];
    if(split.location==NSNotFound)return;
    NSString *suffix=[label substringFromIndex:split.location];
    NSString *reading=[label substringToIndex:split.location];
    NSSize size=[suffix sizeWithAttributes:attributes];
    CGFloat divider=NSMaxX(rect)-1-size.width;
    CGFloat y=upper?NSMinY(rect):NSMidY(rect)-size.height*.5;
    CGFloat left=divider-[reading sizeWithAttributes:attributes].width;
    CGFloat opacity=fabs(self.clockPhase);
    [NSGraphicsContext saveGraphicsState];
    if(upper){
        [self drawTimelineSuffix:suffix rect:NSMakeRect(divider,y,size.width+1,NSHeight(rect)) attributes:attributes alpha:alpha];
        drawUpperLabel(reading,NSMakeRect(left,y,divider-left+1,NSHeight(rect)),attributes,alpha*opacity);
    }else{
        NSRectClip(rect);
        CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
        CGContextSetAlpha(ctx,alpha);
        [suffix drawAtPoint:NSMakePoint(divider,y) withAttributes:attributes];
        [self resetReadingSurface];
        CGContextSetAlpha(ctx,alpha*opacity);
        [reading drawAtPoint:NSMakePoint(left,y) withAttributes:attributes];
    }
    [NSGraphicsContext restoreGraphicsState];
}
// The input surface has no drawRect: override. An empty implementation
// gives it a third backing image that AppKit updates on every invalidation.
- (void)setNeedsDisplay:(BOOL)flag{[super setNeedsDisplay:flag];if(flag)self.dynamicView.needsDisplay=YES;}
- (void)setFrameSize:(NSSize)size{
    if(!NSEqualSizes(size,self.frame.size)&&self.renderedMode!=CB_MODE_TIMELINE){
        if(self.clockTracking||self.dragging||self.carouselTracking||self.titleScroll.manual)[self cancelInput];
        self.modeTrackRect=NSZeroRect;self.carouselViewport=NSZeroRect;
    }
    [super setFrameSize:size];self.staticView.frame=self.bounds;self.dynamicView.frame=self.bounds;self.staticView.needsDisplay=YES;self.dynamicView.needsDisplay=YES;}
- (void)showMode:(CBDisplayMode)mode {
    if(self.renderedMode==mode)return;
    _wideHeatStrip=nil;
    if(mode==CB_MODE_TIMELINE)[self resetReadingSurface];
    [self stopTimeFadeTimer];self.renderedMode=mode;
    [self resetModeLayout];tb_time_fade_reset(&_timeFade);[self resetChapterFade];
    self.staticView.needsDisplay=YES;self.needsDisplay=YES;
}
// Fade labels at the two endpoints. Only the track moves in between.
- (double)modeLabelAlpha {
    if(!self.resizingTrack)return 1;
    double p=self.resizeProgress;
    return self.renderedMode==CB_MODE_TIMELINE?fmax(0,1-4*p):fmax(0,4*p-3);
}
- (void)applyResizeProgress:(double)p {
    self.resizingTrack=YES;self.resizeProgress=p;
    double u=tb_clamp((p-.25)*2,0,1);
    self.wideFraction=u*u*(3-2*u);
    [self showMode:p<=.25?CB_MODE_TIMELINE:CB_MODE_WIDE];
    self.needsDisplay=YES;
}
- (void)finishModeTransition {
    [self.modeTransitionTimer invalidate];self.modeTransitionTimer=nil;
    self.resizingTrack=NO;self.alphaValue=1;self.contentFade=0;
    [self showMode:_displayMode];self.needsDisplay=YES;
}
- (void)setDisplayMode:(CBDisplayMode)mode {
    mode=cb_display_mode(mode);if(_displayMode==mode)return;
    [self.carouselMeasurement cancel];self.carouselMeasurement=nil;
    [self cancelInput];_displayMode=mode;
    [self.modeTransitionTimer invalidate];self.modeTransitionTimer=nil;
    if(!self.window||[self.state[@"duration"] doubleValue]<=0||
       NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion){
        [self finishModeTransition];return;
    }
    // Keep the requested mode available to the menu while the old view fades.
    CBDisplayMode source=self.renderedMode;
    if(mode==CB_MODE_CAROUSEL&&source!=mode)[self prepareCarouselTitles];
    double initialAlpha=self.alphaValue;
    double initialFade=self.contentFade;
    BOOL sharedClock=!self.resizingTrack&&source!=CB_MODE_TIMELINE&&mode!=CB_MODE_TIMELINE;
    double startProgress=self.resizingTrack?self.resizeProgress:(source==CB_MODE_WIDE?1:0);
    BOOL resize=mode!=CB_MODE_CAROUSEL&&source!=CB_MODE_CAROUSEL;
    double endProgress=mode==CB_MODE_WIDE?1:0;
    double duration=resize?fmax(.01,.44*fabs(endProgress-startProgress)):.24;
    if(resize)[self applyResizeProgress:startProgress];
    double start=CACurrentMediaTime();
    __weak Timeline *weakSelf=self;
    self.modeTransitionTimer=[NSTimer timerWithTimeInterval:CB_ANIMATION_FRAME_INTERVAL repeats:YES block:^(NSTimer *timer){
        Timeline *view=weakSelf;
        if(!view||view.modeTransitionTimer!=timer){[timer invalidate];return;}
        double t=(CACurrentMediaTime()-start)/duration;
        if(!view.window||t>=1){[view finishModeTransition];return;}
        if(resize){
            [view applyResizeProgress:startProgress+(endProgress-startProgress)*t];
            view.alphaValue=initialAlpha+(1-initialAlpha)*t;
            view.contentFade=initialFade*(1-t);
        }else if(sharedClock){
            // Leave the common clock outside the fading content group.
            view.alphaValue=initialAlpha+(1-initialAlpha)*t;
            if(source==mode)view.contentFade=initialFade*(1-t);
            else if(t<.5)view.contentFade=initialFade+(1-initialFade)*2*t;
            else{
                [view showMode:mode];
                view.contentFade=2*(1-t);
            }
            view.needsDisplay=YES;
        }else if(source==mode){
            view.alphaValue=initialAlpha+(1-initialAlpha)*t;
        }else if(t<.5){
            view.alphaValue=initialAlpha*(1-2*t);
        }else{
            view.resizingTrack=NO;view.contentFade=0;
            [view showMode:mode];
            view.alphaValue=2*t-1;
        }
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.modeTransitionTimer forMode:NSRunLoopCommonModes];
}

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
- (void)resetChapterFade {tb_chapter_reset(&_chapterFade);self.shownChapterTitle=nil;self.otherChapterTitle=nil;}
- (void)stopTimeFadeTimer {
    if(@available(macOS 14.0,*)){[self.scrollLink invalidate];self.scrollLink=nil;}
    [self.timeFadeTimer invalidate];self.timeFadeTimer=nil;
    [self.modeWakeTimer invalidate];self.modeWakeTimer=nil;self.modeScheduledWakeAt=0;
}
- (void)updateTimeFadeTimer:(BOOL)needed {
    if(!self.window){[self stopTimeFadeTimer];return;}
    if(@available(macOS 14.0,*)){
        if(needed&&(self.carouselPan.running||self.titleScroll.pan.running)){
            if(self.scrollLink)return;
            // A remote Touch Bar view need not be on a display. Use a
            // screen clock for coasting only, capped at the bar's cadence.
            NSScreen *screen=self.window.screen?:NSScreen.mainScreen;
            if(screen.maximumFramesPerSecond>=60){
                self.scrollLink=[screen displayLinkWithTarget:self.dynamicView selector:@selector(scrollFrame:)];
                if(self.scrollLink){
                    [self.timeFadeTimer invalidate];self.timeFadeTimer=nil;
                    self.scrollLink.preferredFrameRateRange=CAFrameRateRangeMake(60,60,60);
                    [self.scrollLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
                    return;
                }
            }
        }else if(self.scrollLink){
            [self.scrollLink invalidate];self.scrollLink=nil;
        }
    }
    if(!needed){[self.timeFadeTimer invalidate];self.timeFadeTimer=nil;return;}
    if(self.timeFadeTimer)return;
    __weak Timeline *weakSelf=self;
    self.timeFadeTimer=[NSTimer timerWithTimeInterval:CB_ANIMATION_FRAME_INTERVAL repeats:YES block:^(NSTimer *timer){
        Timeline *view=weakSelf;if(!view||!view.window){[timer invalidate];if(view.timeFadeTimer==timer)view.timeFadeTimer=nil;return;}view.needsDisplay=YES;
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.timeFadeTimer forMode:NSRunLoopCommonModes];
}
- (void)scheduleFrameAt:(double)now continuous:(BOOL)continuous time:(double)t pointsPerSecond:(double)speed chapterEnd:(double)end {
    self.modeNextFrameTime=0;
    if(!continuous&&speed>0){
        double rate=[self.state[@"rate"] doubleValue];
        double delay=cb_playback_delay(t,rate,speed,end);
        // A moving Timeline title must notice a collision early enough to
        // finish fading the clock before their bounds meet.
        if(self.renderedMode==CB_MODE_TIMELINE)
            delay=fmin(delay,CB_CLOCK_PREFLIGHT_SECONDS-CB_FADE_OUT_SECONDS-CB_ANIMATION_FRAME_INTERVAL);
        if(delay<=CB_ANIMATION_FRAME_INTERVAL)continuous=YES;
        else {
            self.modeFrameTime=t;
            self.modeNextFrameTime=fmin(t+delay*rate,fmin(floor(t)+1,end));
            if(self.modeWakeAt<=0||now+delay<self.modeWakeAt)self.modeWakeAt=now+delay;
        }
    }
    [self updateTimeFadeTimer:continuous];
    BOOL needsWake=!continuous&&self.window&&self.modeWakeAt>now;
    if(self.modeWakeTimer&&(!needsWake||fabs(self.modeScheduledWakeAt-self.modeWakeAt)>.001)){
        [self.modeWakeTimer invalidate];self.modeWakeTimer=nil;self.modeScheduledWakeAt=0;
    }
    if(needsWake&&!self.modeWakeTimer){
        self.modeScheduledWakeAt=self.modeWakeAt;
        __weak Timeline *weakSelf=self;
        self.modeWakeTimer=[NSTimer timerWithTimeInterval:fmax(.001,self.modeWakeAt-CACurrentMediaTime()) repeats:NO block:^(NSTimer *timer){
            Timeline *view=weakSelf;if(view.modeWakeTimer!=timer)return;view.modeWakeTimer=nil;view.modeScheduledWakeAt=0;view.needsDisplay=YES;
        }];
        [[NSRunLoop mainRunLoop] addTimer:self.modeWakeTimer forMode:NSRunLoopCommonModes];
    }
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self resetReadingSurface];
    if(@available(macOS 14.0,*)){
        if(self.window&&!self.readingSurface&&![NSProcessInfo.processInfo.arguments containsObject:@"--legacy-clock"]){
            Class cls=NSClassFromString(@"CBClockView");
            NSView<CBReadingSurface> *view=[[cls alloc] initWithFrame:self.bounds];
            if(view){
                view.hidden=YES;
                self.readingSurface=view;
                [self addSubview:view];
                _durationView=[[CBDurationView alloc] initWithFrame:NSZeroRect];
                _durationView.hidden=YES;_durationView.wantsLayer=YES;
                [self addSubview:_durationView];
            }
        }
    }
    self.clockFading=NO;self.clockTracking=NO;[self finishModeTransition];if(self.dragging||self.carouselTracking||self.carouselScrubbing)[self cancelInput];[self stopTimeFadeTimer];[self resetModeLayout];tb_time_fade_reset(&_timeFade);[self resetChapterFade];self.staticView.needsDisplay=YES;self.needsDisplay=YES;
}
- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    // Bitmap cells and optical insets are rounded on the destination grid.
    self.modeClockTotal=nil;
    self.needsDisplay=YES;
}
- (BOOL)pendingSeek{return cb_seek_pending(self.seekState);}
- (void)finishSeek:(CBSeekState)result {BOOL wasPending=self.pendingSeek;self.seekState=result;self.pendingVideoID=nil;if(wasPending)self.needsDisplay=YES;}
- (void)clearPending {[self finishSeek:CB_SEEK_CANCELLED];}
- (void)clearState {
    [self resetReadingSurface];
    self.clockFading=NO;
    [self finishModeTransition];
    self.browserScrubBlend=(TBScrubBlend){0};
    self.heatDecodeGeneration++;[self.heatDecodeQueue cancelAllOperations];
    self.heatDecodeToken=nil;self.heatDecodeRetryAt=0;
    [self stopHeatFade];
    [self cancelInput];[self clearPending];[self stopTimeFadeTimer];[self resetModeLayout];
    tb_time_fade_reset(&_timeFade);[self resetChapterFade];
    _labelGeometry=nil;_labelStrip=nil;_emptyLabels=nil;
    _suffixStrip=nil;_suffixText=nil;
    _progressGeometry=nil;_playedStrip=nil;_trackStrip=nil;_wideHeatStrip=nil;
    [self.carouselMeasurement cancel];self.carouselMeasurement=nil;
    self.carouselTitleSizes=nil;self.measuredChapters=nil;
    self.clockTotalLabel=nil;self.clockReservedWidth=0;
    _cachedClock=nil;_cachedReading=nil;_cachedTotal=nil;
    [self.titleWidths removeAllObjects];[self.bottomWidths removeAllObjects];
    [self.firstGlyphWidths removeAllObjects];[self.bottomFits removeAllObjects];
    self.state=nil;self.heatImage=nil;self.heatImageKey=nil;self.geometrySegments=nil;self.geometryMask=nil;self.geometryTrack=nil;self.geometryChapters=nil;self.received=0;self.staticView.needsDisplay=YES;self.needsDisplay=YES;
}
// Polling and painting have separate cadences. A newer media sample within the
// current frame still updates the extrapolation anchor, but must not restart
// the paint timer. The periodic full scan carries additional diagnostics,
// which are retained for the controller but do not affect the picture.
static BOOL CBFieldEqual(NSDictionary *a,NSDictionary *b,NSString *key){
    id value=a[key],other=b[key];
    return value==other||[value isEqual:other];
}
- (BOOL)canReusePlaybackFrame:(NSDictionary *)sample {
    NSDictionary *previous=self.state;
    if(!previous||previous[@"chapters"]!=sample[@"chapters"])return NO;
    BOOL sameTime=CBFieldEqual(previous,sample,@"time");
    if(!sameTime&&!self.dragging&&!self.pendingSeek&&![sample[@"scrubbing"] boolValue]){
        if(!self.modeWakeTimer.isValid||self.modeNextFrameTime<=0)return NO;
        double t=[sample[@"time"] doubleValue];
        if(t<self.modeFrameTime||t>=self.modeNextFrameTime)return NO;
    }
    static NSArray *fields;static dispatch_once_t once;
    dispatch_once(&once,^{
        fields=@[@"duration",@"rate",@"paused",@"advancing",@"seeking",@"scrubbing",
                 @"scrubSettling",@"scrubTime",@"presentationRevision",@"fullscreenTarget"];
    });
    for(NSString *key in fields)if(!CBFieldEqual(previous,sample,key))return NO;
    NSDictionary *before=previous[@"diagnostics"],*after=sample[@"diagnostics"];
    return CBFieldEqual(before,after,@"activeIndex")&&CBFieldEqual(before,after,@"activeTitle");
}
- (void)invalidateHeatLayer {
    if(!self.heatImage||_wideHeatSource!=self.heatImage)_wideHeatStrip=nil;
    if(self.renderedMode==CB_MODE_TIMELINE)self.staticView.needsDisplay=YES;
    else if(self.renderedMode==CB_MODE_WIDE)self.needsDisplay=YES;
}
- (void)acceptState:(NSDictionary *)obj {
    double now=CACurrentMediaTime();
    NSDictionary *oldState=self.state;NSImage *oldHeat=self.heatImage;
    BOOL same=[oldState[@"id"] isEqual:obj[@"id"]]&&[oldState[@"documentToken"] isEqual:obj[@"documentToken"]];
    BOOL contact=self.dragging||self.carouselTracking;
    BOOL browserActive=[obj[@"scrubbing"] boolValue];
    BOOL durationChanged=![oldState[@"duration"] isEqual:obj[@"duration"]];
    // Reconcile a full reply once. All geometry caches can then compare
    // immutable array identities, even during a long carousel coast.
    NSArray *chapters=obj[@"chapters"],*previous=oldState[@"chapters"];
    if(chapters!=previous){
        NSArray *snapshot=(same&&[previous isEqualToArray:chapters])?previous:[chapters copy];
        if(snapshot!=chapters){
            NSMutableDictionary *canonical=[obj mutableCopy];
            canonical[@"chapters"]=snapshot;
            obj=canonical;
        }
    }
    if(!same){[self clearState];}
    else if(contact&&durationChanged){
        NSLog(@"input cancel: media duration changed");[self cancelInput];[self resetModeLayout];
    }else if(contact&&!browserActive&&previous!=obj[@"chapters"]){
        // YouTube may temporarily rebuild or hide chapter geometry while
        // scrubbing. Keep the gesture's verified chapter snapshot and token
        // together; a subsequent poll after release fetches fresh metadata.
        NSMutableDictionary *stable=[obj mutableCopy];
        stable[@"chapters"]=oldState[@"chapters"]?:@[];
        if(oldState[@"metadataToken"])stable[@"metadataToken"]=oldState[@"metadataToken"];
        else [stable removeObjectForKey:@"metadataToken"];
        obj=stable;
    }else if(!contact&&[oldState[@"chapters"] count]!=[obj[@"chapters"] count]){
        // The geometry cache rebuilds on demand. Keep the alternate mode's
        // animation and browse position rather than simulating a new video.
        [self resetChapterFade];
    }
    if(browserActive){
        if(self.dragging||self.carouselTracking)NSLog(@"input cancel: trusted browser scrub");
        if(![oldState[@"scrubbing"] boolValue]||contact||self.scrubGesture)[self cancelInput];
        if(self.pendingSeek)[self clearPending];
    }else if([obj[@"scrubSettling"] boolValue]&&(self.dragging||self.carouselTracking||self.pendingSeek)){
        // Old browser release settling cannot take ownership of a newer
        // local contact or its committed seek.
        NSMutableDictionary *local=[obj mutableCopy];local[@"scrubSettling"]=@NO;obj=local;
    }
    if(self.pendingSeek){
        if(![self.pendingVideoID isEqualToString:obj[@"id"]]){[self clearPending];}
        else if(now>self.pendingDeadline){os_log(OS_LOG_DEFAULT,"seek confirmation expired target=%.3f actual=%.3f seeking=%d phase=%d",self.pendingTime,[obj[@"time"] doubleValue],[obj[@"seeking"] boolValue],(int)self.seekState);[self finishSeek:CB_SEEK_TIMEOUT];}
        else if(self.seekState==CB_SEEK_DELIVERED&&![obj[@"seeking"] boolValue]&&tb_seek_confirmed([obj[@"time"] doubleValue],self.pendingTime,now-self.pendingSince,[obj[@"rate"] doubleValue],[obj[@"paused"] boolValue])){NSLog(@"seek confirmed");[self finishSeek:CB_SEEK_CONFIRMED];}
    }
    // Resample only while the genuine browser gesture is held. A release,
    // cancel, revision or document change immediately returns to authoritative
    // settling/media time; the visual filter never feeds a command.
    if(browserActive){
        TBScrubBlend blend=self.browserScrubBlend;
        if(!same||durationChanged||![oldState[@"presentationRevision"] isEqual:obj[@"presentationRevision"]])
            blend=(TBScrubBlend){0};
        double previous=blend.lastSample;
        BOOL hadSample=blend.valid;
        tb_scrub_blend_sample(&blend,[obj[@"scrubTime"] doubleValue],now);
        self.browserScrubBlend=blend;
        if(hadSample&&[NSProcessInfo.processInfo.arguments containsObject:@"--verbose"])
            os_log(OS_LOG_DEFAULT,"scrub sample interval=%.1fms blend=%.1fms target=%.3f",1000*(now-previous),1000*blend.duration,blend.to);
    }else self.browserScrubBlend=(TBScrubBlend){0};
    NSString *token=[obj[@"heatToken"] isKindOfClass:NSString.class]?obj[@"heatToken"]:@"";
    NSString *encoded=[obj[@"heatImage"] isKindOfClass:NSString.class]?obj[@"heatImage"]:nil;
    // Decode off the presentation critical path. Only a matching document,
    // video and raster token may commit its result.
    if(!token.length||![token isEqualToString:self.heatImageKey]||!self.heatImage){
        // Keep the verified fallback visible while its replacement decodes.
        BOOL upgrade=same&&fabs([oldState[@"duration"] doubleValue]-[obj[@"duration"] doubleValue])<=.01&&
            token.length&&[obj[@"heatSource"] isEqual:@"player-svg-raster"]&&
            ([oldState[@"heatSource"] isEqual:@"server-markers"]||
             ([oldState[@"heatSource"] isEqual:@"player-svg-partial"]&&[oldState[@"chapters"] isEqual:obj[@"chapters"]])||
             ([self.heatDecodeToken isEqual:token]&&self.heatImage));
        if(!upgrade){[self stopHeatFade];self.heatImage=nil;self.heatImageKey=nil;}
        if((self.heatDecodeToken||token.length)&&![token isEqualToString:self.heatDecodeToken]){
            self.heatDecodeGeneration++;[self.heatDecodeQueue cancelAllOperations];
            self.heatDecodeToken=nil;self.heatDecodeRetryAt=0;
        }
        if(token.length&&encoded.length&&(!self.heatDecodeToken||
            (self.heatDecodeRetryAt>0&&now>=self.heatDecodeRetryAt))){
            if(!self.heatDecodeQueue){
                self.heatDecodeQueue=[NSOperationQueue new];
                self.heatDecodeQueue.maxConcurrentOperationCount=1;
                self.heatDecodeQueue.qualityOfService=NSQualityOfServiceUtility;
            }
            [self.heatDecodeQueue cancelAllOperations];
            NSUInteger generation=++self.heatDecodeGeneration;
            self.heatDecodeToken=token;self.heatDecodeRetryAt=0;
            NSString *document=[obj[@"documentToken"] copy],*video=[obj[@"id"] copy];
            __weak Timeline *weakSelf=self;
            [self.heatDecodeQueue addOperationWithBlock:^{@autoreleasepool{
                CGImageRef raster=CBDecodeHeat(encoded);
                dispatch_async(dispatch_get_main_queue(),^{
                    Timeline *view=weakSelf;
                    if(view&&generation==view.heatDecodeGeneration&&
                        [view.state[@"documentToken"] isEqual:document]&&[view.state[@"id"] isEqual:video]&&
                        [view.state[@"heatToken"] isEqual:token]){
                        if(raster){
                            NSImage *prior=view.heatImage;
                            view.heatImage=[[NSImage alloc] initWithCGImage:raster size:NSMakeSize(CGImageGetWidth(raster),CGImageGetHeight(raster))];
                            view.heatImageKey=token;
                            if(prior)[view startHeatFade:prior];
                            [view invalidateHeatLayer];
                        }else view.heatDecodeRetryAt=CACurrentMediaTime()+2;
                    }
                    if(raster)CGImageRelease(raster);
                });
            }}];
        }
    }
    NSString *oldSource=self.state[@"scrubSource"],*newSource=obj[@"scrubSource"];
    if(([obj[@"scrubbing"] boolValue]||[obj[@"scrubSettling"] boolValue])&&![oldSource isEqual:newSource]&&[NSProcessInfo.processInfo.arguments containsObject:@"--verbose"])NSLog(@"scrub source=%@ preview=%@ actual=%@",newSource,obj[@"scrubTime"],obj[@"time"]);
    // The decoder owns the encoded bytes for the lifetime of its job.
    // Do not pin a second in-flight raster in the last playback sample.
    if(encoded.length){
        NSMutableDictionary *compact=[obj mutableCopy];[compact removeObjectForKey:@"heatImage"];obj=compact;
    }
    BOOL redraw=![self canReusePlaybackFrame:obj];
    self.state=obj;self.received=now;
    if(self.renderedMode==CB_MODE_TIMELINE&&(previous!=obj[@"chapters"]||durationChanged))self.staticView.needsDisplay=YES;
    if(oldHeat!=self.heatImage)[self invalidateHeatLayer];
    if(redraw)self.needsDisplay=YES;
}
- (NSSize)intrinsicContentSize { return NSMakeSize(555,30); }
- (void)setDragging:(BOOL)dragging {
    if(_dragging==dragging)return;
    _dragging=dragging;
    if(self.draggingChanged)self.draggingChanged();
}
- (BOOL)acceptsFirstResponder {return YES;}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {return YES;}
NSData *CBTrackSegments(NSArray *chapters,double x,double span,double duration,NSBezierPath *bars){
    NSUInteger count=chapters.count;
    NSMutableData *data=[NSMutableData dataWithLength:count*sizeof(TBSegment)];
    TBSegment *segments=data.mutableBytes;
    double a=[chapters.firstObject[@"start"] doubleValue],prev=a;
    double b=count>1?[chapters[1][@"start"] doubleValue]:duration;
    for(NSUInteger i=0;i<count;i++){
        double next=i+2<count?[chapters[i+2][@"start"] doubleValue]:duration;
        TBSegment seg=tb_segment(x,span,duration,a,b,prev,next);
        segments[i]=seg;
        if(bars&&seg.width>0)[bars appendBezierPathWithRoundedRect:NSMakeRect(seg.left,11,seg.width,5) xRadius:2 yRadius:2];
        prev=a;a=b;b=next;
    }
    return data;
}
enum { CBPathBatchSize=32 };
static NSBezierPath *CBHeatMask(NSData *geometry){
    const TBSegment *segments=geometry.bytes;
    NSBezierPath *mask=[NSBezierPath bezierPath];
    for(NSUInteger i=0;i<geometry.length/sizeof(TBSegment);i++){
        TBSegment seg=segments[i];
        if(seg.width>0)[mask appendBezierPathWithRect:NSMakeRect(seg.left,18,seg.width,11)];
    }
    return mask;
}
- (NSArray *)prepareGeometry {
    double w=self.bounds.size.width,d=[self.state[@"duration"] doubleValue];
    NSArray *cs=CBTimelineChapters(self.state);
    if(self.geometryChapters!=cs||self.geometryWidth!=w||self.geometryDuration!=d||!self.geometrySegments){
        self.geometryTrack=cs.count<=CBPathBatchSize?[NSBezierPath bezierPath]:nil;
        self.geometrySegments=CBTrackSegments(cs,tb_axis_left(),tb_axis_span(w),d,self.geometryTrack);
        self.geometryChapters=cs;self.geometryWidth=w;self.geometryDuration=d;self.geometryMask=nil;
    }
    return cs;
}
- (void)stopHeatFade {
    [self.heatFadeTimer invalidate];self.heatFadeTimer=nil;self.heatPrevious=nil;
}
- (void)startHeatFade:(NSImage *)prior {
    [self stopHeatFade];
    if(!self.window||self.renderedMode==CB_MODE_CAROUSEL)return;
    self.heatPrevious=prior;self.heatFadeStart=CACurrentMediaTime();
    __weak Timeline *weakSelf=self;
    self.heatFadeTimer=[NSTimer timerWithTimeInterval:CB_ANIMATION_FRAME_INTERVAL repeats:YES block:^(NSTimer *timer){
        Timeline *view=weakSelf;
        if(!view||view.heatFadeTimer!=timer){[timer invalidate];return;}
        if(!view.window||view.renderedMode==CB_MODE_CAROUSEL||CACurrentMediaTime()-view.heatFadeStart>=CB_FADE_IN_SECONDS)[view stopHeatFade];
        [view invalidateHeatLayer];
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.heatFadeTimer forMode:NSRunLoopCommonModes];
}
- (void)drawHeatInRect:(NSRect)rect {
    CGFloat t=self.heatPrevious?MIN(1,MAX(0,(CACurrentMediaTime()-self.heatFadeStart)/CB_FADE_IN_SECONDS)):1;
    if(self.heatPrevious)[self.heatPrevious drawInRect:rect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1-t respectFlipped:YES hints:nil];
    [self.heatImage drawInRect:rect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:t respectFlipped:YES hints:nil];
}
// On Wide the heat map shares the live plane with the playhead. Keep one
// clipped strip at backing resolution while the image and layout are still.
// During crossfades and track motion the original two-image draw stays live.
- (void)drawWideHeatInRect:(NSRect)rect moving:(BOOL)moving {
    if(!self.wideGeometryMask)self.wideGeometryMask=CBHeatMask(self.wideGeometrySegments);
    CGFloat scale=CGContextConvertSizeToDeviceSpace(NSGraphicsContext.currentContext.CGContext,CGSizeMake(1,0)).width;
    if(!moving&&!self.heatPrevious&&scale>=1&&scale<=4&&floor(scale)==scale){
        if(!_wideHeatStrip||_wideHeatSource!=self.heatImage||_wideHeatMask!=self.wideGeometryMask||_wideHeatScale!=scale){
            _wideHeatStrip=CBRenderStrip(NSMakeSize(NSWidth(self.bounds),NSHeight(rect)),scale,^{
                CGContextTranslateCTM(NSGraphicsContext.currentContext.CGContext,0,-NSMinY(rect));
                [self.wideGeometryMask addClip];
                [self drawHeatInRect:rect];
            });
            _wideHeatSource=self.heatImage;_wideHeatMask=self.wideGeometryMask;_wideHeatScale=scale;
        }
        if(_wideHeatStrip){
            NSRect dest=NSMakeRect(0,NSMinY(rect),_wideHeatStrip.size.width,_wideHeatStrip.size.height);
            if([_wideHeatStrip drawInRect:dest fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
                              fraction:1 respectFlipped:YES hints:nil])return;
        }
    }
    [NSGraphicsContext saveGraphicsState];[self.wideGeometryMask addClip];
    [self drawHeatInRect:rect];
    [NSGraphicsContext restoreGraphicsState];
}
// Core Graphics spends most of its time sorting edges when a single
// antialiased path contains hundreds of rounded subpaths. Split the band on
// device-pixel boundaries. Include a straddling segment on both sides of a
// cut so subpixel gaps retain the same coverage as one continuous path.
static void CBPaintBand(const TBSegment *segments,NSUInteger count,NSUInteger first,CGFloat y,CGFloat scale,double limit,BOOL separate){
    if(first>=count)return;
    if(separate){
        for(NSUInteger i=first;i<count&&segments[i].left<limit;i++){
            double w=tb_segment_fill(segments[i],limit);
            if(w>0)[[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(segments[i].left,y,w,5) xRadius:2 yRadius:2] fill];
        }
        return;
    }
    double start=0,end=segments[count-1].left+segments[count-1].width;
    while(first<count&&segments[first].left<limit){
        double stop=first+CBPathBatchSize<count?floor(segments[first+CBPathBatchSize].left*scale)/scale:ceil(end*scale)/scale;
        stop=fmax(stop,start+1/scale);
        NSBezierPath *path=[NSBezierPath bezierPath];
        NSUInteger i=first;
        for(;i<count&&segments[i].left<stop&&segments[i].left<limit;i++){
            double w=tb_segment_fill(segments[i],limit);
            if(w>0)[path appendBezierPathWithRoundedRect:NSMakeRect(segments[i].left,y,w,5) xRadius:2 yRadius:2];
        }
        [NSGraphicsContext saveGraphicsState];
        NSRectClip(NSMakeRect(start,y,stop-start,5));[path fill];
        [NSGraphicsContext restoreGraphicsState];
        if(stop>=limit||stop>=end)break;
        first=i;
        if(i&&segments[i-1].left+segments[i-1].width>stop)first--;
        start=stop;
    }
}
- (NSBitmapImageRep *)progressStrip:(NSData *)geometry scale:(CGFloat)scale background:(BOOL)background {
    BOOL wide=!background&&self.renderedMode==CB_MODE_WIDE;
    if(wide&&!_trackStrip)return nil;
    BOOL separate=!background&&self.renderedMode==CB_MODE_TIMELINE;
    return CBRenderStrip(NSMakeSize(NSWidth(self.bounds),5),scale,^{
        // Wide shares one plane. Precompose both fills in their original
        // order before copying the fully played columns over the background.
        if(wide)[self.trackStrip drawInRect:(NSRect){NSZeroPoint,self.trackStrip.size}];
        [[NSColor colorWithWhite:background?.28:.88 alpha:1] setFill];
        CBPaintBand(geometry.bytes,geometry.length/sizeof(TBSegment),0,0,scale,INFINITY,separate);
    });
}
- (void)drawProgress:(NSData *)geometry at:(CGFloat)playhead transient:(BOOL)transient {
    const TBSegment *segments=geometry.bytes;
    NSUInteger count=geometry.length/sizeof(TBSegment);
    BOOL background=isinf(playhead),separate=!background&&self.renderedMode==CB_MODE_TIMELINE;
    CGFloat scale=CGContextConvertSizeToDeviceSpace(NSGraphicsContext.currentContext.CGContext,CGSizeMake(1,0)).width;
    // A moving edge invalidates both strips next frame. Paint just the
    // played prefix, without rasterizing the entire second strip.
    if(transient||!(scale>=1&&scale<=4&&floor(scale)==scale)){
        [[NSColor colorWithWhite:background?.28:.88 alpha:1] setFill];
        CBPaintBand(segments,count,0,11,fmax(1,scale),playhead,separate);
        return;
    }
    if(_progressGeometry!=geometry||_progressScale!=scale){
        _progressGeometry=geometry;_progressScale=scale;
        _playedStrip=nil;_trackStrip=nil;
    }
    NSBitmapImageRep *strip=background?_trackStrip:_playedStrip;
    if(!strip){
        strip=[self progressStrip:geometry scale:scale background:background];
        if(background)_trackStrip=strip;else _playedStrip=strip;
    }
    if(!strip){
        [[NSColor colorWithWhite:background?.28:.88 alpha:1] setFill];
        CBPaintBand(segments,count,0,11,scale,playhead,separate);
        return;
    }
    NSRect dest=NSMakeRect(0,11,strip.size.width,5);
    if(background){[strip drawInRect:dest fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];return;}
    // Only the segment beneath the playhead is partial. Repaint its first
    // device column with any preceding subpixel segments sharing that column.
    NSUInteger lo=0,hi=count;
    while(lo<hi){
        NSUInteger m=lo+(hi-lo)/2;
        if(segments[m].left+segments[m].width<=playhead)lo=m+1;else hi=m;
    }
    if(lo==count){[strip drawInRect:dest];return;}
    double cut=floor(segments[lo].left*scale)/scale;
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(NSMakeRect(0,11,cut,5));[strip drawInRect:dest];
    [NSGraphicsContext restoreGraphicsState];
    while(lo&&segments[lo-1].left+segments[lo-1].width>cut)lo--;
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(NSMakeRect(cut,11,NSWidth(dest)-cut,5));
    [[NSColor colorWithWhite:.88 alpha:1] setFill];
    CBPaintBand(segments,count,lo,11,scale,playhead,separate);
    [NSGraphicsContext restoreGraphicsState];
}
- (void)drawStatic {
    [[NSColor blackColor] setFill];NSRectFill(self.bounds);
    if(self.renderedMode!=CB_MODE_TIMELINE)return;
    double w=self.bounds.size.width,d=[self.state[@"duration"] doubleValue],x=tb_axis_left(),span=tb_axis_span(w),y=11;
    if(w<8||d<=0)return;
    [self prepareGeometry];
    if(self.heatImage){
        [NSGraphicsContext saveGraphicsState];
        if(!self.geometryMask)self.geometryMask=CBHeatMask(self.geometrySegments);
        [self.geometryMask addClip];
        [self drawHeatInRect:NSMakeRect(x,y+7,span,11)];
        [NSGraphicsContext restoreGraphicsState];
    }
    if(!self.geometryTrack)[self drawProgress:self.geometrySegments at:INFINITY transient:self.resizingTrack];
    else {[[NSColor colorWithWhite:.28 alpha:1] setFill];[self.geometryTrack fill];}
}
- (CGFloat)cachedTitleWidth:(NSString *)title attributes:(NSDictionary *)attributes {
    if(!title.length)return 0;
    if(!self.titleWidths){self.titleWidths=[NSCache new];self.titleWidths.countLimit=256;}
    NSNumber *cached=[self.titleWidths objectForKey:title];if(cached)return cached.doubleValue;
    CGFloat width=ceil([title sizeWithAttributes:attributes].width)+2;
    [self.titleWidths setObject:@(width) forKey:title];return width;
}
- (double)displayTimeAt:(double)now {
    double d=[self.state[@"duration"] doubleValue];
    BOOL external=[self.state[@"scrubbing"] boolValue]||[self.state[@"scrubSettling"] boolValue];
    BOOL paused=[self.state[@"paused"] boolValue],seeking=[self.state[@"seeking"] boolValue]||external||(self.state[@"advancing"]&&![self.state[@"advancing"] boolValue]);
    double elapsed=now-self.received;if(self.state[@"advancing"])elapsed=fmin(elapsed,.25);
    TBScrubBlend blend=self.browserScrubBlend;
    double externalTime=[self.state[@"scrubbing"] boolValue]&&blend.valid?tb_scrub_blend_value(blend,now):[self.state[@"scrubTime"] isKindOfClass:NSNumber.class]?[self.state[@"scrubTime"] doubleValue]:0;
    return tb_clamp(external?externalTime:self.dragging?self.dragTime:self.pendingSeek?self.pendingTime:tb_display_time([self.state[@"time"] doubleValue],d,[self.state[@"rate"] doubleValue],elapsed,paused,seeking),0,d);
}
// Static labels share one 10 pt row at the destination resolution. The
// geometry is immutable and replaced when titles, bounds or duration change.
// In Timeline, the two labels exchanging roles still animate independently.
- (BOOL)drawLabelStrip:(NSArray *)chapters geometry:(NSData *)geometry excluding:(long)first and:(long)second {
    CGFloat scale=CGContextConvertSizeToDeviceSpace(NSGraphicsContext.currentContext.CGContext,CGSizeMake(1,0)).width;
    if(!(scale>0&&scale<=4)||chapters.count<2)return NO;
    NSInteger w=ceil(NSWidth(self.bounds)*scale),h=ceil(10*scale);
    if(w<=0||w>16384)return NO;
    // In dense tracks most segments cannot fit even one glyph. Switching
    // between those chapters must not rebuild the entire bottom row.
    if(_labelGeometry!=geometry)_emptyLabels=[NSMutableIndexSet indexSet];
    if(first>=0&&[_emptyLabels containsIndex:first])first=-1;
    if(second>=0&&[_emptyLabels containsIndex:second])second=-1;
    NSBitmapImageRep *strip=_labelStrip;
    if(!strip||_labelGeometry!=geometry||_labelFirst!=first||_labelSecond!=second||
       strip.pixelsWide!=w||strip.pixelsHigh!=h||strip.size.height!=h/scale){
        strip=CBRenderStrip(NSMakeSize(NSWidth(self.bounds),10),scale,^{
            const TBSegment *segments=geometry.bytes;
            for(NSUInteger i=0;i<chapters.count;i++){
                if((long)i==first||(long)i==second||[self.emptyLabels containsIndex:i])continue;
                TBSegment seg=segments[i];
                if(![self drawBottomLabel:chapters[i][@"title"] inRect:NSMakeRect(seg.left,0,seg.width,10) alpha:1 moving:NO widths:NSZeroSize])
                    [self.emptyLabels addIndex:i];
            }
        });
        if(!strip)return NO;
        _labelGeometry=geometry;_labelFirst=first;_labelSecond=second;_labelStrip=strip;
    }
    return [strip drawInRect:(NSRect){NSZeroPoint,strip.size}];
}
- (BOOL)drawBottomLabel:(NSString *)title inRect:(NSRect)rect alpha:(double)alpha moving:(BOOL)moving widths:(NSSize)widths {
    if(!title.length||alpha<=0||NSWidth(rect)<=0)return NO;
    static NSDictionary *attr;
    static CGFloat dotsWidth;
    static CGGradientRef edge;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        attr=@{NSFontAttributeName:[NSFont systemFontOfSize:8],
               NSForegroundColorAttributeName:[NSColor colorWithWhite:.72 alpha:1]};
        dotsWidth=[CBTouchDots sizeWithAttributes:attr].width;
        CGFloat colors[]={0,0,0,0,0,0,0,1};
        CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
        edge=CGGradientCreateWithColorComponents(rgb,colors,NULL,2);
        CGColorSpaceRelease(rgb);
    });
    // At sub-glyph widths the first grapheme is the only possible fit.
    // Cache its measurement across titles and animated track widths.
    if(NSWidth(rect)<dotsWidth){
        NSString *first=[title substringWithRange:[title rangeOfComposedCharacterSequenceAtIndex:0]];
        if(!self.firstGlyphWidths){self.firstGlyphWidths=[NSCache new];self.firstGlyphWidths.countLimit=128;}
        NSNumber *firstSize=[self.firstGlyphWidths objectForKey:first];
        if(!firstSize){
            firstSize=@([first sizeWithAttributes:attr].width);
            [self.firstGlyphWidths setObject:firstSize forKey:first];
        }
        if(firstSize.doubleValue>NSWidth(rect))return NO;
    }
    if(!self.bottomWidths){self.bottomWidths=[NSCache new];self.bottomWidths.countLimit=512;}
    NSNumber *width=[self.bottomWidths objectForKey:title];
    if(!width){
        width=@([title sizeWithAttributes:attr].width);
        [self.bottomWidths setObject:width forKey:title];
    }
    CGFloat firstWidth=0,withDots=0,maskAlpha=0;
    if(moving&&width.doubleValue>NSWidth(rect)){
        NSString *first=[title substringWithRange:[title rangeOfComposedCharacterSequenceAtIndex:0]];
        firstWidth=[first sizeWithAttributes:attr].width;
        if(firstWidth>NSWidth(rect))return NO;
        withDots=fmax(firstWidth+dotsWidth,[[first stringByAppendingString:CBTouchDots] sizeWithAttributes:attr].width);
    }
    if(!moving||NSWidth(rect)<withDots){
        // Draw one complete string at rest. Only chapter visibility affects opacity.
        NSString *label=title;
        if(width.doubleValue>NSWidth(rect)){
            if(!self.bottomFits){self.bottomFits=[NSCache new];self.bottomFits.countLimit=512;}
            // NSArray keys with equal counts share a hash. Keep one fit
            // per title and verify the width before reusing it.
            NSArray *fit=[self.bottomFits objectForKey:title];
            if(fit&&[fit[0] doubleValue]==NSWidth(rect))label=fit[1];
            else{
                label=CBFitTitle(title,NSWidth(rect),attr);
                [self.bottomFits setObject:@[@(NSWidth(rect)),label] forKey:title];
            }
            if(!label.length)return NO;
        }
        CGFloat left=NSMidX(rect)-[label sizeWithAttributes:attr].width*.5;
        [NSGraphicsContext saveGraphicsState];NSRectClip(rect);
        CGContextSetAlpha(NSGraphicsContext.currentContext.CGContext,alpha);
        [label drawAtPoint:NSMakePoint(left,NSMinY(rect)) withAttributes:attr];
        [NSGraphicsContext restoreGraphicsState];
        return YES;
    }
    CBBottomLabel l=cb_bottom_label(NSWidth(rect),width.doubleValue,dotsWidth);
    l.dotsAlpha=cb_dots_alpha(NSWidth(rect),width.doubleValue,widths.width,widths.height);
    maskAlpha=l.dotsAlpha;
    // Protect the first complete character from both the mask and the dots.
    if(withDots>0){
        double room=fmin(4,fmax(0,fmax(widths.width,widths.height)-withDots));
        if(room>0)l.dotsAlpha*=cb_label_ease((NSWidth(rect)-withDots)/room);
        l.fadeStart=fmax(l.fadeStart,firstWidth);
    }
    CGFloat x=NSMinX(rect),y=NSMinY(rect),opacity=alpha;
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
    [NSGraphicsContext saveGraphicsState];NSRectClip(rect);
    CGContextSetAlpha(ctx,opacity);
    if(maskAlpha>0&&edge&&l.dotsX>l.fadeStart){
        // Isolate the eraser so it cannot affect the heatmap or adjacent titles.
        CGContextBeginTransparencyLayer(ctx,NULL);
        [title drawAtPoint:NSMakePoint(x,y) withAttributes:attr];
        CGContextSaveGState(ctx);
        CGContextSetBlendMode(ctx,kCGBlendModeDestinationOut);
        CGContextSetAlpha(ctx,maskAlpha);
        CGContextDrawLinearGradient(ctx,edge,CGPointMake(x+l.fadeStart,y),
                                    CGPointMake(x+l.dotsX,y),kCGGradientDrawsAfterEndLocation);
        CGContextRestoreGState(ctx);
        CGContextEndTransparencyLayer(ctx);
        CGContextSetAlpha(ctx,opacity*l.dotsAlpha);
        [CBTouchDots drawAtPoint:NSMakePoint(x+l.dotsX,y) withAttributes:attr];
    }else if(withDots>0&&l.dotsX<=l.fadeStart){
        NSString *first=[title substringWithRange:[title rangeOfComposedCharacterSequenceAtIndex:0]];
        [first drawAtPoint:NSMakePoint(x,y) withAttributes:attr];
        CGContextSetAlpha(ctx,opacity*l.dotsAlpha);
        [CBTouchDots drawAtPoint:NSMakePoint(x+l.dotsX,y) withAttributes:attr];
    }else{
        [title drawAtPoint:NSMakePoint(x+l.left,y) withAttributes:attr];
    }
    [NSGraphicsContext restoreGraphicsState];
    return YES;
}
- (void)drawDynamic {
    if(self.bounds.size.width<8||self.bounds.size.height<=0||[self.state[@"duration"] doubleValue]<=0)
        [self resetReadingSurface];
    if(self.renderedMode!=CB_MODE_TIMELINE){[self drawAlternateMode];return;}
    double w=self.bounds.size.width,d=[self.state[@"duration"] doubleValue];
    [[NSColor clearColor] setFill];NSRectFillUsingOperation(self.bounds,NSCompositingOperationCopy);
    static NSDictionary *white,*clock;static dispatch_once_t once;
    dispatch_once(&once,^{
        NSMutableParagraphStyle *title=[NSMutableParagraphStyle new];
        title.lineBreakMode=NSLineBreakByClipping;title.alignment=NSTextAlignmentCenter;
        NSMutableParagraphStyle *time=[NSMutableParagraphStyle new];
        time.lineBreakMode=NSLineBreakByClipping;time.alignment=NSTextAlignmentLeft;
        white=@{NSFontAttributeName:[NSFont systemFontOfSize:9 weight:NSFontWeightMedium],
                NSForegroundColorAttributeName:NSColor.whiteColor,NSParagraphStyleAttributeName:title};
        clock=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:9 weight:NSFontWeightRegular],
                NSForegroundColorAttributeName:NSColor.whiteColor,NSParagraphStyleAttributeName:time};
    });
    if(w<8){[self stopTimeFadeTimer];return;}
    if(d<=0){[self stopTimeFadeTimer];tb_time_fade_reset(&_timeFade);[self resetChapterFade];[self drawWaitingLabel];return;}
    BOOL externalScrub=[self.state[@"scrubbing"] boolValue]||[self.state[@"scrubSettling"] boolValue];
    BOOL paused=[self.state[@"paused"] boolValue], seeking=[self.state[@"seeking"] boolValue]||externalScrub||(self.state[@"advancing"]&&![self.state[@"advancing"] boolValue]);
    double time=[self displayTimeAt:CACurrentMediaTime()];
    CGFloat x=tb_axis_left(),span=tb_axis_span(w), y=11;
    // The time label shares the upper overlay row, not timeline width.
    uint64_t totalSeconds=cb_clock_seconds(d);
    // Reserve once per whole-second duration. Monospaced digits and identical
    // field widths keep the separators and collision budget stable.
    if(!self.clockTotalLabel||self.clockTotalSeconds!=totalSeconds){
        self.clockTotalSeconds=totalSeconds;
        self.clockTotalLabel=fmt(totalSeconds,totalSeconds);
        NSString *maxTimeLabel=[NSString stringWithFormat:@"−%@ / %@",self.clockTotalLabel,self.clockTotalLabel];
        self.clockReservedWidth=ceil([maxTimeLabel sizeWithAttributes:clock].width)+2;
    }
    NSString *timeLabel=[self clockAt:time duration:d total:self.clockTotalLabel];
    CGFloat timeWidth=self.clockReservedWidth;
    double frameNow=CACurrentMediaTime();
    NSArray *cs=[self prepareGeometry];
    const TBSegment *cachedSegments=self.geometrySegments.bytes;
    CGFloat activeCenter=x+span*time/d;
    NSUInteger currentChapter=CBChapterIndex(cs,time);
    NSString *activeChapter=cs[currentChapter][@"title"]?:@"";
    id activeIndex=self.state[@"diagnostics"][@"activeIndex"];
    if(!activeChapter.length&&!externalScrub&&!self.dragging&&!self.pendingSeek&&
       [self.state[@"chapters"] count]&&[activeIndex isKindOfClass:NSNumber.class]&&[activeIndex unsignedIntegerValue]==currentChapter){
        id title=self.state[@"diagnostics"][@"activeTitle"];
        if([title isKindOfClass:NSString.class])activeChapter=title;
    }
    if(!self.geometryTrack)[self drawProgress:self.geometrySegments at:activeCenter transient:self.resizingTrack];
    else {
        [[NSColor colorWithWhite:.88 alpha:1] setFill];
        CBPaintBand(cachedSegments,currentChapter+1,0,y,1,activeCenter,YES);
    }
    // Keep both text snapshots while exchanging the active/inactive roles.
    long activeLabelIndex=([self.state[@"chapters"] count]>0&&currentChapter!=NSNotFound)?(long)currentChapter:-1;
    TBChapterKey requested={activeLabelIndex,activeChapter.hash};
    TBChapterFade before=_chapterFade;
    // For an exceptionally wide incoming title, keep both exchanging titles
    // at zero until the old clock has actually completed its fade-out.
    if(_chapterFade.phase==TB_CHAPTER_IN&&_chapterFade.alpha<=1e-9&&tb_time_should_draw(_timeFade)){
        NSString *incoming=self.shownChapterTitle?:@"";
        double incomingWidth=[self cachedTitleWidth:incoming attributes:white];
        if(!tb_title_can_share_clock(span,fmin(span,incomingWidth),timeWidth,6))_chapterFade.last=frameNow;
    }
    BOOL chapterAnimating=tb_chapter_step(&_chapterFade,requested,frameNow);
    if(!before.initialized){self.shownChapterTitle=activeChapter;self.otherChapterTitle=activeChapter;}
    else if(before.phase==TB_CHAPTER_OUT&&_chapterFade.phase==TB_CHAPTER_IN){
        NSString *old=self.shownChapterTitle;self.shownChapterTitle=self.otherChapterTitle;self.otherChapterTitle=old;
    }else if(before.phase!=TB_CHAPTER_OUT&&_chapterFade.phase==TB_CHAPTER_OUT){self.otherChapterTitle=activeChapter;}
    long first=MIN(_chapterFade.shown.index,_chapterFade.other.index);
    long second=MAX(_chapterFade.shown.index,_chapterFade.other.index);
    BOOL cachedLabels=[self drawLabelStrip:cs geometry:self.geometrySegments excluding:first and:second];
    NSUInteger start=cachedLabels?MIN((NSUInteger)_chapterFade.other.index,cs.count):0;
    NSUInteger limit=cachedLabels?MIN(start+1,cs.count):cs.count;
    for(NSUInteger i=start;i<limit;i++){
        TBSegment seg=cachedSegments[i];
        CGFloat left=seg.left,width=seg.width;
        double alpha=tb_chapter_bottom_alpha(_chapterFade,(long)i);
        if(width<=0||alpha<=0)continue;
        NSString *title=[cs[i][@"title"] isKindOfClass:NSString.class]?cs[i][@"title"]:@"";
        if(_chapterFade.phase!=TB_CHAPTER_STABLE&&(long)i==_chapterFade.other.index)title=self.otherChapterTitle?:@"";
        [self drawBottomLabel:title inRect:NSMakeRect(left,0,width,10) alpha:alpha moving:NO widths:NSZeroSize];
    }
    NSString *visibleTitle=self.shownChapterTitle?:@"";
    CGFloat titleWidth=[self cachedTitleWidth:visibleTitle attributes:white];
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
        if(until>=0&&until<=CB_CLOCK_WARMUP_SECONDS){
            NSString *nextTitle=cs[next][@"title"]?:@"";
            double nextWidth=[self cachedTitleWidth:nextTitle attributes:white];
            TBOverlayLayout nextOverlay=tb_overlay_layout(x,span,x+span*a/d,nextWidth,timeWidth,6);
            if(nextOverlay.side!=overlay.side){warmup=YES;if(until<=CB_CLOCK_PREFLIGHT_SECONDS)desired=TB_TIME_HIDDEN;}
        }
    }
    // The title follows the playhead; begin the clock fade before its moving bounds collide.
    if(!paused&&!seeking&&!self.dragging&&!self.pendingSeek&&rate>0&&titleWidth>0){
        double ahead=fmin(d,time+rate*CB_CLOCK_PREFLIGHT_SECONDS);
        TBOverlayLayout predicted=tb_overlay_layout(x,span,x+span*ahead/d,titleWidth,timeWidth,6);
        if(predicted.side!=overlay.side)desired=TB_TIME_HIDDEN;
    }
    // During a chapter exchange, preflight the incoming title even on a paused
    // or manually scrubbed video. The old clock starts fading with the labels.
    if(_chapterFade.phase==TB_CHAPTER_OUT&&tb_time_should_draw(_timeFade)){
        NSString *incoming=self.otherChapterTitle?:@"";
        double incomingWidth=[self cachedTitleWidth:incoming attributes:white];
        TBOverlayLayout nextOverlay=tb_overlay_layout(x,span,activeCenter,incomingWidth,timeWidth,6);
        if(!tb_time_side_fits(nextOverlay,_timeFade.side,x,span,timeWidth,6))desired=TB_TIME_HIDDEN;
    }
    BOOL animating=tb_time_fade_step(&_timeFade,desired,frameNow);
    BOOL advancing=!self.dragging&&!self.pendingSeek&&!paused&&!seeking&&rate!=0&&time<d;
    BOOL continuous=self.clockFading||animating||warmup||chapterAnimating||tb_scrub_blend_active(self.browserScrubBlend,frameNow);
    double end=currentChapter!=NSNotFound&&currentChapter+1<cs.count?[cs[currentChapter+1][@"start"] doubleValue]:d;
    self.modeWakeAt=0;
    [self scheduleFrameAt:frameNow continuous:continuous time:time pointsPerSecond:advancing?span/d:0 chapterEnd:end];
    // Never discard nonzero clock alpha because its previous side collides.
    // Draw that side until the fade state reaches zero, then change sides.
    if(tb_time_should_draw(_timeFade)){
        BOOL right=_timeFade.side==TB_TIME_RIGHT;
        [self drawClockLabel:timeLabel rect:NSMakeRect(right?x+span-timeWidth:x,18,timeWidth,12) attributes:clock alpha:_timeFade.alpha*self.modeLabelAlpha upper:YES];
    }
    // Keep title full-width, and temporarily constrain only its position while
    // the clock is still visible. Once alpha is zero, release the constraint.
    overlay=tb_overlay_during_fade(overlay,_timeFade,x,span,timeWidth,6);
    if(visibleTitle.length&&_chapterFade.alpha>0){
        // The active label has priority over the time label.
        if(titleWidth>overlay.titleWidth)
            visibleTitle=CBFitTitle(visibleTitle,overlay.titleWidth,white);
        drawUpperLabel(visibleTitle,NSMakeRect(overlay.titleX,18,overlay.titleWidth,12),white,_chapterFade.alpha*self.modeLabelAlpha);
    }
}

@end
