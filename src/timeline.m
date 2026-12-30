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
@interface Timeline (FrameDriver)
- (void)animateFrameAt:(double)now;
@end
@interface CBRenderPlane:NSView
@property(weak) Timeline *owner;
@property BOOL staticPlane;
@end
@implementation CBRenderPlane
- (BOOL)isOpaque{return self.staticPlane;}
- (NSView *)hitTest:(NSPoint)point{return nil;}
- (void)drawRect:(NSRect)dirty{if(self.staticPlane)[self.owner drawStatic];else [self.owner drawDynamic];}
- (void)displayFrame:(CADisplayLink *)link API_AVAILABLE(macos(14.0)){
    // A display link retains its target. The plane only holds a weak owner.
    Timeline *view=self.owner;
    if(!view.window){[link invalidate];return;}
    [view animateFrameAt:CACurrentMediaTime()];
}
@end
// Only a small, display-only interface crosses the Swift/AppKit boundary.
@protocol CBReadingSurface
- (CGFloat)readingWidthForTotal:(NSString *)total;
- (CGFloat)readingInsetForRemaining:(BOOL)remaining;
- (double)signTransitionDuration;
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
// Safari can retain disconnected ranges after a seek. Keep those ranges for
// local scrubbing, but only display the one containing the visible playhead.
typedef struct { double start,end; } CBTrackBuffer;
static CBTrackBuffer CBBufferAt(NSArray *ranges,double time){
    NSUInteger lo=0,count=ranges.count/2,hi=count;
    // Validated ranges are sorted, non-overlapping [start,end) pairs.
    while(lo<hi){
        NSUInteger mid=lo+(hi-lo)/2;
        if([ranges[2*mid+1] doubleValue]<=time)lo=mid+1;else hi=mid;
    }
    if(lo==count||[ranges[2*lo] doubleValue]>time)return (CBTrackBuffer){0};
    CBTrackBuffer span={[ranges[2*lo] doubleValue],[ranges[2*lo+1] doubleValue]};
    // A touching pair is continuous. Never bridge even a short real gap.
    while(++lo<count&&[ranges[2*lo] doubleValue]==span.end)span.end=[ranges[2*lo+1] doubleValue];
    return span;
}
@interface Timeline ()
@property(strong) CADisplayLink *frameLink API_AVAILABLE(macos(14.0));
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
@property double clockLast,clockPhase;
@property BOOL displayedRemaining;
@property uint64_t clockTotalSeconds;
@property(copy) NSString *clockTotalLabel;
@property CGFloat clockReservedWidth;
@property(strong) NSCache<NSString *,NSNumber *> *titleWidths,*bottomWidths;
@property(strong) NSCache<NSString *,NSValue *> *firstGlyphWidths;
@property(strong) NSCache<NSString *,NSArray *> *bottomFits;
@property(strong) NSCache<NSString *,id> *bottomLines;
@property(strong) NSMutableDictionary<NSNumber *,NSNumber *> *returningLabels;
@property double otherLabelScale;
@property(strong) NSOperationQueue *heatDecodeQueue;
@property(copy) NSString *heatDecodeToken;
@property NSUInteger heatDecodeGeneration;
@property double heatDecodeRetryAt;
@property(strong) NSImage *heatPrevious;
@property double modeStart,modeDuration,modeOrigin,modeFadeLast;
@property BOOL modeFading,modeNeedsFrames;
@property CBModeFade modeFade;
@property double heatFadeLast,heatPhase;
@property CBModeMotion trackReflow;
@property CGFloat trackCorrection,paintedTrackLift;
@property CBTrackBuffer paintedBuffer;
@property(strong) NSArray *trackLabelChapters;
@property(weak) NSData *trackLabelGeometry;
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
        if(!_clockFading)_clockPhase=_displayedRemaining?1:-1;
        _clockLast=CACurrentMediaTime();
        _clockFading=(_renderedMode==CB_MODE_TIMELINE||!_readingSurface)&&_cachedClock&&self.window&&!self.reduceScrollMotion;
        _displayedRemaining=remaining;
    }
    double target=remaining?1:-1;
    if(_clockFading&&self.reduceScrollMotion)_clockFading=NO;
    if(_clockFading){
        double now=CACurrentMediaTime();
        _clockPhase=cb_clock_phase(_clockPhase,remaining,now-_clockLast);
        _clockLast=now;
    }else _clockPhase=target;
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
    if(alpha<=0||NSWidth(rect)<=0){if(!upper)[self resetReadingSurface];return;}
    if(!upper && _readingSurface && label==_cachedClock){
        NSView<CBReadingSurface> *surface=_readingSurface;
        CGFloat visibility=alpha*fabs(_clockPhase);
        BOOL remaining=_clockPhase>0;
        BOOL changed=surface.hidden||_sentReading!=_cachedReading||_sentSeconds!=_readingSeconds||_sentRemaining!=remaining;
        // A moving label only changes position and opacity. Keep its live
        // digits instead of creating a scrub atlas to repaint the same time.
        BOOL continuing=_resizingTrack&&_sentAnimate&&!changed;
        BOOL animate=_readingCanRoll&&!surface.hidden&&!_clockFading&&(visibility==1||continuing);
        BOOL update=changed||_sentAnimate!=animate;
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
            // Layout and the Swift wave start in this same frame. End the
            // expansion with the departing sign, even on a one-digit wave.
            if(animate&&_sentRemaining&&!remaining&&_clockMotion.from>_clockMotion.to&&
               _clockMotion.duration==CB_CLOCK_RELEASE_SECONDS){
                _clockMotion.duration=surface.signTransitionDuration;
            }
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
// During a drag or a pending seek the visible playhead can cross a range
// boundary without a new Safari response. Leave the static plane alone
// while the same range remains selected, including updates to distant data.
- (BOOL)bufferChanged {
    NSArray *ranges=_state[@"buffered"];
    if(!ranges.count)return _paintedBuffer.end>0;
    CBTrackBuffer next=CBBufferAt(ranges,[self displayTimeAt:CACurrentMediaTime()]);
    return next.start!=_paintedBuffer.start||next.end!=_paintedBuffer.end;
}
- (void)invalidateBufferIfNeeded {
    if(_staticView&&[self bufferChanged])
        [_staticView setNeedsDisplayInRect:NSMakeRect(0,11+_paintedTrackLift,NSWidth(self.bounds),5)];
}
// The input surface has no drawRect: override. An empty implementation
// gives it a third backing image that AppKit updates on every invalidation.
- (void)setNeedsDisplay:(BOOL)flag{
    [super setNeedsDisplay:flag];
    if(!flag)return;
    if(_renderedMode==CB_MODE_TIMELINE)[self invalidateBufferIfNeeded];
    self.dynamicView.needsDisplay=YES;
}
- (void)setFrameSize:(NSSize)size{
    if(!NSEqualSizes(size,self.frame.size)&&self.renderedMode!=CB_MODE_TIMELINE){
        if(self.clockTracking||self.dragging||self.carouselTracking||self.titleScroll.manual)[self cancelInput];
        self.modeTrackRect=NSZeroRect;self.carouselViewport=NSZeroRect;
    }
    [super setFrameSize:size];self.staticView.frame=self.bounds;self.dynamicView.frame=self.bounds;self.staticView.needsDisplay=YES;self.dynamicView.needsDisplay=YES;}
- (BOOL)modeTransitionActive {return _resizingTrack||_modeFading;}
- (void)stopTrackReflow {
    _trackCorrection=0;_trackReflow=(CBModeMotion){0};
}
- (void)showMode:(CBDisplayMode)mode {
    if(self.renderedMode==mode)return;
    [self stopTrackReflow];
    _trackLabelGeometry=nil;
    if(mode==CB_MODE_CAROUSEL)_trackLabelChapters=nil;
    _wideHeatStrip=nil;
    if(mode==CB_MODE_TIMELINE)[self resetReadingSurface];
    BOOL shared=_renderedMode!=CB_MODE_TIMELINE&&mode!=CB_MODE_TIMELINE;
    self.renderedMode=mode;
    [self resetModeLayoutKeepingClock:shared];
    if(!self.resizingTrack){tb_time_fade_reset(&_timeFade);[self resetChapterFade];}
    self.staticView.needsDisplay=YES;self.needsDisplay=YES;
}
// Move over the full interval. Each set of labels follows its edge while
// there is room, so neither endpoint needs a stationary phase.
- (double)modeLabelAlpha {
    return self.resizingTrack?cb_mode_label_alpha(self.resizeProgress):1;
}
- (void)applyResizeProgress:(double)p {
    self.resizeProgress=p;self.wideFraction=cb_label_ease(p);
}
// The front plane contains the track or cards. The native clock and its
// suffix are siblings. Keep them outside a Wide <-> Carousel fade. Legacy
// clocks are drawn inline, so only that path needs a local opacity group.
- (void)applyModeFade {
    double clock=cb_label_ease(_modeFade.clock),body=cb_label_ease(_modeFade.body);
    double relative=clock>0?fmin(1,body/clock):1;
    if(self.alphaValue!=clock)self.alphaValue=clock;
    if(_readingSurface){
        if(self.dynamicView.alphaValue!=relative)self.dynamicView.alphaValue=relative;
    }else self.contentFade=1-relative;
}
- (void)finishModeTransition {
    if(_modeFading){
        _modeFade=(CBModeFade){1,1};
        [self applyModeFade];
        _modeFading=NO;
    }
    [self showMode:_displayMode];
    if(_displayMode==CB_MODE_TIMELINE)[self resetReadingSurface];
    self.resizingTrack=NO;self.needsDisplay=YES;
}
- (void)setDisplayMode:(CBDisplayMode)mode {
    mode=cb_display_mode(mode);if(_displayMode==mode)return;
    [self.carouselMeasurement cancel];self.carouselMeasurement=nil;
    // A passive marquee or coast continues until the outgoing content
    // disappears. Only a live contact needs cancellation at request time.
    if(self.dragging||self.clockTracking||self.carouselTracking||self.carouselScrubbing||
       self.titleScroll.tracking||self.touchIdentity||self.scrubGesture)[self cancelInput];
    _displayMode=mode;
    if(!self.window||[self.state[@"duration"] doubleValue]<=0||self.reduceScrollMotion){
        [self finishModeTransition];return;
    }
    if(mode!=CB_MODE_CAROUSEL&&_renderedMode!=CB_MODE_CAROUSEL&&(!_modeFading||_resizingTrack)){
        _modeOrigin=_resizingTrack?_resizeProgress:(_renderedMode==CB_MODE_WIDE?1:0);
        double distance=fabs((mode==CB_MODE_WIDE?1:0)-_modeOrigin);
        if(distance<.001&&!_modeFading){[self finishModeTransition];return;}
        if(!_resizingTrack&&mode==CB_MODE_TIMELINE){tb_time_fade_reset(&_timeFade);[self resetChapterFade];}
        _modeDuration=fmax(CB_ANIMATION_FRAME_INTERVAL,CB_WIDE_RESIZE_SECONDS*distance);
        _resizingTrack=YES;
        [self applyResizeProgress:_modeOrigin];
        [self showMode:CB_MODE_WIDE];
    }else{
        if(mode==CB_MODE_CAROUSEL&&_renderedMode!=mode)[self prepareCarouselTitles];
        // Retain the visible layout, even halfway through a resize. A
        // reversal simply restores it from its current opacity.
        if(!_modeFading)_modeFade=(CBModeFade){1,1};
        _modeFading=YES;
    }
    _modeStart=_modeFadeLast=CACurrentMediaTime();
    [self updateFrameDriver:YES];self.needsDisplay=YES;
}
- (void)stepModeFadeAt:(double)now {
    double dt=now-_modeFadeLast;
    _modeFadeLast=now;
    BOOL outgoing=_resizingTrack?_displayMode==CB_MODE_CAROUSEL:_renderedMode!=_displayMode;
    BOOL shared=!_resizingTrack&&_renderedMode!=CB_MODE_TIMELINE&&_displayMode!=CB_MODE_TIMELINE;
    if(cb_mode_fade_step(&_modeFade,outgoing,shared,dt)){
        if(outgoing){
            // Change the only live content at zero. Never composite both modes.
            _resizingTrack=NO;
            [self showMode:_displayMode];
        }else _modeFading=NO;
    }
    [self applyModeFade];
}
- (void)animateFrameAt:(double)now {
    if(self.modeTransitionActive){
        if(self.reduceScrollMotion)[self finishModeTransition];
        else{
            if(_modeFading)[self stepModeFadeAt:now];
            // A cancelled carousel request restores the current track
            // while it finishes travelling to the requested endpoint.
            if(_resizingTrack&&_displayMode!=CB_MODE_CAROUSEL){
                double t=(now-_modeStart)/_modeDuration;
                double end=_displayMode==CB_MODE_WIDE?1:0;
                if(t>=1&&!_modeFading)[self finishModeTransition];
                else [self applyResizeProgress:_modeOrigin+(end-_modeOrigin)*tb_clamp(t,0,1)];
            }
        }
    }
    if(self.heatPrevious){
        _heatPhase=cb_swap_step(_heatPhase,now-_heatFadeLast,CB_HEAT_FADE_SECONDS);
        _heatFadeLast=now;
        if(self.renderedMode==CB_MODE_CAROUSEL||_heatPhase>=1||self.reduceScrollMotion)[self stopHeatFade];
        [self invalidateHeatLayer];
    }
    if(_trackReflow.valid){
        if(self.reduceScrollMotion||!cb_motion_active(_trackReflow,now))[self stopTrackReflow];
        else _trackCorrection=cb_motion_value(_trackReflow,now);
        if(_renderedMode==CB_MODE_TIMELINE)self.staticView.needsDisplay=YES;
    }
    // A layer-only fade can reuse both backing stores until the swap.
    if(!_modeFading||_resizingTrack||_modeNeedsFrames||_contentFade>0)self.needsDisplay=YES;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if((self=[super initWithFrame:frame])){
        self.wantsLayer=YES;self.layer.masksToBounds=YES;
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
- (void)resetChapterFade {
    tb_chapter_reset(&_chapterFade);self.shownChapterTitle=nil;self.otherChapterTitle=nil;
    _returningLabels=nil;_otherLabelScale=1;
}
- (void)stopFrameDriver {
    if(@available(macOS 14.0,*)){[self.frameLink invalidate];self.frameLink=nil;}
    [self.frameTimer invalidate];self.frameTimer=nil;
    [self.modeWakeTimer invalidate];self.modeWakeTimer=nil;self.modeScheduledWakeAt=0;
}
- (void)updateFrameDriver:(BOOL)needed {
    if(!self.window){[self stopFrameDriver];return;}
    if(needed&&self.modeWakeTimer){
        [self.modeWakeTimer invalidate];self.modeWakeTimer=nil;self.modeScheduledWakeAt=0;
    }
    if(@available(macOS 14.0,*)){
        if(needed){
            if(self.frameLink)return;
            // A remote Touch Bar view need not be on a display. Use a
            // single screen clock for active effects at the bar's cadence.
            NSScreen *screen=self.window.screen?:NSScreen.mainScreen;
            if(screen.maximumFramesPerSecond>=60){
                self.frameLink=[screen displayLinkWithTarget:self.dynamicView selector:@selector(displayFrame:)];
                if(self.frameLink){
                    [self.frameTimer invalidate];self.frameTimer=nil;
                    self.frameLink.preferredFrameRateRange=CAFrameRateRangeMake(60,60,60);
                    [self.frameLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
                    return;
                }
            }
        }else if(self.frameLink){
            [self.frameLink invalidate];self.frameLink=nil;
        }
    }
    if(!needed){[self.frameTimer invalidate];self.frameTimer=nil;return;}
    if(self.frameTimer)return;
    __weak Timeline *weakSelf=self;
    self.frameTimer=[NSTimer timerWithTimeInterval:CB_ANIMATION_FRAME_INTERVAL repeats:YES block:^(NSTimer *timer){
        Timeline *view=weakSelf;if(!view||!view.window){[timer invalidate];if(view.frameTimer==timer)view.frameTimer=nil;return;}
        [view animateFrameAt:CACurrentMediaTime()];
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.frameTimer forMode:NSRunLoopCommonModes];
}
- (void)scheduleFrameAt:(double)now continuous:(BOOL)continuous time:(double)t pointsPerSecond:(double)speed chapterEnd:(double)end {
    BOOL dragAdvanced=_dragging&&self.moved&&t==_dragTime&&t!=_modeFrameTime;
    _modeFrameTime=t;
    self.modeNextFrameTime=0;
    // In Wide a moving finger already invalidates the track. Allow one
    // frame for the next sample, then resume the title fade if input stops.
    if(continuous&&_renderedMode==CB_MODE_WIDE&&dragAdvanced&&!self.modeTransitionActive&&!self.heatPrevious){
        if(self.modeWakeAt<=0||self.modeWakeAt>now+CB_ANIMATION_FRAME_INTERVAL)
            self.modeWakeAt=now+CB_ANIMATION_FRAME_INTERVAL;
        continuous=NO;
    }
    continuous=continuous||_trackReflow.valid;
    _modeNeedsFrames=continuous||speed>0||self.modeWakeAt>0||self.heatPrevious!=nil;
    continuous=continuous||self.modeTransitionActive||self.heatPrevious!=nil;
    if(!continuous&&speed>0){
        double rate=[self.state[@"rate"] doubleValue];
        double delay=cb_playback_delay(t,rate,speed,end);
        // A moving Timeline title must notice a collision early enough to
        // finish fading the clock before their bounds meet.
        if(self.renderedMode==CB_MODE_TIMELINE)
            delay=fmin(delay,CB_CLOCK_PREFLIGHT_SECONDS-CB_FADE_OUT_SECONDS-CB_ANIMATION_FRAME_INTERVAL);
        if(delay<=CB_ANIMATION_FRAME_INTERVAL)continuous=YES;
        else {
            self.modeNextFrameTime=fmin(t+delay*rate,fmin(floor(t)+1,end));
            if(self.modeWakeAt<=0||now+delay<self.modeWakeAt)self.modeWakeAt=now+delay;
        }
    }
    [self updateFrameDriver:continuous];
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
    [self stopTrackReflow];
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
    self.clockFading=NO;self.clockTracking=NO;
    [self finishModeTransition];[self stopHeatFade];
    if(self.dragging||self.carouselTracking||self.carouselScrubbing)[self cancelInput];
    [self stopFrameDriver];[self resetModeLayout];tb_time_fade_reset(&_timeFade);
    [self resetChapterFade];self.staticView.needsDisplay=YES;self.needsDisplay=YES;
}
- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    // Bitmap cells and optical insets are rounded on the destination grid.
    self.modeClockTotal=nil;
    self.staticView.needsDisplay=YES;self.needsDisplay=YES;
}
- (BOOL)pendingSeek{return cb_seek_pending(self.seekState);}
- (void)finishSeek:(CBSeekState)result {BOOL wasPending=self.pendingSeek;self.seekState=result;self.pendingVideoID=nil;if(wasPending)self.needsDisplay=YES;}
- (void)clearPending {[self finishSeek:CB_SEEK_CANCELLED];}
- (void)clearState {
    [self stopTrackReflow];
    _paintedBuffer=(CBTrackBuffer){0};
    _trackHasLabels=NO;
    _trackLabelGeometry=nil;_trackLabelChapters=nil;
    [self resetReadingSurface];
    self.clockFading=NO;
    [self finishModeTransition];
    self.browserScrubBlend=(TBScrubBlend){0};
    self.heatDecodeGeneration++;[self.heatDecodeQueue cancelAllOperations];
    self.heatDecodeToken=nil;self.heatDecodeRetryAt=0;
    [self stopHeatFade];
    [self cancelInput];[self clearPending];[self stopFrameDriver];[self resetModeLayout];
    tb_time_fade_reset(&_timeFade);[self resetChapterFade];
    _labelGeometry=nil;_labelStrip=nil;_emptyLabels=nil;
    _suffixStrip=nil;_suffixText=nil;
    _progressGeometry=nil;_playedStrip=nil;_trackStrip=nil;_wideHeatStrip=nil;
    [self.carouselMeasurement cancel];self.carouselMeasurement=nil;
    self.carouselTitleSizes=nil;self.measuredChapters=nil;
    self.clockTotalLabel=nil;self.clockReservedWidth=0;
    _cachedClock=nil;_cachedReading=nil;_cachedTotal=nil;
    [self.titleWidths removeAllObjects];[self.bottomWidths removeAllObjects];
    [self.firstGlyphWidths removeAllObjects];[self.bottomFits removeAllObjects];[self.bottomLines removeAllObjects];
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
// Translate the entire local drawing coordinate system. Cached masks, bands
// and label strips stay reusable, and all horizontal gesture geometry stays put.
- (double)targetTrackLift {
    double wide=_renderedMode==CB_MODE_WIDE?self.modeLabelAlpha:0;
    return cb_track_lift(_trackHasLabels,!_hideHeatmap&&_heatImage!=nil,wide);
}
- (CBTrackLayout)trackLayout {
    double lift=[self targetTrackLift]+_trackCorrection,height=NSHeight(self.bounds);
    if(lift==0&&height==CB_TRACK_HEIGHT)return (CBTrackLayout){0,CB_HEAT_HEIGHT};
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
    CGFloat scale=ctx?fabs(CGContextConvertSizeToDeviceSpace(ctx,CGSizeMake(0,1)).height):0;
    return cb_track_layout(lift,height,scale);
}
- (void)reflowTrackFrom:(double)oldLift {
    // A raster can decode before the first draw. There is no previous
    // position to animate from until the title row has been measured.
    if(!_trackLabelChapters||_renderedMode==CB_MODE_CAROUSEL)return;
    double delta=oldLift-[self targetTrackLift];
    [self stopTrackReflow];
    if(fabs(delta)>.01&&self.window&&!self.reduceScrollMotion&&!self.modeTransitionActive){
        _trackCorrection=delta;
        _trackReflow=cb_motion_between(delta,0,CACurrentMediaTime(),CB_FADE_IN_SECONDS,0);
        [self updateFrameDriver:YES];
    }
    if(_renderedMode==CB_MODE_TIMELINE)self.staticView.needsDisplay=YES;
    self.needsDisplay=YES;
}
- (void)setHideChapterNames:(BOOL)hidden {
    if(_hideChapterNames==hidden)return;
    _hideChapterNames=hidden;
    _trackLabelGeometry=nil;
    if(_renderedMode==CB_MODE_CAROUSEL)return;
    self.staticView.needsDisplay=YES;
    self.needsDisplay=YES;
}
- (void)setHideHeatmap:(BOOL)hidden {
    if(_hideHeatmap==hidden)return;
    double oldLift=[self targetTrackLift]+_trackCorrection;
    _hideHeatmap=hidden;
    if(hidden){[self stopHeatFade];_wideHeatStrip=nil;}
    if(!_heatImage||_renderedMode==CB_MODE_CAROUSEL)return;
    [self reflowTrackFrom:oldLift];
    [self invalidateHeatLayer];
}
// A boundary need not have a title, and a dense track may not fit even one
// grapheme. Check once per settled geometry. Keep the row stable while the
// clock or title animates, including the frame when labels have zero alpha.
- (void)measureTrackLabels:(NSArray *)chapters geometry:(NSData *)geometry moving:(BOOL)moving {
    if(_trackLabelGeometry==geometry||(moving&&_trackLabelChapters==chapters))return;
    const TBSegment *segments=geometry.bytes;
    NSCharacterSet *ink=NSCharacterSet.whitespaceAndNewlineCharacterSet.invertedSet;
    BOOL visible=NO;
    // A single Timeline title always lives in the header. With several
    // chapters reserve the row across seeks, even when the only known
    // title happens to be active and is temporarily drawn above.
    NSUInteger count=(_hideChapterNames||(_renderedMode==CB_MODE_TIMELINE&&chapters.count==1))?0:chapters.count;
    for(NSUInteger i=0;i<count;i++){
        NSString *title=chapters[i][@"title"];
        if(!title.length||segments[i].width<=0||[title rangeOfCharacterFromSet:ink].location==NSNotFound)continue;
        NSString *first=[title substringWithRange:[title rangeOfComposedCharacterSequenceAtIndex:0]];
        if([self bottomPrefixWidths:first].width<=segments[i].width){visible=YES;break;}
    }
    if(visible!=_trackHasLabels){
        double oldLift=[self targetTrackLift]+_trackCorrection;
        _trackHasLabels=visible;
        if(!visible){_returningLabels=nil;_otherLabelScale=1;}
        [self reflowTrackFrom:oldLift];
    }
    _trackLabelGeometry=geometry;_trackLabelChapters=chapters;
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
                            double oldLift=[view targetTrackLift]+view.trackCorrection;
                            view.heatImage=[[NSImage alloc] initWithCGImage:raster size:NSMakeSize(CGImageGetWidth(raster),CGImageGetHeight(raster))];
                            view.heatImageKey=token;
                            if(!view.hideHeatmap){
                                if(prior)[view startHeatFade:prior];
                                else [view reflowTrackFrom:oldLift];
                                [view invalidateHeatLayer];
                            }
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
    if(!_hideHeatmap&&same&&oldHeat&&!self.heatImage){
        double wide=_renderedMode==CB_MODE_WIDE?self.modeLabelAlpha:0;
        [self reflowTrackFrom:cb_track_lift(_trackHasLabels,true,wide)+_trackCorrection];
    }
    if(self.renderedMode==CB_MODE_TIMELINE){
        if(previous!=obj[@"chapters"]||durationChanged)self.staticView.needsDisplay=YES;
        else if(!redraw)[self invalidateBufferIfNeeded];
    }else if(self.renderedMode==CB_MODE_WIDE&&!redraw)redraw=[self bufferChanged];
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
// Cache the full path for short timelines. On moving or dense tracks,
// smaller batches keep the cost of sorting subpixel edges bounded.
enum { CBFullPathLimit=32, CBPathBatchSize=12 };
static NSBezierPath *CBHeatMask(NSData *geometry){
    const TBSegment *segments=geometry.bytes;
    NSBezierPath *mask=[NSBezierPath bezierPath];
    for(NSUInteger i=0;i<geometry.length/sizeof(TBSegment);i++){
        TBSegment seg=segments[i];
        if(seg.width>0)[mask appendBezierPathWithRect:NSMakeRect(seg.left,18,seg.width,CB_HEAT_HEIGHT+CB_HEAT_EXPANSION)];
    }
    return mask;
}
- (NSArray *)prepareGeometry {
    double w=self.bounds.size.width,d=[self.state[@"duration"] doubleValue];
    NSArray *cs=CBTimelineChapters(self.state);
    if(self.geometryChapters!=cs||self.geometryWidth!=w||self.geometryDuration!=d||!self.geometrySegments){
        self.geometryTrack=cs.count<=CBFullPathLimit?[NSBezierPath bezierPath]:nil;
        self.geometrySegments=CBTrackSegments(cs,tb_axis_left(),tb_axis_span(w),d,self.geometryTrack);
        self.geometryChapters=cs;self.geometryWidth=w;self.geometryDuration=d;self.geometryMask=nil;
    }
    [self measureTrackLabels:cs geometry:self.geometrySegments moving:NO];
    return cs;
}
- (void)stopHeatFade {self.heatPrevious=nil;}
- (void)startHeatFade:(NSImage *)prior {
    if(!self.window||self.renderedMode==CB_MODE_CAROUSEL||self.reduceScrollMotion){[self stopHeatFade];return;}
    // A second decode replaces only the pending image. Continue fading
    // whichever raster is actually visible from its last drawn opacity.
    double level=_heatPrevious?fabs(_heatPhase):1;
    if(!_heatPrevious||_heatPhase>=0)_heatPrevious=prior;
    _heatPhase=_heatPrevious==_heatImage?level:-level;
    _heatFadeLast=CACurrentMediaTime();
    [self updateFrameDriver:YES];
}
- (void)drawHeatInRect:(NSRect)rect {
    NSImage *image=_heatPrevious&&_heatPhase<0?_heatPrevious:_heatImage;
    double alpha=_heatPrevious?cb_label_ease(fabs(_heatPhase)):1;
    if(alpha>0)[image drawInRect:rect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:alpha respectFlipped:YES hints:nil];
}
// A large resize changes the sampling ratio every frame. Hand the compositor
// only the final strip, sampled once from the original at backing scale.
// A sign-cell resize is small enough for Core Graphics to reuse its sampler.
- (void)drawWideHeatInRect:(NSRect)rect resizingClock:(BOOL)resizingClock {
    if(!self.wideGeometryMask)self.wideGeometryMask=CBHeatMask(self.wideGeometrySegments);
    CGFloat scale=CGContextConvertSizeToDeviceSpace(NSGraphicsContext.currentContext.CGContext,CGSizeMake(1,0)).width;
    if(!resizingClock&&!self.heatPrevious&&!_trackReflow.valid&&scale>=1&&scale<=4&&floor(scale)==scale){
        if(!_wideHeatStrip||_wideHeatSource!=self.heatImage||_wideHeatMask!=self.wideGeometryMask||
           _wideHeatScale!=scale||_wideHeatStrip.size.height!=NSHeight(rect)){
            _wideHeatStrip=CBRenderStrip(NSMakeSize(NSWidth(self.bounds),NSHeight(rect)),scale,^{
                CGContextTranslateCTM(NSGraphicsContext.currentContext.CGContext,0,-NSMinY(rect));
                [self.wideGeometryMask addClip];
                [self drawHeatInRect:rect];
            });
            _wideHeatSource=self.heatImage;_wideHeatMask=self.wideGeometryMask;_wideHeatScale=scale;
        }
        if(_wideHeatStrip){
            NSRect dest=NSMakeRect(0,NSMinY(rect),_wideHeatStrip.size.width,_wideHeatStrip.size.height);
            // The complete bitmap already matches the backing grid. Draw it
            // directly like the label strip, without another source crop.
            if([_wideHeatStrip drawInRect:dest])return;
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
- (void)drawTrackInRect:(NSRect)band geometry:(NSData *)geometry bars:(NSBezierPath *)bars time:(double)time transient:(BOOL)transient {
    _paintedBuffer=CBBufferAt(self.state[@"buffered"],time);
    // Wide paints on a transparent plane. Isolate only the 5 pt track on
    // Timeline's opaque plane so source-atop preserves every gap and corner.
    CGContextRef layer=_paintedBuffer.end>0&&self.renderedMode==CB_MODE_TIMELINE?NSGraphicsContext.currentContext.CGContext:NULL;
    if(layer)CGContextBeginTransparencyLayerWithRect(layer,band,NULL);
    if(bars){[[NSColor colorWithWhite:.28 alpha:1] setFill];[bars fill];}
    else [self drawProgress:geometry at:INFINITY transient:transient];
    // Leave the cached track and played strips independent of buffer changes.
    if(_paintedBuffer.end>0){
        double scale=NSWidth(band)/[self.state[@"duration"] doubleValue];
        [[NSColor colorWithWhite:.58 alpha:1] setFill];
        // The played fill covers the part before the head, so this band
        // remains reusable while playback advances within the range.
        double a=_paintedBuffer.start,b=_paintedBuffer.end;
        NSRect r=NSMakeRect(NSMinX(band)+scale*a,NSMinY(band),scale*(b-a),NSHeight(band));
        NSRectFillUsingOperation(r,NSCompositingOperationSourceAtop);
    }
    if(layer)CGContextEndTransparencyLayer(layer);
}
- (void)drawStatic {
    [[NSColor blackColor] setFill];NSRectFill(self.bounds);
    if(self.renderedMode!=CB_MODE_TIMELINE)return;
    double w=self.bounds.size.width,d=[self.state[@"duration"] doubleValue],x=tb_axis_left(),span=tb_axis_span(w),y=11;
    if(w<8||d<=0)return;
    [self prepareGeometry];
    CBTrackLayout rows=self.trackLayout;
    _paintedTrackLift=rows.lift;
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
    if(_paintedTrackLift){CGContextSaveGState(ctx);CGContextTranslateCTM(ctx,0,_paintedTrackLift);}
    NSRect heatRect=NSMakeRect(x,y+7,span,rows.heatHeight);
    if(!_hideHeatmap&&self.heatImage&&NSIntersectsRect(heatRect,CGContextGetClipBoundingBox(NSGraphicsContext.currentContext.CGContext))){
        [NSGraphicsContext saveGraphicsState];
        if(!self.geometryMask)self.geometryMask=CBHeatMask(self.geometrySegments);
        [self.geometryMask addClip];
        [self drawHeatInRect:heatRect];
        [NSGraphicsContext restoreGraphicsState];
    }
    [self drawTrackInRect:NSMakeRect(x,y,span,5) geometry:self.geometrySegments bars:self.geometryTrack
                     time:[self displayTimeAt:CACurrentMediaTime()] transient:self.resizingTrack];
    if(_paintedTrackLift)CGContextRestoreGState(ctx);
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
static NSDictionary *CBBottomText(void){
    static NSDictionary *attr;static dispatch_once_t once;
    dispatch_once(&once,^{
        attr=@{NSFontAttributeName:[NSFont systemFontOfSize:8],
               NSForegroundColorAttributeName:[NSColor colorWithWhite:.72 alpha:1]};
    });
    return attr;
}
- (NSSize)bottomPrefixWidths:(NSString *)first {
    if(!_firstGlyphWidths){_firstGlyphWidths=[NSCache new];_firstGlyphWidths.countLimit=128;}
    NSValue *cached=[_firstGlyphWidths objectForKey:first];if(cached)return cached.sizeValue;
    NSDictionary *attr=CBBottomText();
    NSSize widths=NSMakeSize([first sizeWithAttributes:attr].width,
                             [[first stringByAppendingString:CBTouchDots] sizeWithAttributes:attr].width);
    [_firstGlyphWidths setObject:[NSValue valueWithSize:widths] forKey:first];
    return widths;
}
- (BOOL)drawBottomLabel:(NSString *)title inRect:(NSRect)rect alpha:(double)alpha moving:(BOOL)moving widths:(NSSize)widths {
    if(!title.length||alpha<=0||NSWidth(rect)<=0)return NO;
    NSDictionary *attr=CBBottomText();
    static CGFloat dotsWidth;
    static CGGradientRef edge;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        dotsWidth=[CBTouchDots sizeWithAttributes:attr].width;
        CGFloat colors[]={0,0,0,0,0,0,0,1};
        CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
        edge=CGGradientCreateWithColorComponents(rgb,colors,NULL,2);
        CGColorSpaceRelease(rgb);
    });
    // The first grapheme and its dotted form have fixed metrics. Only the
    // clip changes while the track is moving. Keep the pair across frames.
    CGFloat firstWidth=0,dottedWidth=0;
    NSString *first=nil;
    if(moving||NSWidth(rect)<dotsWidth){
        first=[title substringWithRange:[title rangeOfComposedCharacterSequenceAtIndex:0]];
        NSSize pair=[self bottomPrefixWidths:first];
        firstWidth=pair.width;dottedWidth=pair.height;
        if(firstWidth>NSWidth(rect))return NO;
    }
    if(!self.bottomWidths){self.bottomWidths=[NSCache new];self.bottomWidths.countLimit=512;}
    NSNumber *width=[self.bottomWidths objectForKey:title];
    if(!width){
        width=@([title sizeWithAttributes:attr].width);
        [self.bottomWidths setObject:width forKey:title];
    }
    NSCache *lines=nil;
    if(moving){
        if(!_bottomLines){_bottomLines=[NSCache new];_bottomLines.countLimit=128;}
        lines=_bottomLines;
    }
    CGFloat withDots=moving&&width.doubleValue>NSWidth(rect)?fmax(firstWidth+dotsWidth,dottedWidth):0;
    if(!moving||NSWidth(rect)<withDots){
        // Draw one complete string at rest. Only chapter visibility affects opacity.
        NSString *label=title;
        CGFloat labelWidth=width.doubleValue;
        if(width.doubleValue>NSWidth(rect)&&NSWidth(rect)<dottedWidth){
            label=first;labelWidth=firstWidth;
        }else if(width.doubleValue>NSWidth(rect)){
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
            labelWidth=[label sizeWithAttributes:attr].width;
        }
        CGFloat left=NSMidX(rect)-labelWidth*.5;
        [NSGraphicsContext saveGraphicsState];NSRectClip(rect);
        CGContextSetAlpha(NSGraphicsContext.currentContext.CGContext,alpha);
        CBDrawTextRun(lines,label,attr,NSZeroSize,NSMakePoint(left,NSMinY(rect)));
        [NSGraphicsContext restoreGraphicsState];
        return YES;
    }
    CBBottomLabel l=cb_bottom_label(NSWidth(rect),width.doubleValue,dotsWidth);
    l.dotsAlpha=cb_dots_alpha(NSWidth(rect),width.doubleValue,widths.width,widths.height);
    CGFloat maskAlpha=l.dotsAlpha;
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
        CBDrawTextRun(lines,title,attr,NSZeroSize,NSMakePoint(x,y));
        CGContextSaveGState(ctx);
        CGContextSetBlendMode(ctx,kCGBlendModeDestinationOut);
        CGContextSetAlpha(ctx,maskAlpha);
        CGContextDrawLinearGradient(ctx,edge,CGPointMake(x+l.fadeStart,y),
                                    CGPointMake(x+l.dotsX,y),kCGGradientDrawsAfterEndLocation);
        CGContextRestoreGState(ctx);
        CGContextEndTransparencyLayer(ctx);
        CGContextSetAlpha(ctx,opacity*l.dotsAlpha);
        CBDrawTextRun(lines,CBTouchDots,attr,NSZeroSize,NSMakePoint(x+l.dotsX,y));
    }else if(withDots>0&&l.dotsX<=l.fadeStart){
        CBDrawTextRun(lines,first,attr,NSZeroSize,NSMakePoint(x,y));
        CGContextSetAlpha(ctx,opacity*l.dotsAlpha);
        CBDrawTextRun(lines,CBTouchDots,attr,NSZeroSize,NSMakePoint(x+l.dotsX,y));
    }else{
        CBDrawTextRun(lines,title,attr,NSZeroSize,NSMakePoint(x+l.left,y));
    }
    [NSGraphicsContext restoreGraphicsState];
    return YES;
}
- (void)drawDynamic {
    double d=[self.state[@"duration"] doubleValue];
    if(NSWidth(self.bounds)<8||NSHeight(self.bounds)<=0||d<=0){
        [self resetReadingSurface];
        if(self.modeTransitionActive)[self finishModeTransition];
    }
    if(self.renderedMode==CB_MODE_TIMELINE){
        [self drawTimelineIn:self.bounds headerOnly:NO alpha:1];
    }else{
        [self drawAlternateMode];
        double header=_resizingTrack?cb_mode_label_alpha(1-_resizeProgress):0;
        if(header>0)[self drawTimelineIn:self.modeTrackRect headerOnly:YES alpha:header];
    }
}
// A seek can abandon a partly dimmed lower label. Keep only the labels
// still recovering, leaving the static strip cached for the common case.
- (void)drawChapterRow:(NSArray *)cs before:(TBChapterFade)before now:(double)now {
    long shown=_chapterFade.shown.index,other=_chapterFade.other.index;
    long old=before.other.index;
    if(before.initialized&&old!=other){
        if(before.phase!=TB_CHAPTER_STABLE&&old>=0&&old!=before.shown.index&&old!=shown){
            double opacity=fmin(1,before.alpha*_otherLabelScale);
            if(!_returningLabels)_returningLabels=[NSMutableDictionary dictionary];
            _returningLabels[@(old)]=@(now+(1-opacity)*CB_FADE_IN_SECONDS);
        }
        _otherLabelScale=1;
        if(_chapterFade.phase==TB_CHAPTER_OUT&&_chapterFade.alpha>0){
            // Start from the incoming label's actual opacity. It still
            // reaches zero with the outgoing title on the same frame.
            NSNumber *until=_returningLabels[@(other)];
            double opacity=until?1-tb_clamp((until.doubleValue-now)/CB_FADE_IN_SECONDS,0,1):1;
            _otherLabelScale=opacity/_chapterFade.alpha;
        }
        [_returningLabels removeObjectForKey:@(other)];
        [_returningLabels removeObjectForKey:@(shown)];
    }
    if(_chapterFade.phase==TB_CHAPTER_STABLE)_otherLabelScale=1;
    const TBSegment *segments=self.geometrySegments.bytes;
    BOOL cached=[self drawLabelStrip:cs geometry:self.geometrySegments excluding:MIN(shown,other) and:MAX(shown,other)];
    NSUInteger start=cached?MIN((NSUInteger)other,cs.count):0;
    NSUInteger limit=cached?MIN(start+1,cs.count):cs.count;
    for(NSUInteger i=start;i<limit;i++){
        TBSegment seg=segments[i];
        double alpha=tb_chapter_bottom_alpha(_chapterFade,(long)i);
        if(seg.width<=0||alpha<=0)continue;
        NSString *title=[cs[i][@"title"] isKindOfClass:NSString.class]?cs[i][@"title"]:@"";
        if(_chapterFade.phase!=TB_CHAPTER_STABLE&&(long)i==other){
            title=self.otherChapterTitle?:@"";
            alpha=fmin(1,alpha*_otherLabelScale);
        }
        [self drawBottomLabel:title inRect:NSMakeRect(seg.left,0,seg.width,10) alpha:alpha moving:NO widths:NSZeroSize];
    }
    if(!_returningLabels)return;
    [NSGraphicsContext saveGraphicsState];
    for(NSNumber *key in _returningLabels.allKeys){
        double dim=(_returningLabels[key].doubleValue-now)/CB_FADE_IN_SECONDS;
        NSUInteger i=key.unsignedIntegerValue;
        if(dim<=0||i>=cs.count){[_returningLabels removeObjectForKey:key];continue;}
        TBSegment seg=segments[i];
        [[NSColor colorWithWhite:0 alpha:fmin(1,dim)] setFill];
        NSRectFillUsingOperation(NSMakeRect(seg.left,0,seg.width,10),NSCompositingOperationDestinationOut);
    }
    [NSGraphicsContext restoreGraphicsState];
    if(!_returningLabels.count)_returningLabels=nil;
}
- (void)drawTimelineIn:(NSRect)track headerOnly:(BOOL)header alpha:(double)alpha {
    double w=NSWidth(track),d=[self.state[@"duration"] doubleValue];
    if(!header){[[NSColor clearColor] setFill];NSRectFillUsingOperation(self.bounds,NSCompositingOperationCopy);}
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
    if(w<8){[self stopFrameDriver];return;}
    if(d<=0){[self stopFrameDriver];tb_time_fade_reset(&_timeFade);[self resetChapterFade];[self drawWaitingLabel];return;}
    BOOL externalScrub=[self.state[@"scrubbing"] boolValue]||[self.state[@"scrubSettling"] boolValue];
    BOOL paused=[self.state[@"paused"] boolValue], seeking=[self.state[@"seeking"] boolValue]||externalScrub||(self.state[@"advancing"]&&![self.state[@"advancing"] boolValue]);
    double frameNow=CACurrentMediaTime(),time=[self displayTimeAt:frameNow];
    CGFloat x=NSMinX(track)+tb_axis_left(),span=tb_axis_span(w),y=11;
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
    NSString *timeLabel=header?_cachedClock:[self clockAt:time duration:d total:self.clockTotalLabel];
    CGFloat timeWidth=self.clockReservedWidth;
    NSArray *cs=header?CBTimelineChapters(self.state):[self prepareGeometry];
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
    if(_hideChapterNames)activeChapter=@"";
    CGFloat lift=header?0:self.trackLayout.lift;
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
    if(lift){CGContextSaveGState(ctx);CGContextTranslateCTM(ctx,0,lift);}
    if(!header&&!self.geometryTrack)[self drawProgress:self.geometrySegments at:activeCenter transient:self.resizingTrack];
    else if(!header){
        [[NSColor colorWithWhite:.88 alpha:1] setFill];
        CBPaintBand(cachedSegments,currentChapter+1,0,y,1,activeCenter,YES);
    }
    // Keep both text snapshots while exchanging the active/inactive roles.
    long activeLabelIndex=(!_hideChapterNames&&[self.state[@"chapters"] count]>0&&currentChapter!=NSNotFound)?(long)currentChapter:-1;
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
    else if(!tb_chapter_equal(before.shown,_chapterFade.shown)){
        self.otherChapterTitle=self.shownChapterTitle;self.shownChapterTitle=activeChapter;
    }else if(_chapterFade.phase==TB_CHAPTER_OUT&&!tb_chapter_equal(before.other,_chapterFade.other)){
        self.otherChapterTitle=activeChapter;
    }
    if(!header){
        if(_trackHasLabels)[self drawChapterRow:cs before:before now:frameNow];
        [NSColor.whiteColor setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(tb_playhead_left(activeCenter,w),y-1,7,7)] fill];
        if(lift)CGContextRestoreGState(ctx);
    }
    NSString *visibleTitle=self.shownChapterTitle?:@"";
    CGFloat titleWidth=[self cachedTitleWidth:visibleTitle attributes:white];
    TBOverlayLayout overlay=tb_overlay_layout(x,span,activeCenter,titleWidth,timeWidth,6);
    TBTimeSide desired=overlay.side;
    BOOL warmup=NO;
    // Anticipate normal playback crossing into a chapter that needs the other
    // side. Fade out before the boundary so the new chapter never gets covered.
    double rate=[self.state[@"rate"] doubleValue];
    if(!_hideChapterNames&&!paused&&!seeking&&!self.dragging&&!self.pendingSeek&&rate>0&&currentChapter!=NSNotFound&&currentChapter+1<cs.count){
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
    BOOL continuous=self.clockFading||animating||warmup||chapterAnimating||_returningLabels||tb_scrub_blend_active(self.browserScrubBlend,frameNow);
    double end=currentChapter!=NSNotFound&&currentChapter+1<cs.count?[cs[currentChapter+1][@"start"] doubleValue]:d;
    if(!header){
        self.modeWakeAt=0;
        [self scheduleFrameAt:frameNow continuous:continuous time:time pointsPerSecond:advancing?span/d:0 chapterEnd:end];
    }
    // Never discard nonzero clock alpha because its previous side collides.
    // Draw that side until the fade state reaches zero, then change sides.
    if(tb_time_should_draw(_timeFade)){
        BOOL right=_timeFade.side==TB_TIME_RIGHT;
        [self drawClockLabel:timeLabel rect:NSMakeRect(right?x+span-timeWidth:x,18,timeWidth,12) attributes:clock alpha:_timeFade.alpha*alpha upper:YES];
    }
    // Keep title full-width, and temporarily constrain only its position while
    // the clock is still visible. Once alpha is zero, release the constraint.
    overlay=tb_overlay_during_fade(overlay,_timeFade,x,span,timeWidth,6);
    if(visibleTitle.length&&_chapterFade.alpha>0){
        // The active label has priority over the time label.
        if(titleWidth>overlay.titleWidth)
            visibleTitle=CBFitTitle(visibleTitle,overlay.titleWidth,white);
        drawUpperLabel(visibleTitle,NSMakeRect(overlay.titleX,18,overlay.titleWidth,12),white,_chapterFade.alpha*alpha);
    }
}

@end
