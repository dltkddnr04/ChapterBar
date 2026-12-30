#import <os/log.h>
#import "timeline.h"
#import "time_format.h"
#import <CoreText/CoreText.h>
#import <QuartzCore/QuartzCore.h>

static NSDictionary *CBModeText(NSColor *color){
    static NSFont *font;static NSDictionary *light,*dark;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        font=[NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
        light=@{NSFontAttributeName:font,NSForegroundColorAttributeName:NSColor.whiteColor};
        dark=@{NSFontAttributeName:font,NSForegroundColorAttributeName:[NSColor colorWithWhite:.08 alpha:1]};
    });
    if([color isEqual:light[NSForegroundColorAttributeName]])return light;
    if([color isEqual:dark[NSForegroundColorAttributeName]])return dark;
    return @{NSFontAttributeName:font,NSForegroundColorAttributeName:color};
}
static NSDictionary *CBModeClock(void){
    static NSDictionary *attr;static dispatch_once_t once;
    dispatch_once(&once,^{attr=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:15 weight:NSFontWeightRegular],NSForegroundColorAttributeName:NSColor.whiteColor};});
    return attr;
}
static NSString *CBModeFormat(double t,double d){
    char buffer[CB_CLOCK_BUFFER];cb_clock_format(buffer,sizeof(buffer),cb_clock_seconds(t),cb_clock_seconds(d));
    return [NSString stringWithUTF8String:buffer];
}
static NSRect CBModeRect(double x,double y,double w,double h){return NSMakeRect(x,y,fmax(0,w),fmax(0,h));}
static NSString *CBCardTitle(NSArray *chapters,NSUInteger i,BOOL fallback){
    NSString *t=chapters[i][@"title"];if(t.length)return t;
    return fallback?(chapters.count==1?NSLocalizedString(@"Video", nil):[NSString stringWithFormat:NSLocalizedString(@"Chapter %lu", nil),(unsigned long)i+1]):@"";
}
// Cache shaping, not pixels. Cards move by fractional points, and one title
// can straddle the playback fill or fade in Wide. Color comes from the draw
// context. Keep NSString drawing for multiline, color glyph and metric mismatch
// cases, and remember those decisions so we don't retry on every frame.
static id CBModeTitleLine(NSString *title,NSFont *font,NSSize size){
    if(size.height!=ceil(font.ascender)+ceil(-font.descender)||
       [title rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound)return NSNull.null;
    NSDictionary *attributes=@{NSFontAttributeName:font,(__bridge NSString *)kCTForegroundColorFromContextAttributeName:@YES};
    NSAttributedString *string=[[NSAttributedString alloc] initWithString:title attributes:attributes];
    id shaped=CFBridgingRelease(CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)string));
    CTLineRef line=(__bridge CTLineRef)shaped;
    if(!line||fabs(CTLineGetTypographicBounds(line,NULL,NULL,NULL)-size.width)>.001)return NSNull.null;
    for(id run in (__bridge NSArray *)CTLineGetGlyphRuns(line)){
        NSDictionary *attrs=(__bridge NSDictionary *)CTRunGetAttributes((__bridge CTRunRef)run);
        CTFontRef face=(__bridge CTFontRef)attrs[NSFontAttributeName];
        if(!face||(CTFontGetSymbolicTraits(face)&kCTFontTraitColorGlyphs))return NSNull.null;
    }
    return shaped;
}
// Use a separate cache for each font. Core Text must agree with AppKit's
// shaping and baseline, including on fractional-point moving origins.
void CBDrawTextRun(NSCache *lines,NSString *title,NSDictionary *attr,NSSize size,NSPoint origin){
    if(!lines){[title drawAtPoint:origin withAttributes:attr];return;}
    NSFont *font=attr[NSFontAttributeName];
    id line=[lines objectForKey:title];
    if(!line){
        if(size.height==0)size=[title sizeWithAttributes:attr];
        line=CBModeTitleLine(title,font,size);
        [lines setObject:line forKey:title];
    }
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
    if(line!=NSNull.null&&ctx&&!NSGraphicsContext.currentContext.isFlipped){
        [attr[NSForegroundColorAttributeName] setFill];
        CGAffineTransform matrix=CGContextGetTextMatrix(ctx);
        CGContextSetTextMatrix(ctx,CGAffineTransformIdentity);
        CGContextSetTextPosition(ctx,origin.x,origin.y+ceil(-font.descender));
        CTLineDraw((__bridge CTLineRef)line,ctx);
        CGContextSetTextMatrix(ctx,matrix);
    }else [title drawAtPoint:origin withAttributes:attr];
}
static void CBModeDrawRun(Timeline *view,NSString *title,NSRect r,NSDictionary *attr,BOOL center,NSSize size,double offset){
    if(!title.length||NSWidth(r)<=0||NSHeight(r)<=0)return;
    double natural=ceil(size.width);
    // Draw the original string at its original font size. The clip and
    // destination-in gradient hide overflow without an ellipsis.
    BOOL overflow=natural>NSWidth(r)+.5;
    [NSGraphicsContext saveGraphicsState];NSRectClip(r);
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
    BOOL mask=overflow&&ctx;
    if(mask)CGContextBeginTransparencyLayer(ctx,NULL);
    double left=NSMinX(r)+(center&&!overflow?fmax(0,(NSWidth(r)-size.width)*.5):0)-(overflow?offset:0);
    CGFloat bottom=NSMidY(r)-size.height*.5;
    // CBModeText uses the same semibold system font for every color.
    NSCache *lines=view.modeTitleLines;
    if(!lines){lines=[NSCache new];lines.countLimit=32;view.modeTitleLines=lines;}
    CBDrawTextRun(lines,title,attr,size,NSMakePoint(left,bottom));
    if(mask){
        CGContextSetBlendMode(ctx,kCGBlendModeDestinationIn);
        double edge=fmin(18,NSWidth(r)*.49),fraction=edge/NSWidth(r);
        double leftAlpha=1-cb_mode_clamp(offset/edge,0,1);
        double rightAlpha=1-cb_mode_clamp((natural-NSWidth(r)-offset)/edge,0,1);
        CGFloat components[]={0,0,0,leftAlpha,0,0,0,1,0,0,0,1,0,0,0,rightAlpha};
        CGFloat locations[]={0,fraction,1-fraction,1};
        CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient=CGGradientCreateWithColorComponents(space,components,locations,4);
        if(gradient){CGContextDrawLinearGradient(ctx,gradient,CGPointMake(NSMinX(r),NSMidY(r)),CGPointMake(NSMaxX(r),NSMidY(r)),kCGGradientDrawsBeforeStartLocation|kCGGradientDrawsAfterEndLocation);CGGradientRelease(gradient);}
        CGColorSpaceRelease(space);
        CGContextSetBlendMode(ctx,kCGBlendModeNormal);CGContextEndTransparencyLayer(ctx);
    }
    [NSGraphicsContext restoreGraphicsState];
}
typedef struct {double offset,alpha;} CBTextPosition;
static void CBModeDrawText(Timeline *view,NSString *title,NSRect r,NSDictionary *attr,BOOL center,NSSize size,CBTextPosition p){
    if(p.alpha<=0)return;
    if(p.alpha<1){
        NSColor *color=attr[NSForegroundColorAttributeName];
        attr=CBModeText([color colorWithAlphaComponent:color.alphaComponent*p.alpha]);
    }
    CBModeDrawRun(view,title,r,attr,center,size,p.offset);
}
@implementation Timeline (DisplayModes)
- (BOOL)reduceScrollMotion {return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;}
- (void)resetModeLayout {[self resetModeLayoutKeepingClock:NO];}
- (void)resetModeLayoutKeepingClock:(BOOL)keep {
    [self cancelCarouselInput];
    self.wideMotion=(CBModeMotion){0};self.carouselMotion=(CBModeMotion){0};
    self.carouselFill=(CBCarouselFill){0};self.carouselFillEdge=0;
    self.carouselEdgeState=(CBCarouselEdgeState){0};self.carouselEdges=(CBCarouselEdges){0};
    self.modeTrackRect=NSZeroRect;self.modeInputRect=NSZeroRect;self.carouselViewport=NSZeroRect;
    self.wideRenderedLayout=(CBWideLayout){0};
    self.titleScroll=(CBTitleScroll){0};
    self.wideTitleFade=(CBWideFade){0};self.wideShownTitleKey=nil;
    self.wideLabelRanges=nil;self.wideGeometryChapters=nil;self.wideGeometrySegments=nil;self.wideGeometryMask=nil;self.wideGeometryBars=nil;
    self.carouselChapters=nil;self.carouselGeometry=nil;self.carouselLength=0;self.carouselCachedWidth=0;
    self.carouselOffset=0;self.carouselActive=-1;self.carouselBrowseUntil=0;
    self.carouselTracking=NO;self.carouselMoved=NO;self.carouselVideoID=nil;self.carouselDocumentToken=nil;
    if(!keep){
        self.modeClockTotal=nil;self.modeClockWidth=0;self.modeClockDuration=0;
        self.clockMotion=(CBModeMotion){0};
    }
    self.modeClockHeld=NO;
    self.modeNextFrameTime=0;
    [self.modeTitleLines removeAllObjects];[self.modeTitleSizes removeAllObjects];
    [self.modeMarquees removeAllObjects];[self.modeMarqueeVisible removeAllObjects];self.modeMarqueeAnimating=NO;
}
- (CBTextPosition)marqueePositionFor:(NSArray *)key natural:(double)natural width:(double)width now:(double)now {
    if(width<=0||natural-width<=.5){[self.modeMarquees removeObjectForKey:key];return (CBTextPosition){0,1};}
    [self.modeMarqueeVisible addObject:key];
    CBMarquee m={0};NSValue *saved=self.modeMarquees[key];
    if(saved)[saved getValue:&m size:sizeof(m)];
    double offset=cb_marquee_step(&m,natural,width,now);
    if(m.holdUntil>now){if(self.modeWakeAt<=0||m.holdUntil<self.modeWakeAt)self.modeWakeAt=m.holdUntil;}
    else self.modeMarqueeAnimating=YES;
    self.modeMarquees[key]=[NSValue valueWithBytes:&m objCType:@encode(CBMarquee)];
    return (CBTextPosition){offset,cb_marquee_alpha(m)};
}
- (NSSize)modeTitleSize:(NSString *)text {
    if(!text.length)return NSZeroSize;
    if(!self.modeTitleSizes){self.modeTitleSizes=[NSCache new];self.modeTitleSizes.countLimit=512;}
    NSValue *cached=[self.modeTitleSizes objectForKey:text];if(cached)return cached.sizeValue;
    // Both color passes use the same font. Keep fractional metrics for
    // centering and only round up when allocating space in the strip.
    NSSize size=[text sizeWithAttributes:CBModeText(NSColor.whiteColor)];
    [self.modeTitleSizes setObject:[NSValue valueWithSize:size] forKey:text];return size;
}
- (CGFloat)modeTitleWidth:(NSString *)text {return ceil([self modeTitleSize:text].width);}
// When metadata arrives or disappears, the menu preference may switch
// the effective mode. Keep drawing the outgoing geometry until zero alpha.
// A video change resets both caches, so no titles cross video boundaries.
- (NSArray *)visibleModeChapters {
    if(self.renderedMode!=self.displayMode&&self.modeTransitionActive&&!self.resizingTrack){
        NSArray *visible=self.renderedMode==CB_MODE_CAROUSEL?self.carouselChapters:self.wideGeometryChapters;
        if(visible.count)return visible;
    }
    return CBTimelineChapters(self.state);
}
- (NSString *)wideTitleIn:(NSArray *)cs atIndex:(NSUInteger)i {
    if(self.hideChapterNames)return @"";
    NSString *title=CBCardTitle(cs,i,NO);
    if(!title.length&&self.displayMode==CB_MODE_WIDE&&!self.dragging&&!self.pendingSeek&&![self.state[@"scrubbing"] boolValue]&&![self.state[@"scrubSettling"] boolValue]){
        id index=self.state[@"diagnostics"][@"activeIndex"],candidate=self.state[@"diagnostics"][@"activeTitle"];
        if([index isKindOfClass:NSNumber.class]&&[index unsignedIntegerValue]==i&&[candidate isKindOfClass:NSString.class])title=candidate;
    }
    return title;
}
// Use the outgoing half of a real mode transition to prepare long lists.
// Only immutable text and font attributes cross the queue. AppKit views,
// gesture state and the cache are main-thread owned.
- (void)prepareCarouselTitles {
    NSArray *chapters=self.state[@"chapters"];
    if(chapters.count<=128||self.measuredChapters==chapters)return;
    NSDictionary *attr=CBModeText(NSColor.whiteColor);
    NSBlockOperation *operation=[NSBlockOperation new];
    __weak NSOperation *weakOperation=operation;
    __weak Timeline *weakSelf=self;
    [operation addExecutionBlock:^{@autoreleasepool{
        NSOperation *job=weakOperation;
        NSMutableData *metrics=[NSMutableData dataWithLength:chapters.count*sizeof(NSSize)];
        NSSize *values=metrics.mutableBytes;
        for(NSUInteger i=0;i<chapters.count;i++){
            if(!(i%16)&&job.cancelled)return;
            values[i]=[CBCardTitle(chapters,i,YES) sizeWithAttributes:attr];
        }
        dispatch_async(dispatch_get_main_queue(),^{
            Timeline *view=weakSelf;
            if(!view||view.carouselMeasurement!=job)return;
            view.carouselMeasurement=nil;
            if(view.state[@"chapters"]!=chapters)return;
            view.carouselTitleSizes=metrics;view.measuredChapters=chapters;
        });
    }}];
    self.carouselMeasurement=operation;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{[operation start];});
}
- (BOOL)holdsClockLayout {
    if(self.dragging||[self.state[@"scrubbing"] boolValue]||[self.state[@"scrubSettling"] boolValue])return YES;
    if(self.renderedMode==CB_MODE_CAROUSEL)
        return self.carouselTracking||self.carouselScrubbing||self.carouselPan.running||
               self.carouselWheel.tracking||self.carouselExpandedIndex>=0;
    CBTitleScroll title=self.titleScroll;
    return title.tracking||title.pan.running;
}
- (void)updateClockLayoutAt:(double)now duration:(double)d {
    uint64_t duration=cb_clock_seconds(d);
    BOOL fresh=!self.modeClockTotal||self.modeClockDuration!=duration;
    if(fresh){
        self.modeClockDuration=duration;self.modeClockTotal=CBModeFormat(d,d);
        self.modeClockWidths=[self clockWidthsForTotal:self.modeClockTotal attributes:CBModeClock()];
    }
    CBModeMotion m=self.clockMotion;
    CBClockWidths widths=self.modeClockWidths;
    double goal=self.remainingTime?widths.remaining:widths.elapsed;
    // Ordinary ticks don't have to inspect gestures or change layout state.
    if(!fresh&&goal==self.modeClockWidth&&goal==m.to){
        if(self.modeClockHeld)self.modeClockHeld=NO;
        return;
    }
    BOOL hold=!fresh&&[self holdsClockLayout];
    self.modeClockHeld=hold;
    self.modeClockWidth=cb_clock_width_step(&m,self.modeClockWidth,goal,now,hold,fresh||self.reduceScrollMotion);
    self.clockMotion=m;
}
- (void)updateAlternateLayoutAt:(double)now time:(double)time {
    double d=[self.state[@"duration"] doubleValue],w=NSWidth(self.bounds),h=NSHeight(self.bounds);
    if(d<=0||w<=0||h<=0)return;
    [self updateClockLayoutAt:now duration:d];
    double clock=fmin(w,self.modeClockWidth);
    if(self.renderedMode==CB_MODE_WIDE){
        // Exchange only at zero alpha; use the latest request rather than
        // queueing intermediate chapters during a seek.
        NSArray *chapters=[self visibleModeChapters];
        NSUInteger index=CBChapterIndex(chapters,time);
        NSArray *requested=@[@(index),[self wideTitleIn:chapters atIndex:index]?:@""];
        CBWideFade fade=self.wideTitleFade;
        BOOL reading=self.titleScroll.tracking||self.titleScroll.pan.running;
        if(cb_wide_fade_step(&fade,reading||[self.wideShownTitleKey isEqualToArray:requested],now)){
            self.titleScroll=(CBTitleScroll){0};
            self.wideShownTitleKey=requested;
            [self.modeMarquees removeAllObjects];
        }
        self.wideTitleFade=fade;
        // Keep both edges fixed while a seek or a manually scrolled title
        // owns the coordinates. The title fade above still follows playback.
        if(self.dragging&&!NSIsEmptyRect(self.modeInputRect))return;
        if(!self.resizingTrack&&!NSIsEmptyRect(self.modeTrackRect)&&[self holdsClockLayout]){
            CBModeMotion frozen=self.wideMotion;
            cb_motion_target(&frozen,self.wideRenderedLayout.titleWidth,now,0,true);
            self.wideMotion=frozen;
            return;
        }
        // Resize alongside the exchange, even while the outgoing title
        // is still visible. The clock's endpoint stays fixed through its wave.
        double desired=cb_wide_title_target(w,self.clockMotion.to,[self modeTitleWidth:requested.lastObject]);
        CBModeMotion m=self.wideMotion;cb_motion_target(&m,desired,now,CB_WIDE_RESIZE_SECONDS,self.reduceScrollMotion);self.wideMotion=m;
        CBWideLayout layout=cb_wide_layout(w,clock,cb_motion_value(m,now));self.wideRenderedLayout=layout;
        // Interpolate both edges, then rebuild segments at the live width.
        double f=self.resizingTrack?self.wideFraction:1;
        self.modeTrackRect=CBModeRect(layout.trackX*f,0,w+(layout.trackWidth-w)*f,h);
        return;
    }
    if(self.renderedMode!=CB_MODE_CAROUSEL)return;
    double viewport=cb_content_width(w,clock);
    self.carouselViewport=CBModeRect(0,0,viewport,h);
    NSArray *cs=[self visibleModeChapters];
    BOOL resized=fabs(self.carouselCachedWidth-viewport)>.001;
    BOOL changed=!self.carouselGeometry||self.carouselChapters!=cs;
    // Below the cap a card depends only on its title. If even the widest
    // card still fits, a clock toggle changes the clip and centering only.
    double widest=self.carouselMaxTitleWidth;
    BOOL rebuildCards=changed||(resized&&cb_carousel_card_width(self.carouselCachedWidth,widest)!=
                                          cb_carousel_card_width(viewport,widest));
    NSData *previousGeometry=resized&&!changed?self.carouselGeometry:nil;
    double oldViewport=self.carouselCachedWidth;
    if(rebuildCards){
        self.carouselWheel=(CBScrollWheel){0};
        if(self.carouselPan.running){
            self.carouselPan=(CBCarouselPan){0};
            self.carouselBrowseUntil=now+CB_CAROUSEL_BROWSE_SECONDS;
        }
        // A card's text size is independent of the viewport. Retain only
        // the metrics across mode changes. The verified array owns identity.
        if(self.measuredChapters!=cs||!self.carouselTitleSizes){
            [self.carouselMeasurement cancel];self.carouselMeasurement=nil;
            NSMutableData *metrics=[NSMutableData dataWithLength:cs.count*sizeof(NSSize)];
            NSSize *values=metrics.mutableBytes;
            for(NSUInteger i=0;i<cs.count;i++)values[i]=[self modeTitleSize:CBCardTitle(cs,i,YES)];
            self.carouselTitleSizes=metrics;self.measuredChapters=cs;
        }
        const NSSize *sizes=self.carouselTitleSizes.bytes;
        NSMutableData *geometry=[NSMutableData dataWithLength:cs.count*sizeof(CBCardGeometry)];
        CBCardGeometry *cards=geometry.mutableBytes;
        double x=0;widest=0;
        for(NSUInteger i=0;i<cs.count;i++){
            double natural=ceil(sizes[i].width);
            widest=fmax(widest,natural);
            double width=cb_carousel_card_width(viewport,natural);
            cards[i]=(CBCardGeometry){x,width};x+=width+(i+1<cs.count?5:0);
        }
        self.carouselGeometry=geometry;self.carouselChapters=cs;self.carouselMaxTitleWidth=widest;self.carouselLength=x;
    }
    if(changed||resized){
        self.carouselCachedWidth=viewport;
        // Clamp the browsed offset to the rebuilt geometry without forcing
        // the active chapter back to center before the user's dwell expires.
        if(self.carouselBrowseUntil>now){CBModeMotion held=self.carouselMotion;cb_motion_target(&held,cb_carousel_offset(viewport,self.carouselLength,self.carouselOffset),now,0,true);self.carouselMotion=held;}
    }
    NSUInteger i=CBChapterIndex(cs,time);const CBCardGeometry *cards=self.carouselGeometry.bytes;
    double desired=cb_carousel_center(viewport,self.carouselLength,cards[i].left+cards[i].width*.5);
    if(self.carouselExpandedIndex>=0&&!self.carouselScrubbing&&!cb_motion_active(self.carouselExpandMotion,now)){self.carouselExpandedIndex=-1;self.carouselExpandMotion=(CBModeMotion){0};}
    double a=[cs[i][@"start"] doubleValue],b=i+1<cs.count?[cs[i+1][@"start"] doubleValue]:d;
    double edge=cards[i].left+cards[i].width*cb_card_progress(time,a,b);
    CBCarouselFill fill=self.carouselFill;
    CBModeMotion m=self.carouselMotion;
    CBCarouselPan pan=self.carouselPan;
    BOOL reduced=self.reduceScrollMotion;
    if(previousGeometry){
        const CBCardGeometry *old=previousGeometry.bytes;
        // Retain the slide's time and tangent. Snapping to the new center
        // on every clock frame would discard the rest of a running slide.
        if(self.carouselBrowseUntil==0&&self.carouselActive>=0&&m.valid&&!self.carouselTracking&&!pan.running){
            BOOL sliding=cb_motion_active(m,now);
            CBCardGeometry prior=cards[self.carouselActive];
            double anchor=cb_card_reflow(old,cards,cs.count,oldViewport*.5-m.from);
            m.from=cb_carousel_center(viewport,self.carouselLength,anchor);
            m.to=cb_carousel_center(viewport,self.carouselLength,prior.left+prior.width*.5);
            if(!sliding)m.from=m.to;
        }
        if(fill.valid&&rebuildCards){
            if(fill.chapter==(long)i&&cb_carousel_fill_active(fill,now)){
                double was=old[i].left+old[i].width*cb_card_progress(time,a,b);
                fill.correction.from=cb_card_reflow(old,cards,cs.count,was+fill.correction.from)-edge;
            }
            fill.rendered=cb_card_reflow(old,cards,cs.count,fill.rendered);
        }
    }
    self.carouselActive=(NSInteger)i;
    self.carouselFillEdge=cb_carousel_fill_step(&fill,edge,(long)i,now,changed||reduced||self.carouselScrubbing||self.carouselExpandedIndex>=0||[self.state[@"scrubbing"] boolValue]||[self.state[@"scrubSettling"] boolValue]);
    self.carouselFill=fill;
    // A cancelled trackpad gesture may not send a final phase when the
    // sender goes away. Don't leave the strip parked beyond the boundary.
    if(self.carouselWheel.tracking&&now>=self.carouselBrowseUntil){
        self.carouselWheel=(CBScrollWheel){0};
        pan=(CBCarouselPan){0};
        cb_pan_release(&pan,viewport,self.carouselLength,self.carouselOffset,now);
        self.carouselPan=pan;
    }
    if(reduced&&pan.running){
        pan=(CBCarouselPan){0};self.carouselPan=pan;
        cb_motion_target(&m,cb_carousel_offset(viewport,self.carouselLength,self.carouselOffset),now,0,true);
        self.carouselBrowseUntil=now+CB_CAROUSEL_BROWSE_SECONDS;
    }
    if(pan.running){
        double offset=cb_pan_value(&pan,viewport,self.carouselLength,now);
        self.carouselPan=pan;
        cb_motion_target(&m,offset,now,0,true);
        if(!pan.running)self.carouselBrowseUntil=now+CB_CAROUSEL_BROWSE_SECONDS;
    }else if(self.carouselLength<=viewport){
        self.carouselBrowseUntil=0;cb_motion_target(&m,desired,now,0,true);
    }else if(!self.carouselTracking&&!self.carouselScrubbing){
        // On release the card shrinks toward its moving home. The hit map
        // stays frozen throughout contact and the collapse.
        if(now>=self.carouselBrowseUntil){
            self.carouselBrowseUntil=0;cb_motion_target(&m,desired,now,CB_CAROUSEL_SLIDE_SECONDS,changed||reduced);
        }
    }
    self.carouselMotion=m;
    double position=cb_motion_value(m,now);
    BOOL elastic=!reduced&&(pan.running||self.carouselTracking||self.carouselWheel.tracking);
    self.carouselOffset=elastic?position:cb_carousel_offset(viewport,self.carouselLength,position);
    CBCarouselEdgeState edges=self.carouselEdgeState;
    self.carouselEdges=cb_carousel_edges(&edges,viewport,self.carouselLength,self.carouselOffset,now);
    self.carouselEdgeState=edges;
}
- (void)stopCarouselHoldTimer {
    [self.carouselHoldTimer invalidate];self.carouselHoldTimer=nil;
}
- (BOOL)carouselContactMatches {
    return [self.carouselVideoID isEqual:self.state[@"id"]]&&[self.carouselDocumentToken isEqual:self.state[@"documentToken"]];
}
- (BOOL)beginCarouselAt:(CGFloat)x time:(double)timestamp {
    double now=CACurrentMediaTime();
    if(self.carouselTracking||self.carouselScrubbing)return NO;
    if(self.carouselExpandedIndex>=0&&cb_motion_active(self.carouselExpandMotion,now))return NO;
    if(NSIsEmptyRect(self.carouselViewport)||self.carouselExpandedIndex>=0)[self updateAlternateLayoutAt:now time:[self displayTimeAt:now]];
    if(!isfinite(x)||x<NSMinX(self.carouselViewport)||x>=NSMaxX(self.carouselViewport)||NSIsEmptyRect(self.carouselViewport)||!self.carouselGeometry.length||[self.state[@"scrubbing"] boolValue]||[self.state[@"scrubSettling"] boolValue])return NO;
    [self expireTouchLearning];self.inputBeganAt=timestamp;
    self.carouselWheel=(CBScrollWheel){.absorbed=true};
    self.carouselPan=(CBCarouselPan){.sampleTime=timestamp,.sampleX=self.carouselOffset,.interrupted=self.carouselPan.running};
    self.moved=NO;self.carouselTracking=YES;self.carouselMoved=NO;self.carouselOriginX=x;self.carouselOriginOffset=self.carouselOffset;
    self.carouselVideoID=self.state[@"id"];self.carouselDocumentToken=self.state[@"documentToken"];
    self.carouselPressedIndex=cb_card_at(self.carouselGeometry.bytes,self.carouselChapters.count,x-self.carouselOffset);
    CBModeMotion m=self.carouselMotion;cb_motion_target(&m,self.carouselOffset,now,0,true);self.carouselMotion=m;
    self.carouselBrowseUntil=0;
    [self stopCarouselHoldTimer];
    if(self.carouselPressedIndex>=0&&!self.carouselPan.interrupted){
        TBTouchModel model=self.touchModel;
        double threshold=self.touchIdentity?tb_touch_threshold(&model):TB_LONG_PRESS_SECONDS;
        self.carouselHoldDeadline=timestamp+threshold;
        if([NSProcessInfo.processInfo.arguments containsObject:@"--verbose"])os_log(OS_LOG_DEFAULT,"input carousel hold armed index=%ld threshold=%.1fms",(long)self.carouselPressedIndex,threshold*1000);
        __weak Timeline *weakSelf=self;
        // Give queued movement a chance to arrive if dispatch was delayed.
        double wait=fmax(CB_ANIMATION_FRAME_INTERVAL,self.carouselHoldDeadline-now);
        NSTimer *timer=[NSTimer timerWithTimeInterval:wait repeats:NO block:^(NSTimer *timer){
            Timeline *view=weakSelf;if(!view||view.carouselHoldTimer!=timer)return;
            [view activateCarouselHoldAt:CACurrentMediaTime()];
        }];
        self.carouselHoldTimer=timer;
        [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
    }else self.carouselHoldDeadline=0;
    return YES;
}
- (void)activateCarouselHoldAt:(double)now {
    if(!self.carouselTracking||self.carouselMoved||self.carouselScrubbing||self.carouselHoldDeadline<=0||now+1e-6<self.carouselHoldDeadline)return;
    [self stopCarouselHoldTimer];
    NSInteger index=self.carouselPressedIndex;
    if(index<0||index>=(NSInteger)self.carouselChapters.count||![self carouselContactMatches]||[self.state[@"scrubbing"] boolValue]||[self.state[@"scrubSettling"] boolValue])return;
    double d=[self.state[@"duration"] doubleValue];
    double a=[self.carouselChapters[(NSUInteger)index][@"start"] doubleValue];
    double b=index+1<(NSInteger)self.carouselChapters.count?[self.carouselChapters[(NSUInteger)index+1][@"start"] doubleValue]:d;
    if(b<=a||NSWidth(self.carouselViewport)<8)return;
    self.carouselScrubStart=a;self.carouselScrubEnd=b;self.carouselExpandedIndex=index;self.carouselScrubbing=YES;
    if([NSProcessInfo.processInfo.arguments containsObject:@"--verbose"])os_log(OS_LOG_DEFAULT,"input carousel hold activated index=%ld start=%.3f end=%.3f",(long)index,a,b);
    self.scrubGesture=nil;self.dragVideoID=self.carouselVideoID;
    self.dragging=YES;self.moved=YES;
    self.dragTime=cb_chapter_seek(self.carouselOriginX,NSWidth(self.carouselViewport),a,b,index+1<(NSInteger)self.carouselChapters.count);
    CBModeMotion expansion={0};cb_motion_target(&expansion,0,now,0,true);cb_motion_target(&expansion,1,now,CB_CAROUSEL_EXPAND_SECONDS,self.reduceScrollMotion);self.carouselExpandMotion=expansion;
    self.needsDisplay=YES;[self updateFrameDriver:YES];[self sendScrubPreview];
}
- (void)cancelPrematureCarouselHold {
    NSString *gesture=self.scrubGesture;
    self.scrubGesture=nil;self.dragVideoID=nil;self.dragging=NO;self.moved=NO;
    self.carouselScrubbing=NO;self.carouselExpandedIndex=-1;self.carouselExpandMotion=(CBModeMotion){0};
    self.carouselHoldDeadline=0;self.needsDisplay=YES;
    if(gesture&&self.command)self.command(@"scrubCancel",0,gesture);
}
- (void)moveCarouselTo:(CGFloat)x time:(double)now {
    if(!self.carouselTracking||!isfinite(x))return;
    // A swipe that happened before the deadline can be delivered after
    // the timer fired. A queued stationary sample mustn't move the preview.
    if(self.carouselScrubbing&&now<self.carouselHoldDeadline){
        if(fabs(x-self.carouselOriginX)<5)return;
        [self cancelPrematureCarouselHold];
        if(!self.carouselTracking)return;
    }
    if(!self.carouselMoved&&!self.carouselScrubbing)[self activateCarouselHoldAt:now];
    if(self.carouselScrubbing){
        if(fabs(x-self.carouselOriginX)>=5)self.carouselMoved=YES;
        double t=cb_chapter_seek(x,NSWidth(self.carouselViewport),self.carouselScrubStart,self.carouselScrubEnd,self.carouselExpandedIndex+1<(NSInteger)self.carouselChapters.count);
        if(t!=self.dragTime){self.dragTime=t;self.needsDisplay=YES;}
        [self sendScrubPreview];return;
    }
    if(fabs(x-self.carouselOriginX)>=5){self.carouselMoved=YES;[self stopCarouselHoldTimer];self.carouselHoldDeadline=0;}
    if(!self.carouselMoved)return;
    double v=NSWidth(self.carouselViewport);
    if(self.carouselLength<=v)return;
    double dx=x-self.carouselOriginX;
    self.carouselOffset=self.reduceScrollMotion?
        cb_carousel_offset(v,self.carouselLength,self.carouselOriginOffset+dx):
        cb_pan_drag(v,self.carouselLength,self.carouselOriginOffset,dx);
    CBCarouselPan pan=self.carouselPan;
    cb_pan_sample(&pan,self.carouselOffset,now);self.carouselPan=pan;
    CBModeMotion m=self.carouselMotion;cb_motion_target(&m,self.carouselOffset,now,0,true);self.carouselMotion=m;
    self.needsDisplay=YES;
}
- (void)endCarouselAt:(CGFloat)x time:(double)now {
    if(!self.carouselTracking)return;
    if(!isfinite(x)){[self cancelInput];return;}
    if(self.carouselScrubbing&&now<self.carouselHoldDeadline)[self cancelPrematureCarouselHold];
    [self moveCarouselTo:x time:now];
    if(!self.carouselTracking)return; // preview can synchronously invalidate the target
    // Classify and estimate velocity in event time. Start visible motion
    // at delivery, so a busy main thread can't skip the entire coast.
    double displayedAt=fmax(now,CACurrentMediaTime());
    [self stopCarouselHoldTimer];self.carouselHoldDeadline=0;
    BOOL moved=self.carouselMoved||self.carouselPan.interrupted,precise=self.carouselScrubbing;
    BOOL same=[self carouselContactMatches]&&![self.state[@"scrubbing"] boolValue]&&![self.state[@"scrubSettling"] boolValue];
    NSInteger pressed=self.carouselPressedIndex;
    self.carouselTracking=NO;self.carouselMoved=NO;self.carouselPressedIndex=-1;
    self.carouselVideoID=nil;self.carouselDocumentToken=nil;
    // Learn from real stationary contact durations, not the classifier's
    // tap/hold decision. Do not train on scrolling or scrub movement.
    if(self.touchIdentity&&same&&pressed>=0&&!moved){BOOL prior=self.moved;self.moved=NO;[self observeTouch:now-self.inputBeganAt];self.moved=prior;}
    if(precise){
        double target=self.dragTime;NSString *gesture=self.scrubGesture?:NSUUID.UUID.UUIDString;
        self.carouselScrubbing=NO;self.dragging=NO;self.moved=NO;self.scrubGesture=nil;self.dragVideoID=nil;
        CBModeMotion expansion=self.carouselExpandMotion;
        double amount=cb_motion_value(expansion,displayedAt);
        cb_motion_target(&expansion,0,displayedAt,CB_CAROUSEL_EXPAND_SECONDS*sqrt(amount),self.reduceScrollMotion);
        self.carouselExpandMotion=expansion;
        self.carouselBrowseUntil=0;
        if(self.command&&same)self.command(@"scrubEnd",target,gesture);
        else if(self.command)self.command(@"scrubCancel",0,gesture);
    }else if(moved&&same&&self.carouselLength>NSWidth(self.carouselViewport)){
        CBCarouselPan pan=self.carouselPan;
        if(!self.reduceScrollMotion)
            cb_pan_release(&pan,NSWidth(self.carouselViewport),self.carouselLength,self.carouselOffset,now);
        if(pan.running)pan.released=displayedAt;
        self.carouselPan=pan;
        self.carouselBrowseUntil=pan.running?0:displayedAt+CB_CAROUSEL_BROWSE_SECONDS;
    }
    else {
        self.carouselBrowseUntil=0;
        if(!moved&&same&&self.command&&pressed>=0&&pressed<(NSInteger)self.carouselChapters.count&&x>=NSMinX(self.carouselViewport)&&x<NSMaxX(self.carouselViewport)){
            self.command(@"seek",[self.carouselChapters[(NSUInteger)pressed][@"start"] doubleValue],nil);
        }
    }
    self.needsDisplay=YES;[self updateFrameDriver:YES];
}
- (void)cancelCarouselInput {
    self.carouselPan=(CBCarouselPan){0};
    self.carouselWheel=(CBScrollWheel){0};
    [self stopCarouselHoldTimer];self.carouselHoldDeadline=0;
    self.carouselTracking=NO;self.carouselMoved=NO;self.carouselVideoID=nil;self.carouselDocumentToken=nil;self.carouselBrowseUntil=0;
    self.carouselScrubbing=NO;self.carouselPressedIndex=-1;self.carouselExpandedIndex=-1;self.carouselExpandMotion=(CBModeMotion){0};
}
- (BOOL)beginTitleAt:(CGFloat)x time:(double)now {
    CBWideLayout l=self.wideRenderedLayout;
    CBTitleScroll s=self.titleScroll;
    double length=[self modeTitleWidth:self.wideShownTitleKey.lastObject];
    if(!cb_title_begin(&s,l.titleWidth,length,x-l.titleX,now,
                       self.reduceScrollMotion))return NO;
    self.titleScroll=s;
    self.needsDisplay=YES;
    return YES;
}
- (void)moveTitleTo:(CGFloat)x release:(BOOL)release time:(double)now {
    CBTitleScroll s=self.titleScroll;
    if(self.reduceScrollMotion)cb_title_reduce_motion(&s,now);
    cb_title_move(&s,x-self.wideRenderedLayout.titleX,now);
    if(release){
        cb_title_end(&s,now);
        double displayedAt=fmax(now,CACurrentMediaTime());
        if(s.pan.running)s.pan.released=displayedAt;
        else s.returnAt=displayedAt+CB_CAROUSEL_BROWSE_SECONDS;
    }
    self.titleScroll=s;
    self.needsDisplay=YES;
}
- (double)wideOffsetForWidth:(double)width natural:(double)natural now:(double)now {
    CBTitleScroll s=self.titleScroll;
    BOOL coasting=s.pan.running;
    BOOL reduced=self.reduceScrollMotion;
    if(reduced)cb_title_reduce_motion(&s,now);
    if(s.manual&&fabs(width-s.view)>.001){
        // Keep the visible text position if the title column is still resizing.
        if(natural<=width+.5||width<=0)s=(CBTitleScroll){0};
        else{
            s.view=width;
            if(!s.tracking&&!s.pan.running){
                s.origin=cb_carousel_offset(width,natural,s.origin);
                s.x=cb_carousel_offset(width,natural,s.x);
            }
        }
    }
    cb_title_step(&s,now);
    if(coasting&&!s.pan.running)self.modeMarqueeAnimating=YES;
    if(!s.manual&&reduced){
        s=(CBTitleScroll){0};
    }else if(!s.manual){
        s.x=-cb_marquee_step(&s.saved,natural,width,now);
        if(s.saved.valid){
            if(s.saved.holdUntil>now)self.modeWakeAt=s.saved.holdUntil;
            else self.modeMarqueeAnimating=YES;
        }
    }else if(!s.tracking){
        if(s.pan.running||now>=s.returnAt)self.modeMarqueeAnimating=YES;
        else self.modeWakeAt=s.returnAt;
    }
    self.titleScroll=s;
    return -s.x;
}
// The two endpoints of a resize are constant even though the live track
// changes on every frame. Measure each first grapheme once per transition.
typedef struct {NSSize widths;CGFloat minimum;} CBWideLabelRange;
- (NSData *)labelRangesFor:(NSArray *)cs duration:(double)d spans:(NSSize)spans {
    if(self.wideLabelRanges&&NSEqualSizes(self.wideLabelSpans,spans))return self.wideLabelRanges;
    NSMutableData *data=[NSMutableData dataWithLength:cs.count*sizeof(CBWideLabelRange)];
    CBWideLabelRange *ranges=data.mutableBytes;
    double a=[cs.firstObject[@"start"] doubleValue],prev=a;
    double b=cs.count>1?[cs[1][@"start"] doubleValue]:d;
    for(NSUInteger i=0;i<cs.count;i++){
        double next=i+2<cs.count?[cs[i+2][@"start"] doubleValue]:d;
        NSString *title=CBCardTitle(cs,i,NO);
        ranges[i].minimum=title.length?[self bottomPrefixWidths:[title substringWithRange:[title rangeOfComposedCharacterSequenceAtIndex:0]]].width:INFINITY;
        ranges[i].widths=NSMakeSize(tb_segment(0,spans.width,d,a,b,prev,next).width,
                                    tb_segment(0,spans.height,d,a,b,prev,next).width);
        prev=a;a=b;b=next;
    }
    self.wideLabelSpans=spans;self.wideLabelRanges=data;
    return self.wideLabelRanges;
}
- (void)drawWideAt:(double)time duration:(double)d now:(double)now {
    CBWideLayout l=self.wideRenderedLayout;
    NSString *title=self.wideShownTitleKey.lastObject;
    NSSize size=[self modeTitleSize:title];
    double natural=ceil(size.width);
    double offset=[self wideOffsetForWidth:l.titleWidth natural:natural now:now];
    CBTextPosition position={offset,self.titleScroll.manual?1:cb_marquee_alpha(self.titleScroll.saved)};
    double labelAlpha=self.modeLabelAlpha;
    if(self.wideTitleFade.alpha>0&&labelAlpha>0){
        NSColor *color=[NSColor.whiteColor colorWithAlphaComponent:self.wideTitleFade.alpha*labelAlpha];
        double left=l.titleX+(self.resizingTrack?NSMinX(self.modeTrackRect)-l.trackX:0);
        CBModeDrawText(self,title,CBModeRect(left,0,l.titleWidth,NSHeight(self.bounds)),CBModeText(color),NO,size,position);
    }
    NSRect track=self.modeTrackRect;
    if(NSWidth(track)<8)return;
    [NSGraphicsContext saveGraphicsState];NSRectClip(track);
    double x=NSMinX(track)+tb_axis_left(),span=tb_axis_span(NSWidth(track)),y=11,playhead=x+span*time/d;
    NSArray *cs=[self visibleModeChapters];
    CBModeMotion clock=self.clockMotion;
    BOOL changingClock=cb_motion_active(clock,now)&&now>=clock.start;
    BOOL moving=changingClock||cb_track_moving(self.resizingTrack,self.wideFraction,self.dragging,self.wideMotion,now);
    // At a fixed width the two 5 pt bands reduce work from 12 chapters.
    // During a resize a fresh raster would be needed at each intermediate
    // width, so keep the small vector path until the track settles.
    BOOL cacheBars=cs.count>=24||(cs.count>=12&&!moving&&!self.resizingTrack);
    BOOL newGeometry=self.wideGeometryDuration!=d||self.wideGeometryChapters!=cs;
    if((newGeometry||!moving)&&self.wideLabelRanges)self.wideLabelRanges=nil;
    if(!self.wideGeometrySegments||!NSEqualRects(self.wideGeometryRect,track)||newGeometry){
        self.wideGeometryBars=cacheBars?nil:[NSBezierPath bezierPath];
        self.wideGeometrySegments=CBTrackSegments(cs,x,span,d,self.wideGeometryBars);
        self.wideGeometryMask=nil;
        self.wideGeometryRect=track;self.wideGeometryDuration=d;self.wideGeometryChapters=cs;
    }else if(cacheBars&&self.wideGeometryBars)self.wideGeometryBars=nil;
    [self measureTrackLabels:cs geometry:self.wideGeometrySegments moving:moving||self.resizingTrack];
    CBTrackLayout rows=self.trackLayout;
    if(rows.lift)CGContextTranslateCTM(NSGraphicsContext.currentContext.CGContext,0,rows.lift);
    const TBSegment *segments=self.wideGeometrySegments.bytes;
    NSBezierPath *bars=self.wideGeometryBars,*fill=bars?[NSBezierPath bezierPath]:nil;
    double full=NSWidth(self.bounds),clockWidth=self.modeClockWidth;
    BOOL morph=self.resizingTrack&&self.wideFraction<1;
    double firstTitle=changingClock&&!cb_motion_active(self.wideMotion,now)?l.titleWidth:self.wideMotion.from;
    double first=morph?full:cb_wide_layout(full,changingClock?clock.from:clockWidth,firstTitle).trackWidth;
    double last=cb_wide_layout(full,changingClock?clock.to:clockWidth,self.wideMotion.to).trackWidth;
    BOOL labels=self.trackHasLabels;
    const CBWideLabelRange *ranges=labels&&moving?[self labelRangesFor:cs duration:d spans:NSMakeSize(tb_axis_span(first),tb_axis_span(last))].bytes:NULL;
    NSUInteger active=self.resizingTrack?CBChapterIndex(cs,time):NSNotFound;
    BOOL cachedLabels=!labels||(!moving&&!self.resizingTrack&&[self drawLabelStrip:cs geometry:self.wideGeometrySegments excluding:-1 and:-1]);
    for(NSUInteger i=0;i<cs.count;i++){
        TBSegment seg=segments[i];
        if(cachedLabels&&(!fill||seg.left>playhead))break;
        if(seg.width<=0)continue;
        double filled=tb_segment_fill(seg,playhead);
        if(fill&&filled>0)[fill appendBezierPathWithRoundedRect:CBModeRect(seg.left,y,filled,5) xRadius:2 yRadius:2];
        if(!cachedLabels){
            if(ranges&&seg.width<ranges[i].minimum)continue;
            double alpha=i==active?labelAlpha:1;
            NSSize widths=ranges?ranges[i].widths:NSZeroSize;
            if(ranges&&fmin(widths.width,widths.height)<ranges[i].minimum){
                double ramp=fmin(2,fmax(widths.width,widths.height)-ranges[i].minimum);
                if(ramp>0)alpha*=cb_label_ease((seg.width-ranges[i].minimum)/ramp);
            }
            [self drawBottomLabel:CBCardTitle(cs,i,NO) inRect:CBModeRect(seg.left,0,seg.width,10) alpha:alpha moving:moving widths:widths];
        }
    }
    if(!self.hideHeatmap&&self.heatImage)[self drawWideHeatInRect:CBModeRect(x,y+7,span,rows.heatHeight) resizingClock:changingClock&&!self.resizingTrack];
    BOOL transient=moving||self.resizingTrack;
    [self drawTrackInRect:CBModeRect(x,y,span,5) geometry:self.wideGeometrySegments bars:bars time:time transient:transient];
    if(fill){
        [[NSColor colorWithWhite:.88 alpha:1] setFill];[fill fill];
    }else{
        [self drawProgress:self.wideGeometrySegments at:playhead transient:transient];
    }
    [NSColor.whiteColor setFill];[[NSBezierPath bezierPathWithOvalInRect:CBModeRect(NSMinX(track)+tb_playhead_left(playhead-NSMinX(track),NSWidth(track)),y-1,7,7)] fill];
    [NSGraphicsContext restoreGraphicsState];
}
// The static render plane is opaque black. Fade the composed cards (including
// their text and playback fill) into that background, never the adjacent clock.
static void CBModeDrawCarouselEdges(NSRect viewport,CBCarouselEdges edges){
    if(edges.width<=0||(edges.leftAlpha<=0&&edges.rightAlpha<=0))return;
    // The viewport is already clipped. Reuse a single gradient in either
    // direction at full opacity. During fades preserve AppKit's original
    // interpolation of the translucent endpoints.
    if((edges.leftAlpha==0||edges.leftAlpha==1)&&(edges.rightAlpha==0||edges.rightAlpha==1)){
        static CGGradientRef edge;
        static dispatch_once_t once;
        dispatch_once(&once,^{
            CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
            CGFloat colors[]={0,0,0,1,0,0,0,0};
            edge=CGGradientCreateWithColorComponents(space,colors,NULL,2);
            CGColorSpaceRelease(space);
        });
        CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
        if(edge&&ctx){
            CGFloat l=NSMinX(viewport),r=NSMaxX(viewport);
            if(edges.leftAlpha>0)CGContextDrawLinearGradient(ctx,edge,CGPointMake(l,0),CGPointMake(l+edges.width,0),0);
            if(edges.rightAlpha>0)CGContextDrawLinearGradient(ctx,edge,CGPointMake(r,0),CGPointMake(r-edges.width,0),0);
            return;
        }
    }
    if(edges.leftAlpha>0){
        NSGradient *gradient=[[NSGradient alloc] initWithStartingColor:[NSColor colorWithWhite:0 alpha:edges.leftAlpha] endingColor:[NSColor colorWithWhite:0 alpha:0]];
        [gradient drawInRect:CBModeRect(NSMinX(viewport),NSMinY(viewport),edges.width,NSHeight(viewport)) angle:0];
    }
    if(edges.rightAlpha>0){
        NSGradient *gradient=[[NSGradient alloc] initWithStartingColor:[NSColor colorWithWhite:0 alpha:0] endingColor:[NSColor colorWithWhite:0 alpha:edges.rightAlpha]];
        [gradient drawInRect:CBModeRect(NSMaxX(viewport)-edges.width,NSMinY(viewport),edges.width,NSHeight(viewport)) angle:0];
    }
}
- (void)drawCarouselAt:(double)time duration:(double)d now:(double)now {
    NSRect viewport=self.carouselViewport;
    if(NSIsEmptyRect(viewport)||!self.carouselGeometry.length)return;
    BOOL reduced=self.reduceScrollMotion;
    const CBCardGeometry *cards=self.carouselGeometry.bytes;NSArray *cs=self.carouselChapters;
    const NSSize *sizes=self.carouselTitleSizes.bytes;
    [NSGraphicsContext saveGraphicsState];NSRectClip(viewport);
    double expansion=self.carouselExpandedIndex>=0?cb_motion_value(self.carouselExpandMotion,now):0;
    double h=fmin(24,NSHeight(viewport)),y=(NSHeight(viewport)-h)*.5;
    NSDictionary *light=CBModeText(NSColor.whiteColor),*dark=CBModeText([NSColor colorWithWhite:.08 alpha:1]);
    NSUInteger first=cb_first_card_after(cards,cs.count,NSMinX(viewport)-self.carouselOffset);
    for(NSUInteger i=first;i<cs.count;i++){
        double x=cards[i].left+self.carouselOffset,w=cards[i].width;
        if(x>=NSMaxX(viewport))break;
        if((NSInteger)i==self.carouselExpandedIndex&&expansion>0)continue;
        if(w<=0)continue;
        if(expansion>0){
            [NSGraphicsContext saveGraphicsState];
            CGContextSetAlpha(NSGraphicsContext.currentContext.CGContext,1-expansion);
        }
        NSRect r=CBModeRect(x,y,w,h);
        NSBezierPath *shape=[NSBezierPath bezierPathWithRoundedRect:r xRadius:5 yRadius:5];
        [[NSColor colorWithWhite:.22 alpha:1] setFill];[shape fill];
        NSString *title=CBCardTitle(cs,i,YES);
        NSRect label=NSInsetRect(r,fmin(8,w*.25),0);
        NSSize size=sizes[i];
        double natural=ceil(size.width);
        CBTextPosition position=reduced||natural<=NSWidth(label)+.5?(CBTextPosition){0,1}:[self marqueePositionFor:@[@(i),title] natural:natural width:NSWidth(label) now:now];
        double progress=cb_carousel_fill_progress(cards[i],self.carouselFillEdge);
        // An opaque, completed card completely covers the light text.
        if(progress<1||expansion>0)CBModeDrawText(self,title,label,light,YES,size,position);
        if(progress>0){
            [NSGraphicsContext saveGraphicsState];[shape addClip];NSRectClip(CBModeRect(x,y,w*progress,h));
            [[NSColor colorWithWhite:.94 alpha:1] setFill];NSRectFill(r);
            CBModeDrawText(self,title,label,dark,YES,size,position);
            [NSGraphicsContext restoreGraphicsState];
        }
        if(expansion>0)[NSGraphicsContext restoreGraphicsState];
    }
    if(expansion<1){
        CBCarouselEdges edges=self.carouselEdges;
        edges.leftAlpha*=1-expansion;edges.rightAlpha*=1-expansion;
        CBModeDrawCarouselEdges(viewport,edges);
    }
    if(self.carouselExpandedIndex>=0&&self.carouselExpandedIndex<(NSInteger)cs.count&&expansion>0){
        NSUInteger i=(NSUInteger)self.carouselExpandedIndex;
        double x=(cards[i].left+self.carouselOffset)*(1-expansion);
        double w=cards[i].width+(NSWidth(viewport)-cards[i].width)*expansion;
        NSRect r=CBModeRect(x,y,w,h);
        NSBezierPath *shape=[NSBezierPath bezierPathWithRoundedRect:r xRadius:5 yRadius:5];
        [[NSColor colorWithWhite:.22 alpha:1] setFill];[shape fill];
        NSString *title=CBCardTitle(cs,i,YES);NSRect label=NSInsetRect(r,fmin(8,w*.25),0);
        NSSize size=sizes[i];
        double natural=ceil(size.width),progress=cb_card_progress(time,self.carouselScrubStart,self.carouselScrubEnd);
        CBTextPosition position=reduced||natural<=NSWidth(label)+.5?(CBTextPosition){0,1}:[self marqueePositionFor:@[@(i),title] natural:natural width:NSWidth(label) now:now];
        if(progress<1)CBModeDrawText(self,title,label,light,YES,size,position);
        if(progress>0){
            [NSGraphicsContext saveGraphicsState];[shape addClip];NSRectClip(CBModeRect(x,y,w*progress,h));
            [[NSColor colorWithWhite:.94 alpha:1] setFill];NSRectFill(r);CBModeDrawText(self,title,label,dark,YES,size,position);
            [NSGraphicsContext restoreGraphicsState];
        }
        [NSGraphicsContext saveGraphicsState];[shape addClip];
        [[NSColor colorWithWhite:1 alpha:expansion] setFill];
        NSRectFill(CBModeRect(x+fmax(0,fmin(w-1.5,w*progress-.75)),y,1.5,h));
        [NSGraphicsContext restoreGraphicsState];
    }
    [NSGraphicsContext restoreGraphicsState];
}
- (void)drawWaitingLabel {
    NSDictionary *style=CBModeText(NSColor.whiteColor);
    NSString *text=CBFitTitle(NSLocalizedString(@"YouTube · waiting",nil),NSWidth(self.bounds),style);
    CGFloat y=NSMidY(self.bounds)-[text sizeWithAttributes:style].height*.5;
    [text drawAtPoint:NSMakePoint(0,y) withAttributes:style];
}
- (void)drawAlternateMode {
    [[NSColor clearColor] setFill];NSRectFillUsingOperation(self.bounds,NSCompositingOperationCopy);
    double d=[self.state[@"duration"] doubleValue],w=NSWidth(self.bounds),h=NSHeight(self.bounds);
    if(w<8||h<=0||d<=0){[self stopFrameDriver];if(w>=8&&h>0)[self drawWaitingLabel];return;}
    double now=CACurrentMediaTime(),t=[self displayTimeAt:now];
    [self updateAlternateLayoutAt:now time:t];
    if(!self.modeMarquees)self.modeMarquees=[NSMutableDictionary dictionary];
    if(!self.modeMarqueeVisible)self.modeMarqueeVisible=[NSMutableSet set];
    [self.modeMarqueeVisible removeAllObjects];self.modeMarqueeAnimating=NO;self.modeWakeAt=0;
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
    if(self.contentFade>0){
        CGContextSaveGState(ctx);
        CGContextSetAlpha(ctx,1-self.contentFade);
        CGContextBeginTransparencyLayer(ctx,NULL);
    }
    if(self.renderedMode==CB_MODE_WIDE)[self drawWideAt:t duration:d now:now];else [self drawCarouselAt:t duration:d now:now];
    if(self.contentFade>0){
        CGContextEndTransparencyLayer(ctx);
        CGContextRestoreGState(ctx);
    }
    // Reset a title after it leaves the screen, and bound retained state to
    // visible cards. Both color passes use the exact same sampled offset.
    for(NSArray *key in self.modeMarquees.allKeys)if(![self.modeMarqueeVisible containsObject:key])[self.modeMarquees removeObjectForKey:key];
    NSString *clock=[self clockAt:t duration:d total:self.modeClockTotal];
    double cw=fmin(w,self.modeClockWidths.host);
    double shift=self.resizingTrack?round((1-self.wideFraction)*(self.modeClockWidth+CB_CONTROL_GAP)):0;
    [self drawClockLabel:clock rect:CBModeRect(w-cw+shift,0,cw,h) attributes:CBModeClock() alpha:self.modeLabelAlpha upper:NO];
    BOOL advancing=![self.state[@"paused"] boolValue]&&![self.state[@"seeking"] boolValue]&&(!self.state[@"advancing"]||[self.state[@"advancing"] boolValue])&&[self.state[@"rate"] doubleValue]!=0&&t<d;
    BOOL animate=self.renderedMode==CB_MODE_WIDE?(cb_wide_fade_active(self.wideTitleFade)||(!self.dragging&&cb_motion_active(self.wideMotion,now))):(cb_motion_active(self.carouselMotion,now)||cb_motion_active(self.carouselExpandMotion,now)||cb_carousel_fill_active(self.carouselFill,now)||cb_carousel_edges_active(self.carouselEdgeState));
    // Contact alone is not motion. Input invalidates the view when it moves,
    // and the independent hold timer still activates chapter-local scrubbing.
    // Inertia, an expanding card or a spring may end during this very
    // frame. Give a pending format change its first free layout pass.
    BOOL released=self.modeClockHeld&&![self holdsClockLayout];
    BOOL resizingClock=cb_motion_active(self.clockMotion,now);
    BOOL continuous=self.clockFading||resizingClock||released||
        animate||self.carouselPan.running||self.modeMarqueeAnimating||tb_scrub_blend_active(self.browserScrubBlend,now);
    if(self.carouselBrowseUntil>now&&(self.modeWakeAt<=0||self.carouselBrowseUntil<self.modeWakeAt))self.modeWakeAt=self.carouselBrowseUntil;
    double speed=0,end=d;
    // A browser preview or pending seek owns the position until playback resumes.
    if(!continuous && advancing && !self.dragging && !self.pendingSeek && !self.carouselScrubbing &&
       ![self.state[@"scrubbing"] boolValue] && ![self.state[@"scrubSettling"] boolValue]){
        NSArray *chapters=[self visibleModeChapters];
        NSUInteger i=CBChapterIndex(chapters,t);
        end=i+1<chapters.count?[chapters[i+1][@"start"] doubleValue]:d;
        speed=tb_axis_span(NSWidth(self.modeTrackRect))/d;
        if(self.renderedMode==CB_MODE_CAROUSEL){
            const CBCardGeometry *cards=self.carouselGeometry.bytes;
            double start=[chapters[i][@"start"] doubleValue];
            speed=cards[i].width/fmax(.001,end-start);
        }
    }
    [self scheduleFrameAt:now continuous:continuous time:t pointsPerSecond:speed chapterEnd:end];
}
@end
