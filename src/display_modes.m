#import "timeline.h"
#import "time_format.h"
#import <QuartzCore/QuartzCore.h>

static NSDictionary *CBModeText(NSColor *color){
    return @{NSFontAttributeName:[NSFont systemFontOfSize:15 weight:NSFontWeightSemibold],NSForegroundColorAttributeName:color};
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
    return fallback?(chapters.count==1?@"동영상":[NSString stringWithFormat:@"챕터 %lu",(unsigned long)i+1]):@"";
}
static void CBModeDrawText(NSString *title,NSRect r,NSDictionary *attr,BOOL center,BOOL fade,CGFloat natural){
    if(!title.length||NSWidth(r)<=0||NSHeight(r)<=0)return;
    NSSize size=[title sizeWithAttributes:attr];
    // Draw the original string at its original font size. The clip and
    // destination-in gradient hide overflow without an ellipsis.
    BOOL overflow=natural>NSWidth(r)+.5;
    [NSGraphicsContext saveGraphicsState];NSRectClip(r);
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
    BOOL mask=fade&&overflow&&ctx;
    if(mask)CGContextBeginTransparencyLayer(ctx,NULL);
    double left=NSMinX(r)+(center&&!overflow?fmax(0,(NSWidth(r)-size.width)*.5):0);
    [title drawAtPoint:NSMakePoint(left,NSMidY(r)-size.height*.5) withAttributes:attr];
    if(mask){
        CGContextSetBlendMode(ctx,kCGBlendModeDestinationIn);
        CGFloat components[]={0,0,0,1,0,0,0,0},locations[]={0,1};
        CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient=CGGradientCreateWithColorComponents(space,components,locations,2);
        if(gradient){double edge=fmin(18,NSWidth(r));CGContextDrawLinearGradient(ctx,gradient,CGPointMake(NSMaxX(r)-edge,NSMidY(r)),CGPointMake(NSMaxX(r),NSMidY(r)),kCGGradientDrawsBeforeStartLocation|kCGGradientDrawsAfterEndLocation);CGGradientRelease(gradient);}
        CGColorSpaceRelease(space);
        CGContextSetBlendMode(ctx,kCGBlendModeNormal);CGContextEndTransparencyLayer(ctx);
    }
    [NSGraphicsContext restoreGraphicsState];
}
@implementation Timeline (DisplayModes)
- (void)resetModeLayout {
    self.wideMotion=(CBModeMotion){0};self.carouselMotion=(CBModeMotion){0};
    self.modeTrackRect=NSZeroRect;self.modeInputRect=NSZeroRect;self.carouselViewport=NSZeroRect;
    self.wideRenderedLayout=(CBWideLayout){0};
    self.carouselChapters=nil;self.carouselGeometry=nil;self.carouselLength=0;self.carouselCachedWidth=0;
    self.carouselOffset=0;self.carouselActive=-1;self.carouselBrowseUntil=0;
    self.carouselTracking=NO;self.carouselMoved=NO;self.carouselVideoID=nil;self.carouselDocumentToken=nil;
    self.modeClockTotal=nil;self.modeClockWidth=0;self.modeClockDuration=0;
    [self.modeTitleWidths removeAllObjects];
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
        NSString *max=[NSString stringWithFormat:@"%@ / %@",self.modeClockTotal,self.modeClockTotal];
        self.modeClockWidth=ceil([max sizeWithAttributes:CBModeClock()].width)+2;
    }
    double clock=fmin(w,self.modeClockWidth);
    if(self.displayMode==CB_MODE_WIDE){
        // Freeze the actual displayed mapping for the entire touch gesture.
        if(self.dragging&&!NSIsEmptyRect(self.modeInputRect))return;
        double desired=cb_wide_title_target(w,clock,[self modeTitleWidth:[self wideTitleAt:time]]);
        CBModeMotion m=self.wideMotion;cb_motion_target(&m,desired,now,.38,false);self.wideMotion=m;
        CBWideLayout layout=cb_wide_layout(w,clock,cb_motion_value(m,now));self.wideRenderedLayout=layout;
        self.modeTrackRect=CBModeRect(layout.trackX,0,layout.trackWidth,h);
        return;
    }
    if(self.displayMode!=CB_MODE_CAROUSEL)return;
    double viewport=cb_wide_available(w,clock);
    self.carouselViewport=CBModeRect(0,0,viewport,h);
    NSArray *cs=CBModeChapters(self.state);
    BOOL rebuilt=!self.carouselGeometry||![self.carouselChapters isEqualToArray:cs]||fabs(self.carouselCachedWidth-viewport)>.001;
    if(rebuilt){
        NSMutableData *geometry=[NSMutableData dataWithLength:cs.count*sizeof(CBCardGeometry)];
        CBCardGeometry *cards=geometry.mutableBytes;
        double x=0;
        for(NSUInteger i=0;i<cs.count;i++){
            NSString *title=CBCardTitle(cs,i,YES);
            double width=fmin(viewport,fmax(42,[self modeTitleWidth:title]+16));
            cards[i]=(CBCardGeometry){x,width};x+=width+(i+1<cs.count?5:0);
        }
        self.carouselGeometry=geometry;self.carouselChapters=cs;self.carouselCachedWidth=viewport;self.carouselLength=x;
        self.carouselBrowseUntil=0;
    }
    NSUInteger i=CBActive(cs,time);const CBCardGeometry *cards=self.carouselGeometry.bytes;
    double desired=cb_carousel_center(viewport,self.carouselLength,cards[i].left+cards[i].width*.5);
    BOOL changed=self.carouselActive!=(NSInteger)i;
    self.carouselActive=(NSInteger)i;
    CBModeMotion m=self.carouselMotion;
    if(self.carouselLength<=viewport){
        self.carouselBrowseUntil=0;cb_motion_target(&m,desired,now,0,true);
    }else if(!self.carouselTracking){
        if(rebuilt||changed||now>=self.carouselBrowseUntil){
            self.carouselBrowseUntil=0;cb_motion_target(&m,desired,now,.42,rebuilt);
        }
    }
    self.carouselMotion=m;
    self.carouselOffset=cb_carousel_offset(viewport,self.carouselLength,cb_motion_value(m,now));
}
- (BOOL)beginCarouselAt:(CGFloat)x {
    double now=CACurrentMediaTime();
    if(NSIsEmptyRect(self.carouselViewport))[self updateAlternateLayoutAt:now time:[self displayTimeAt:now]];
    if(!isfinite(x)||x<NSMinX(self.carouselViewport)||x>=NSMaxX(self.carouselViewport)||NSIsEmptyRect(self.carouselViewport)||!self.carouselGeometry.length)return NO;
    self.carouselTracking=YES;self.carouselMoved=NO;self.carouselOriginX=x;self.carouselOriginOffset=self.carouselOffset;
    self.carouselVideoID=self.state[@"id"];self.carouselDocumentToken=self.state[@"documentToken"];
    CBModeMotion m=self.carouselMotion;cb_motion_target(&m,self.carouselOffset,now,0,true);self.carouselMotion=m;
    self.carouselBrowseUntil=0;return YES;
}
- (void)moveCarouselTo:(CGFloat)x {
    if(!self.carouselTracking||!isfinite(x))return;
    if(fabs(x-self.carouselOriginX)>=5)self.carouselMoved=YES;
    if(!self.carouselMoved)return;
    double v=NSWidth(self.carouselViewport);
    if(self.carouselLength<=v)return;
    self.carouselOffset=cb_carousel_offset(v,self.carouselLength,self.carouselOriginOffset+x-self.carouselOriginX);
    CBModeMotion m=self.carouselMotion;cb_motion_target(&m,self.carouselOffset,CACurrentMediaTime(),0,true);self.carouselMotion=m;
    self.needsDisplay=YES;
}
- (void)endCarouselAt:(CGFloat)x {
    if(!self.carouselTracking)return;
    if(!isfinite(x)){[self cancelCarouselInput];return;}
    [self moveCarouselTo:x];
    BOOL moved=self.carouselMoved;
    BOOL same=[self.carouselVideoID isEqual:self.state[@"id"]]&&[self.carouselDocumentToken isEqual:self.state[@"documentToken"]];
    self.carouselTracking=NO;self.carouselMoved=NO;self.carouselVideoID=nil;self.carouselDocumentToken=nil;
    if(moved&&self.carouselLength>NSWidth(self.carouselViewport))self.carouselBrowseUntil=CACurrentMediaTime()+1.6;
    else {
        self.carouselBrowseUntil=0;
        if(!moved&&same&&self.command&&x>=NSMinX(self.carouselViewport)&&x<NSMaxX(self.carouselViewport)&&![self.state[@"scrubbing"] boolValue]){
            long i=cb_card_at(self.carouselGeometry.bytes,self.carouselChapters.count,x-self.carouselOffset);
            if(i>=0)self.command(@"seek",[self.carouselChapters[(NSUInteger)i][@"start"] doubleValue],nil);
        }
    }
    self.needsDisplay=YES;[self updateTimeFadeTimer:YES];
}
- (void)cancelCarouselInput {
    self.carouselTracking=NO;self.carouselMoved=NO;self.carouselVideoID=nil;self.carouselDocumentToken=nil;self.carouselBrowseUntil=0;
}
- (void)drawWideAt:(double)time duration:(double)d {
    CBWideLayout l=self.wideRenderedLayout;
    NSString *title=[self wideTitleAt:time];
    CBModeDrawText(title,CBModeRect(l.titleX,0,l.titleWidth,NSHeight(self.bounds)),CBModeText(NSColor.whiteColor),NO,YES,[self modeTitleWidth:title]);
    NSRect track=self.modeTrackRect;
    if(NSWidth(track)<8)return;
    [NSGraphicsContext saveGraphicsState];NSRectClip(track);
    double x=NSMinX(track)+tb_axis_left(),span=tb_axis_span(NSWidth(track)),y=11,playhead=x+span*time/d;
    NSArray *cs=CBModeChapters(self.state);
    NSBezierPath *heatMask=[NSBezierPath bezierPath],*bars=[NSBezierPath bezierPath],*fill=[NSBezierPath bezierPath];
    NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];style.alignment=NSTextAlignmentCenter;style.lineBreakMode=NSLineBreakByTruncatingTail;
    NSDictionary *small=@{NSFontAttributeName:[NSFont systemFontOfSize:8],NSForegroundColorAttributeName:[NSColor colorWithWhite:.72 alpha:1],NSParagraphStyleAttributeName:style};
    for(NSUInteger i=0;i<cs.count;i++){
        double a=[cs[i][@"start"] doubleValue],b=i+1<cs.count?[cs[i+1][@"start"] doubleValue]:d;
        double prev=i?[cs[i-1][@"start"] doubleValue]:a,next=i+2<cs.count?[cs[i+2][@"start"] doubleValue]:d;
        TBSegment seg=tb_segment(x,span,d,a,b,prev,next);
        if(seg.width<=0)continue;
        [heatMask appendBezierPathWithRect:CBModeRect(seg.left,y+7,seg.width,11)];
        [bars appendBezierPathWithRoundedRect:CBModeRect(seg.left,y,seg.width,5) xRadius:2 yRadius:2];
        double filled=tb_segment_fill(seg,playhead);
        if(filled>0)[fill appendBezierPathWithRoundedRect:CBModeRect(seg.left,y,filled,5) xRadius:2 yRadius:2];
        if(seg.width>8){NSString *label=CBCardTitle(cs,i,NO);[label drawInRect:CBModeRect(seg.left,0,seg.width,10) withAttributes:small];}
    }
    if(self.heatImage){
        [NSGraphicsContext saveGraphicsState];[heatMask addClip];
        [self.heatImage drawInRect:CBModeRect(x,y+7,span,11) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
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
- (void)drawCarouselAt:(double)time duration:(double)d {
    NSRect viewport=self.carouselViewport;
    if(NSIsEmptyRect(viewport)||!self.carouselGeometry.length)return;
    const CBCardGeometry *cards=self.carouselGeometry.bytes;NSArray *cs=self.carouselChapters;
    [NSGraphicsContext saveGraphicsState];NSRectClip(viewport);
    double h=fmin(24,NSHeight(viewport)),y=(NSHeight(viewport)-h)*.5;
    NSDictionary *light=CBModeText(NSColor.whiteColor),*dark=CBModeText([NSColor colorWithWhite:.08 alpha:1]);
    for(NSUInteger i=0;i<cs.count;i++){
        double x=cards[i].left+self.carouselOffset,w=cards[i].width;
        if(w<=0||x+w<=NSMinX(viewport)||x>=NSMaxX(viewport))continue;
        NSRect r=CBModeRect(x,y,w,h);
        NSBezierPath *shape=[NSBezierPath bezierPathWithRoundedRect:r xRadius:5 yRadius:5];
        [[NSColor colorWithWhite:.22 alpha:1] setFill];[shape fill];
        NSString *title=CBCardTitle(cs,i,YES);
        NSRect label=NSInsetRect(r,fmin(8,w*.25),0);double natural=[self modeTitleWidth:title];
        CBModeDrawText(title,label,light,YES,YES,natural);
        double a=[cs[i][@"start"] doubleValue],b=i+1<cs.count?[cs[i+1][@"start"] doubleValue]:d;
        double progress=cb_card_progress(time,a,b);
        if(progress>0){
            [NSGraphicsContext saveGraphicsState];[shape addClip];NSRectClip(CBModeRect(x,y,w*progress,h));
            [[NSColor colorWithWhite:.94 alpha:1] setFill];NSRectFill(r);
            CBModeDrawText(title,label,dark,YES,YES,natural);
            [NSGraphicsContext restoreGraphicsState];
        }
    }
    CBModeDrawCarouselEdges(viewport,cb_carousel_edges(NSWidth(viewport),self.carouselLength,self.carouselOffset));
    [NSGraphicsContext restoreGraphicsState];
}
- (void)drawAlternateMode {
    [[NSColor clearColor] setFill];NSRectFillUsingOperation(self.bounds,NSCompositingOperationCopy);
    double d=[self.state[@"duration"] doubleValue],w=NSWidth(self.bounds),h=NSHeight(self.bounds);
    if(w<8||h<=0||d<=0){[self stopTimeFadeTimer];if(w>=8)[@"YouTube · waiting" drawAtPoint:NSMakePoint(8,8) withAttributes:CBModeText(NSColor.whiteColor)];return;}
    double now=CACurrentMediaTime(),t=[self displayTimeAt:now];
    [self updateAlternateLayoutAt:now time:t];
    if(self.displayMode==CB_MODE_WIDE)[self drawWideAt:t duration:d];else [self drawCarouselAt:t duration:d];
    NSString *clock=[NSString stringWithFormat:@"%@ / %@",CBModeFormat(t,d),self.modeClockTotal];
    double cw=fmin(w,self.modeClockWidth);
    CBModeDrawText(clock,CBModeRect(w-cw,0,cw,h),CBModeClock(),YES,NO,cw);
    BOOL advancing=![self.state[@"paused"] boolValue]&&![self.state[@"seeking"] boolValue]&&(!self.state[@"advancing"]||[self.state[@"advancing"] boolValue])&&[self.state[@"rate"] doubleValue]!=0&&t<d;
    BOOL animate=self.displayMode==CB_MODE_WIDE?(!self.dragging&&cb_motion_active(self.wideMotion,now)):(cb_motion_active(self.carouselMotion,now)||self.carouselBrowseUntil>now);
    [self updateTimeFadeTimer:advancing||animate||self.dragging];
}
@end
