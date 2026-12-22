#import <os/log.h>
#import "timeline.h"
#import "time_format.h"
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
static NSUInteger CBActive(NSArray *chapters,double t){
    if(!chapters.count)return NSNotFound;
    NSUInteger lo=0,hi=chapters.count;
    while(lo+1<hi){NSUInteger mid=lo+(hi-lo)/2;if([chapters[mid][@"start"] doubleValue]<=t)lo=mid;else hi=mid;}
    return lo;
}
static NSArray *CBModeChapters(NSDictionary *state){
    NSArray *cs=state[@"chapters"];return cs.count?cs:@[@{@"start":@0,@"title":@""}];
}
static NSString *CBCardTitle(NSArray *chapters,NSUInteger i,BOOL fallback){
    NSString *t=chapters[i][@"title"];if(t.length)return t;
    return fallback?(chapters.count==1?NSLocalizedString(@"Video", nil):[NSString stringWithFormat:NSLocalizedString(@"Chapter %lu", nil),(unsigned long)i+1]):@"";
}
static void CBModeDrawText(NSString *title,NSRect r,NSDictionary *attr,BOOL center,BOOL fade,CGFloat natural,double offset){
    if(!title.length||NSWidth(r)<=0||NSHeight(r)<=0)return;
    NSSize size=[title sizeWithAttributes:attr];
    // Draw the original string at its original font size. The clip and
    // destination-in gradient hide overflow without an ellipsis.
    BOOL overflow=natural>NSWidth(r)+.5;
    [NSGraphicsContext saveGraphicsState];NSRectClip(r);
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
    BOOL mask=fade&&overflow&&ctx;
    if(mask)CGContextBeginTransparencyLayer(ctx,NULL);
    double left=NSMinX(r)+(center&&!overflow?fmax(0,(NSWidth(r)-size.width)*.5):0)-(overflow?offset:0);
    [title drawAtPoint:NSMakePoint(left,NSMidY(r)-size.height*.5) withAttributes:attr];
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
@implementation Timeline (DisplayModes)
- (void)resetModeLayout {
    [self cancelCarouselInput];
    self.wideMotion=(CBModeMotion){0};self.carouselMotion=(CBModeMotion){0};
    self.carouselFill=(CBCarouselFill){0};self.carouselFillEdge=0;
    self.carouselEdgeState=(CBCarouselEdgeState){0};self.carouselEdges=(CBCarouselEdges){0};
    self.modeTrackRect=NSZeroRect;self.modeInputRect=NSZeroRect;self.carouselViewport=NSZeroRect;
    self.wideRenderedLayout=(CBWideLayout){0};
    self.titleScroll=(CBTitleScroll){0};
    self.wideTitleFade=(CBWideFade){0};self.wideShownTitleKey=nil;
    self.wideGeometryChapters=nil;self.wideGeometrySegments=nil;self.wideGeometryMask=nil;self.wideGeometryBars=nil;
    self.carouselChapters=nil;self.carouselGeometry=nil;self.carouselLength=0;self.carouselCachedWidth=0;
    self.carouselOffset=0;self.carouselActive=-1;self.carouselBrowseUntil=0;
    self.carouselTracking=NO;self.carouselMoved=NO;self.carouselVideoID=nil;self.carouselDocumentToken=nil;
    self.modeClockTotal=nil;self.modeClockWidth=0;self.modeClockDuration=0;
    [self.modeTitleWidths removeAllObjects];[self.modeMarquees removeAllObjects];[self.modeMarqueeVisible removeAllObjects];self.modeMarqueeAnimating=NO;
}
- (double)marqueeOffsetFor:(NSArray *)key natural:(double)natural width:(double)width now:(double)now {
    if(width<=0||natural-width<=.5){[self.modeMarquees removeObjectForKey:key];return 0;}
    [self.modeMarqueeVisible addObject:key];
    CBMarquee m={0};NSValue *saved=self.modeMarquees[key];
    if(saved)[saved getValue:&m size:sizeof(m)];
    double offset=cb_marquee_step(&m,natural,width,now);
    if(m.holdUntil>now){if(self.modeWakeAt<=0||m.holdUntil<self.modeWakeAt)self.modeWakeAt=m.holdUntil;}
    else self.modeMarqueeAnimating=YES;
    self.modeMarquees[key]=[NSValue valueWithBytes:&m objCType:@encode(CBMarquee)];
    return offset;
}
- (CGFloat)modeTitleWidth:(NSString *)text {
    if(!text.length)return 0;
    if(!self.modeTitleWidths){self.modeTitleWidths=[NSCache new];self.modeTitleWidths.countLimit=512;}
    NSNumber *cached=[self.modeTitleWidths objectForKey:text];if(cached)return cached.doubleValue;
    double w=ceil([text sizeWithAttributes:CBModeText(NSColor.whiteColor)].width);
    [self.modeTitleWidths setObject:@(w) forKey:text];return w;
}
- (NSString *)wideTitleAt:(double)t {
    NSArray *cs=CBModeChapters(self.state);NSUInteger i=CBActive(cs,t);
    NSString *title=CBCardTitle(cs,i,NO);
    if(!title.length&&!self.dragging&&!self.pendingSeek&&![self.state[@"scrubbing"] boolValue]&&![self.state[@"scrubSettling"] boolValue]){
        id index=self.state[@"diagnostics"][@"activeIndex"],candidate=self.state[@"diagnostics"][@"activeTitle"];
        if([index isKindOfClass:NSNumber.class]&&[index unsignedIntegerValue]==i&&[candidate isKindOfClass:NSString.class])title=candidate;
    }
    return title;
}
- (void)updateAlternateLayoutAt:(double)now time:(double)time {
    double d=[self.state[@"duration"] doubleValue],w=NSWidth(self.bounds),h=NSHeight(self.bounds);
    if(d<=0||w<=0||h<=0)return;
    uint64_t duration=cb_clock_seconds(d);
    if(!self.modeClockTotal||self.modeClockDuration!=duration){
        self.modeClockDuration=duration;self.modeClockTotal=CBModeFormat(d,d);
        NSString *max=[NSString stringWithFormat:@"−%@ / %@",self.modeClockTotal,self.modeClockTotal];
        self.modeClockWidth=ceil([max sizeWithAttributes:CBModeClock()].width)+2;
    }
    double clock=fmin(w,self.modeClockWidth);
    if(self.renderedMode==CB_MODE_WIDE){
        // Exchange only at zero alpha; use the latest request rather than
        // queueing intermediate chapters during a seek.
        NSArray *requested=@[@(CBActive(CBModeChapters(self.state),time)),[self wideTitleAt:time]?:@""];
        CBWideFade fade=self.wideTitleFade;
        if(cb_wide_fade_step(&fade,[self.wideShownTitleKey isEqualToArray:requested],now)){
            self.titleScroll=(CBTitleScroll){0};
            self.wideShownTitleKey=requested;
            [self.modeMarquees removeAllObjects];
        }
        self.wideTitleFade=fade;
        // Freeze the actual displayed mapping for the entire touch gesture.
        if(self.dragging&&!NSIsEmptyRect(self.modeInputRect))return;
        double desired=cb_wide_title_target(w,clock,[self modeTitleWidth:self.wideShownTitleKey.lastObject]);
        CBModeMotion m=self.wideMotion;cb_motion_target(&m,desired,now,CB_WIDE_RESIZE_SECONDS,false);self.wideMotion=m;
        CBWideLayout layout=cb_wide_layout(w,clock,cb_motion_value(m,now));self.wideRenderedLayout=layout;
        // Interpolate both edges, then rebuild segments at the live width.
        double f=self.resizingTrack?self.wideFraction:1;
        self.modeTrackRect=CBModeRect(layout.trackX*f,0,w+(layout.trackWidth-w)*f,h);
        return;
    }
    if(self.renderedMode!=CB_MODE_CAROUSEL)return;
    double viewport=cb_wide_available(w,clock);
    self.carouselViewport=CBModeRect(0,0,viewport,h);
    NSArray *cs=CBModeChapters(self.state);
    BOOL rebuilt=!self.carouselGeometry||![self.carouselChapters isEqualToArray:cs]||fabs(self.carouselCachedWidth-viewport)>.001;
    if(rebuilt){
        if(self.carouselPan.running){
            self.carouselPan=(CBCarouselPan){0};
            self.carouselBrowseUntil=now+CB_CAROUSEL_BROWSE_SECONDS;
        }
        NSMutableData *geometry=[NSMutableData dataWithLength:cs.count*sizeof(CBCardGeometry)];
        CBCardGeometry *cards=geometry.mutableBytes;
        double x=0;
        for(NSUInteger i=0;i<cs.count;i++){
            NSString *title=CBCardTitle(cs,i,YES);
            double width=cb_carousel_card_width(viewport,[self modeTitleWidth:title]);
            cards[i]=(CBCardGeometry){x,width};x+=width+(i+1<cs.count?5:0);
        }
        self.carouselGeometry=geometry;self.carouselChapters=cs;self.carouselCachedWidth=viewport;self.carouselLength=x;
        // Clamp the browsed offset to the rebuilt geometry without forcing
        // the active chapter back to center before the user's dwell expires.
        if(self.carouselBrowseUntil>now){CBModeMotion held=self.carouselMotion;cb_motion_target(&held,cb_carousel_offset(viewport,x,self.carouselOffset),now,0,true);self.carouselMotion=held;}
    }
    NSUInteger i=CBActive(cs,time);const CBCardGeometry *cards=self.carouselGeometry.bytes;
    double desired=cb_carousel_center(viewport,self.carouselLength,cards[i].left+cards[i].width*.5);
    if(self.carouselExpandedIndex>=0&&!self.carouselScrubbing&&!cb_motion_active(self.carouselExpandMotion,now)){self.carouselExpandedIndex=-1;self.carouselExpandMotion=(CBModeMotion){0};}
    self.carouselActive=(NSInteger)i;
    double a=[cs[i][@"start"] doubleValue],b=i+1<cs.count?[cs[i+1][@"start"] doubleValue]:d;
    double edge=cards[i].left+cards[i].width*cb_card_progress(time,a,b);
    CBCarouselFill fill=self.carouselFill;
    self.carouselFillEdge=cb_carousel_fill_step(&fill,edge,(long)i,now,rebuilt||self.carouselScrubbing||self.carouselExpandedIndex>=0||[self.state[@"scrubbing"] boolValue]||[self.state[@"scrubSettling"] boolValue]);
    self.carouselFill=fill;
    CBModeMotion m=self.carouselMotion;
    CBCarouselPan pan=self.carouselPan;
    if(pan.running){
        double offset=cb_pan_value(&pan,viewport,self.carouselLength,now);
        self.carouselPan=pan;
        cb_motion_target(&m,offset,now,0,true);
        if(!pan.running)self.carouselBrowseUntil=now+CB_CAROUSEL_BROWSE_SECONDS;
    }else if(self.carouselLength<=viewport){
        self.carouselBrowseUntil=0;cb_motion_target(&m,desired,now,0,true);
    }else if(!self.carouselTracking&&self.carouselExpandedIndex<0){
        if(now>=self.carouselBrowseUntil){
            self.carouselBrowseUntil=0;cb_motion_target(&m,desired,now,CB_CAROUSEL_SLIDE_SECONDS,rebuilt);
        }
    }
    self.carouselMotion=m;
    double position=cb_motion_value(m,now);
    self.carouselOffset=(pan.running||self.carouselTracking)?position:cb_carousel_offset(viewport,self.carouselLength,position);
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
- (BOOL)beginCarouselAt:(CGFloat)x {
    double now=CACurrentMediaTime();
    if(self.carouselTracking||self.carouselScrubbing)return NO;
    if(self.carouselExpandedIndex>=0&&cb_motion_active(self.carouselExpandMotion,now))return NO;
    if(NSIsEmptyRect(self.carouselViewport)||self.carouselExpandedIndex>=0)[self updateAlternateLayoutAt:now time:[self displayTimeAt:now]];
    if(!isfinite(x)||x<NSMinX(self.carouselViewport)||x>=NSMaxX(self.carouselViewport)||NSIsEmptyRect(self.carouselViewport)||!self.carouselGeometry.length||[self.state[@"scrubbing"] boolValue]||[self.state[@"scrubSettling"] boolValue])return NO;
    [self expireTouchLearning];self.inputBeganAt=now;
    self.carouselPan=(CBCarouselPan){.sampleTime=now,.sampleX=self.carouselOffset,.interrupted=self.carouselPan.running};
    self.moved=NO;self.carouselTracking=YES;self.carouselMoved=NO;self.carouselOriginX=x;self.carouselOriginOffset=self.carouselOffset;
    self.carouselVideoID=self.state[@"id"];self.carouselDocumentToken=self.state[@"documentToken"];
    self.carouselPressedIndex=cb_card_at(self.carouselGeometry.bytes,self.carouselChapters.count,x-self.carouselOffset);
    CBModeMotion m=self.carouselMotion;cb_motion_target(&m,self.carouselOffset,now,0,true);self.carouselMotion=m;
    self.carouselBrowseUntil=0;
    [self stopCarouselHoldTimer];
    if(self.carouselPressedIndex>=0&&!self.carouselPan.interrupted){
        TBTouchModel model=self.touchModel;
        double threshold=self.touchIdentity?tb_touch_threshold(&model):TB_LONG_PRESS_SECONDS;
        self.carouselHoldDeadline=now+threshold;
        if([NSProcessInfo.processInfo.arguments containsObject:@"--verbose"])os_log(OS_LOG_DEFAULT,"input carousel hold armed index=%ld threshold=%.1fms",(long)self.carouselPressedIndex,threshold*1000);
        __weak Timeline *weakSelf=self;
        NSTimer *timer=[NSTimer timerWithTimeInterval:threshold repeats:NO block:^(NSTimer *timer){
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
    [self stopCarouselHoldTimer];self.carouselHoldDeadline=0;
    NSInteger index=self.carouselPressedIndex;
    if(index<0||index>=(NSInteger)self.carouselChapters.count||![self carouselContactMatches]||[self.state[@"scrubbing"] boolValue]||[self.state[@"scrubSettling"] boolValue])return;
    double d=[self.state[@"duration"] doubleValue];
    double a=[self.carouselChapters[(NSUInteger)index][@"start"] doubleValue];
    double b=index+1<(NSInteger)self.carouselChapters.count?[self.carouselChapters[(NSUInteger)index+1][@"start"] doubleValue]:d;
    if(b<=a||NSWidth(self.carouselViewport)<8)return;
    self.carouselScrubStart=a;self.carouselScrubEnd=b;self.carouselExpandedIndex=index;self.carouselScrubbing=YES;
    if([NSProcessInfo.processInfo.arguments containsObject:@"--verbose"])os_log(OS_LOG_DEFAULT,"input carousel hold activated index=%ld start=%.3f end=%.3f",(long)index,a,b);
    self.scrubGesture=nil;self.lastScrubSend=0;self.dragVideoID=self.carouselVideoID;
    self.dragging=YES;self.moved=YES;
    self.dragTime=cb_chapter_seek(self.carouselOriginX,NSWidth(self.carouselViewport),a,b,index+1<(NSInteger)self.carouselChapters.count);
    CBModeMotion expansion={0};cb_motion_target(&expansion,0,now,0,true);cb_motion_target(&expansion,1,now,CB_CAROUSEL_EXPAND_SECONDS,false);self.carouselExpandMotion=expansion;
    self.needsDisplay=YES;[self updateTimeFadeTimer:YES];[self sendScrubPreview];
}
- (void)moveCarouselTo:(CGFloat)x {
    if(!self.carouselTracking||!isfinite(x))return;
    double now=CACurrentMediaTime();
    if(!self.carouselMoved&&!self.carouselScrubbing)[self activateCarouselHoldAt:now];
    if(self.carouselScrubbing){
        if(fabs(x-self.carouselOriginX)>=5)self.carouselMoved=YES;
        self.dragTime=cb_chapter_seek(x,NSWidth(self.carouselViewport),self.carouselScrubStart,self.carouselScrubEnd,self.carouselExpandedIndex+1<(NSInteger)self.carouselChapters.count);
        self.needsDisplay=YES;[self sendScrubPreview];return;
    }
    if(fabs(x-self.carouselOriginX)>=5){self.carouselMoved=YES;[self stopCarouselHoldTimer];self.carouselHoldDeadline=0;}
    if(!self.carouselMoved)return;
    double v=NSWidth(self.carouselViewport);
    if(self.carouselLength<=v)return;
    double dx=x-self.carouselOriginX;
    self.carouselOffset=NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion?
        cb_carousel_offset(v,self.carouselLength,self.carouselOriginOffset+dx):
        cb_pan_drag(v,self.carouselLength,self.carouselOriginOffset,dx);
    CBCarouselPan pan=self.carouselPan;
    cb_pan_sample(&pan,self.carouselOffset,now);self.carouselPan=pan;
    CBModeMotion m=self.carouselMotion;cb_motion_target(&m,self.carouselOffset,now,0,true);self.carouselMotion=m;
    self.needsDisplay=YES;
}
- (void)endCarouselAt:(CGFloat)x {
    if(!self.carouselTracking)return;
    if(!isfinite(x)){[self cancelInput];return;}
    [self moveCarouselTo:x];
    if(!self.carouselTracking)return; // preview can synchronously invalidate the target
    [self stopCarouselHoldTimer];self.carouselHoldDeadline=0;
    BOOL moved=self.carouselMoved||self.carouselPan.interrupted,precise=self.carouselScrubbing;
    BOOL same=[self carouselContactMatches]&&![self.state[@"scrubbing"] boolValue]&&![self.state[@"scrubSettling"] boolValue];
    NSInteger pressed=self.carouselPressedIndex;
    self.carouselTracking=NO;self.carouselMoved=NO;self.carouselPressedIndex=-1;
    self.carouselVideoID=nil;self.carouselDocumentToken=nil;
    double now=CACurrentMediaTime();
    // Learn from real stationary contact durations, not the classifier's
    // tap/hold decision. Do not train on scrolling or scrub movement.
    if(self.touchIdentity&&same&&pressed>=0&&!moved){BOOL prior=self.moved;self.moved=NO;[self observeTouch:now-self.inputBeganAt];self.moved=prior;}
    if(precise){
        double target=self.dragTime;NSString *gesture=self.scrubGesture?:NSUUID.UUID.UUIDString;
        self.carouselScrubbing=NO;self.dragging=NO;self.moved=NO;self.scrubGesture=nil;self.dragVideoID=nil;
        CBModeMotion expansion=self.carouselExpandMotion;cb_motion_target(&expansion,0,now,CB_CAROUSEL_EXPAND_SECONDS,false);self.carouselExpandMotion=expansion;
        self.carouselBrowseUntil=0;
        if(self.command&&same)self.command(@"scrubEnd",target,gesture);
        else if(self.command)self.command(@"scrubCancel",0,gesture);
    }else if(moved&&same&&self.carouselLength>NSWidth(self.carouselViewport)){
        CBCarouselPan pan=self.carouselPan;
        if(!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion)
            cb_pan_release(&pan,NSWidth(self.carouselViewport),self.carouselLength,self.carouselOffset,now);
        self.carouselPan=pan;
        self.carouselBrowseUntil=pan.running?0:now+CB_CAROUSEL_BROWSE_SECONDS;
    }
    else {
        self.carouselBrowseUntil=0;
        if(!moved&&same&&self.command&&pressed>=0&&pressed<(NSInteger)self.carouselChapters.count&&x>=NSMinX(self.carouselViewport)&&x<NSMaxX(self.carouselViewport)){
            self.command(@"seek",[self.carouselChapters[(NSUInteger)pressed][@"start"] doubleValue],nil);
        }
    }
    self.needsDisplay=YES;[self updateTimeFadeTimer:YES];
}
- (void)cancelCarouselInput {
    self.carouselPan=(CBCarouselPan){0};
    [self stopCarouselHoldTimer];self.carouselHoldDeadline=0;
    self.carouselTracking=NO;self.carouselMoved=NO;self.carouselVideoID=nil;self.carouselDocumentToken=nil;self.carouselBrowseUntil=0;
    self.carouselScrubbing=NO;self.carouselPressedIndex=-1;self.carouselExpandedIndex=-1;self.carouselExpandMotion=(CBModeMotion){0};
}
- (BOOL)beginTitleAt:(CGFloat)x {
    CBWideLayout l=self.wideRenderedLayout;
    CBTitleScroll s=self.titleScroll;
    double length=[self modeTitleWidth:self.wideShownTitleKey.lastObject];
    if(!cb_title_begin(&s,l.titleWidth,length,x-l.titleX,CACurrentMediaTime(),
                       NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion))return NO;
    self.titleScroll=s;
    self.needsDisplay=YES;
    return YES;
}
- (void)moveTitleTo:(CGFloat)x release:(BOOL)release {
    CBTitleScroll s=self.titleScroll;
    double now=CACurrentMediaTime();
    cb_title_move(&s,x-self.wideRenderedLayout.titleX,now);
    if(release)cb_title_end(&s,now);
    self.titleScroll=s;
    self.needsDisplay=YES;
}
- (double)wideOffsetForWidth:(double)width natural:(double)natural now:(double)now {
    CBTitleScroll s=self.titleScroll;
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
    if(!s.manual){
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
- (void)drawWideAt:(double)time duration:(double)d now:(double)now {
    CBWideLayout l=self.wideRenderedLayout;
    NSString *title=self.wideShownTitleKey.lastObject;
    double natural=[self modeTitleWidth:title];
    double offset=[self wideOffsetForWidth:l.titleWidth natural:natural now:now];
    double labelAlpha=self.modeLabelAlpha;
    if(self.wideTitleFade.alpha>0&&labelAlpha>0){
        NSColor *color=[NSColor.whiteColor colorWithAlphaComponent:self.wideTitleFade.alpha*labelAlpha];
        CBModeDrawText(title,CBModeRect(l.titleX,0,l.titleWidth,NSHeight(self.bounds)),CBModeText(color),NO,YES,natural,offset);
    }
    NSRect track=self.modeTrackRect;
    if(NSWidth(track)<8)return;
    [NSGraphicsContext saveGraphicsState];NSRectClip(track);
    double x=NSMinX(track)+tb_axis_left(),span=tb_axis_span(NSWidth(track)),y=11,playhead=x+span*time/d;
    NSArray *cs=CBModeChapters(self.state);
    if(!self.wideGeometrySegments||!NSEqualRects(self.wideGeometryRect,track)||self.wideGeometryDuration!=d||![self.wideGeometryChapters isEqualToArray:cs]){
        NSMutableData *data=[NSMutableData dataWithLength:cs.count*sizeof(TBSegment)];
        TBSegment *segments=data.mutableBytes;
        NSBezierPath *mask=[NSBezierPath bezierPath],*bars=[NSBezierPath bezierPath];
        for(NSUInteger i=0;i<cs.count;i++){
            double a=[cs[i][@"start"] doubleValue],b=i+1<cs.count?[cs[i+1][@"start"] doubleValue]:d;
            double prev=i?[cs[i-1][@"start"] doubleValue]:a,next=i+2<cs.count?[cs[i+2][@"start"] doubleValue]:d;
            TBSegment seg=tb_segment(x,span,d,a,b,prev,next);segments[i]=seg;
            if(seg.width<=0)continue;
            [mask appendBezierPathWithRect:CBModeRect(seg.left,y+7,seg.width,11)];
            [bars appendBezierPathWithRoundedRect:CBModeRect(seg.left,y,seg.width,5) xRadius:2 yRadius:2];
        }
        self.wideGeometrySegments=data;self.wideGeometryMask=mask;self.wideGeometryBars=bars;
        self.wideGeometryRect=track;self.wideGeometryDuration=d;self.wideGeometryChapters=cs;
    }
    const TBSegment *segments=self.wideGeometrySegments.bytes;
    NSBezierPath *heatMask=self.wideGeometryMask,*bars=self.wideGeometryBars,*fill=[NSBezierPath bezierPath];
    BOOL moving=cb_track_moving(self.resizingTrack,self.wideFraction,self.dragging,self.wideMotion,now);
    double full=NSWidth(self.bounds),clockWidth=self.modeClockWidth;
    BOOL morph=self.resizingTrack&&self.wideFraction<1;
    double first=morph?full:cb_wide_layout(full,clockWidth,self.wideMotion.from).trackWidth;
    double last=cb_wide_layout(full,clockWidth,self.wideMotion.to).trackWidth;
    NSUInteger active=self.resizingTrack?CBActive(cs,time):NSNotFound;
    for(NSUInteger i=0;i<cs.count;i++){
        TBSegment seg=segments[i];
        if(seg.width<=0)continue;
        double filled=tb_segment_fill(seg,playhead);
        if(filled>0)[fill appendBezierPathWithRoundedRect:CBModeRect(seg.left,y,filled,5) xRadius:2 yRadius:2];
        {
            double alpha=i==active?self.wideFraction:1;
            NSSize widths=NSZeroSize;
            if(moving){
                double a=[cs[i][@"start"] doubleValue],b=i+1<cs.count?[cs[i+1][@"start"] doubleValue]:d;
                double prev=i?[cs[i-1][@"start"] doubleValue]:a,next=i+2<cs.count?[cs[i+2][@"start"] doubleValue]:d;
                widths=NSMakeSize(tb_segment(0,tb_axis_span(first),d,a,b,prev,next).width,
                                  tb_segment(0,tb_axis_span(last),d,a,b,prev,next).width);
            }
            [self drawBottomLabel:CBCardTitle(cs,i,NO) inRect:CBModeRect(seg.left,0,seg.width,10) alpha:alpha moving:moving widths:widths];
        }
    }
    if(self.heatImage){
        [NSGraphicsContext saveGraphicsState];[heatMask addClip];
        [self drawHeatInRect:CBModeRect(x,y+7,span,11)];
        [NSGraphicsContext restoreGraphicsState];
    }
    [[NSColor colorWithWhite:.28 alpha:1] setFill];[bars fill];
    [[NSColor colorWithWhite:.88 alpha:1] setFill];[fill fill];
    [NSColor.whiteColor setFill];[[NSBezierPath bezierPathWithOvalInRect:CBModeRect(NSMinX(track)+tb_playhead_left(playhead-NSMinX(track),NSWidth(track)),y-1,7,7)] fill];
    [NSGraphicsContext restoreGraphicsState];
}
// The static render plane is opaque black. Fade the composed cards (including
// their text and playback fill) into that background, never the adjacent clock.
static void CBModeDrawCarouselEdges(NSRect viewport,CBCarouselEdges edges){
    if(edges.width<=0||(edges.leftAlpha<=0&&edges.rightAlpha<=0))return;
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
    const CBCardGeometry *cards=self.carouselGeometry.bytes;NSArray *cs=self.carouselChapters;
    [NSGraphicsContext saveGraphicsState];NSRectClip(viewport);
    double expansion=self.carouselExpandedIndex>=0?cb_motion_value(self.carouselExpandMotion,now):0;
    double h=fmin(24,NSHeight(viewport)),y=(NSHeight(viewport)-h)*.5;
    NSDictionary *light=CBModeText(NSColor.whiteColor),*dark=CBModeText([NSColor colorWithWhite:.08 alpha:1]);
    for(NSUInteger i=0;i<cs.count;i++){
        double x=cards[i].left+self.carouselOffset,w=cards[i].width;
        if((NSInteger)i==self.carouselExpandedIndex&&expansion>0)continue;
        if(w<=0||x+w<=NSMinX(viewport)||x>=NSMaxX(viewport))continue;
        [NSGraphicsContext saveGraphicsState];CGContextSetAlpha(NSGraphicsContext.currentContext.CGContext,1-expansion);
        NSRect r=CBModeRect(x,y,w,h);
        NSBezierPath *shape=[NSBezierPath bezierPathWithRoundedRect:r xRadius:5 yRadius:5];
        [[NSColor colorWithWhite:.22 alpha:1] setFill];[shape fill];
        NSString *title=CBCardTitle(cs,i,YES);
        NSRect label=NSInsetRect(r,fmin(8,w*.25),0);double natural=[self modeTitleWidth:title];
        double offset=[self marqueeOffsetFor:@[@(i),title] natural:natural width:NSWidth(label) now:now];
        CBModeDrawText(title,label,light,YES,YES,natural,offset);
        double progress=cb_carousel_fill_progress(cards[i],self.carouselFillEdge);
        if(progress>0){
            [NSGraphicsContext saveGraphicsState];[shape addClip];NSRectClip(CBModeRect(x,y,w*progress,h));
            [[NSColor colorWithWhite:.94 alpha:1] setFill];NSRectFill(r);
            CBModeDrawText(title,label,dark,YES,YES,natural,offset);
            [NSGraphicsContext restoreGraphicsState];
        }
        [NSGraphicsContext restoreGraphicsState];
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
        double natural=[self modeTitleWidth:title],progress=cb_card_progress(time,self.carouselScrubStart,self.carouselScrubEnd);
        double offset=[self marqueeOffsetFor:@[@(i),title] natural:natural width:NSWidth(label) now:now];
        CBModeDrawText(title,label,light,YES,YES,natural,offset);
        if(progress>0){
            [NSGraphicsContext saveGraphicsState];[shape addClip];NSRectClip(CBModeRect(x,y,w*progress,h));
            [[NSColor colorWithWhite:.94 alpha:1] setFill];NSRectFill(r);CBModeDrawText(title,label,dark,YES,YES,natural,offset);
            [NSGraphicsContext restoreGraphicsState];
        }
        [NSGraphicsContext saveGraphicsState];[shape addClip];
        [[NSColor colorWithWhite:1 alpha:expansion] setFill];
        NSRectFill(CBModeRect(x+fmax(0,fmin(w-1.5,w*progress-.75)),y,1.5,h));
        [NSGraphicsContext restoreGraphicsState];
    }
    [NSGraphicsContext restoreGraphicsState];
}
- (void)drawAlternateMode {
    [[NSColor clearColor] setFill];NSRectFillUsingOperation(self.bounds,NSCompositingOperationCopy);
    double d=[self.state[@"duration"] doubleValue],w=NSWidth(self.bounds),h=NSHeight(self.bounds);
    if(w<8||h<=0||d<=0){[self stopTimeFadeTimer];if(w>=8)[NSLocalizedString(@"YouTube · waiting", nil) drawAtPoint:NSMakePoint(8,8) withAttributes:CBModeText(NSColor.whiteColor)];return;}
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
    double cw=fmin(w,self.modeClockWidth);
    [self drawClockLabel:clock rect:CBModeRect(w-cw,0,cw,h) attributes:CBModeClock() alpha:self.modeLabelAlpha upper:NO];
    BOOL advancing=![self.state[@"paused"] boolValue]&&![self.state[@"seeking"] boolValue]&&(!self.state[@"advancing"]||[self.state[@"advancing"] boolValue])&&[self.state[@"rate"] doubleValue]!=0&&t<d;
    BOOL animate=self.renderedMode==CB_MODE_WIDE?(cb_wide_fade_active(self.wideTitleFade)||(!self.dragging&&cb_motion_active(self.wideMotion,now))):(cb_motion_active(self.carouselMotion,now)||cb_motion_active(self.carouselExpandMotion,now)||cb_carousel_fill_active(self.carouselFill,now)||cb_carousel_edges_active(self.carouselEdgeState));
    BOOL continuous=self.clockFading||animate||self.carouselPan.running||self.dragging||self.carouselTracking||self.modeMarqueeAnimating||tb_scrub_blend_active(self.browserScrubBlend,now);
    if(self.carouselBrowseUntil>now&&(self.modeWakeAt<=0||self.carouselBrowseUntil<self.modeWakeAt))self.modeWakeAt=self.carouselBrowseUntil;
    // A browser preview or pending seek owns the position until playback resumes.
    if(!continuous && advancing && !self.pendingSeek && !self.carouselScrubbing &&
       ![self.state[@"scrubbing"] boolValue] && ![self.state[@"scrubSettling"] boolValue]){
        NSArray *chapters=CBModeChapters(self.state);
        NSUInteger i=CBActive(chapters,t);
        double end=i+1<chapters.count?[chapters[i+1][@"start"] doubleValue]:d;
        double speed=tb_axis_span(NSWidth(self.modeTrackRect))/d;
        if(self.renderedMode==CB_MODE_CAROUSEL){
            const CBCardGeometry *cards=self.carouselGeometry.bytes;
            double start=[chapters[i][@"start"] doubleValue];
            speed=cards[i].width/fmax(.001,end-start);
        }
        double delay=cb_playback_delay(t,[self.state[@"rate"] doubleValue],speed,end);
        if(delay<=CB_ANIMATION_FRAME_INTERVAL)continuous=YES;
        else if(self.modeWakeAt<=0||now+delay<self.modeWakeAt)self.modeWakeAt=now+delay;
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
@end
