#import <os/log.h>
#import "timeline.h"
#import <QuartzCore/QuartzCore.h>
#import <stdlib.h>
@implementation Timeline (Input)
- (void)persistTouchModel {
    TBTouchModel model=self.touchModel;
    NSMutableArray *samples=[NSMutableArray arrayWithCapacity:model.count];
    size_t first=(model.next+TB_TOUCH_WINDOW-model.count)%TB_TOUCH_WINDOW;
    for(size_t i=0;i<model.count;i++){
        size_t j=(first+i)%TB_TOUCH_WINDOW;
        [samples addObject:@{@"duration":@(model.samples[j]),@"timestamp":@(model.timestamps[j])}];
    }
    [NSUserDefaults.standardUserDefaults setObject:@{@"samples":samples,@"threshold":@(tb_touch_threshold(&model))} forKey:@"adaptiveTouchModelV2"];
}
- (void)resetTouchLearning {
    [self cancelInput];TBTouchModel model;tb_touch_init(&model);self.touchModel=model;
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"adaptiveTouchModelV2"];
    NSLog(@"touch learning reset: %.1fms",TB_LONG_PRESS_SECONDS*1000);
}
- (void)expireTouchLearning {
    TBTouchModel model=self.touchModel;if(tb_touch_prune(&model,NSDate.date.timeIntervalSince1970)){self.touchModel=model;[self persistTouchModel];}
}
- (void)observeTouch:(double)held {
    double now=NSDate.date.timeIntervalSince1970;
    TBTouchModel model=self.touchModel;BOOL expired=tb_touch_prune(&model,now);
    BOOL observed=tb_touch_observe(&model,self.moved,held,now);self.touchModel=model;
    if(expired||observed)[self persistTouchModel];
}
- (void)updateDragX:(CGFloat)x {
    if(!isfinite(x))return;
    double d=[self.state[@"duration"] doubleValue];
    double t=self.displayMode==CB_MODE_WIDE?tb_time(x-self.modeInputRect.origin.x,self.modeInputRect.size.width,d):tb_time(x,self.bounds.size.width,d);
    self.moved=tb_dragged(self.originX,x,self.moved);
    if(t!=self.dragTime){self.dragTime=t;self.needsDisplay=YES;}
}
- (void)sendScrubPreview {
    if(!self.dragging||!self.moved||!self.command||![self.dragVideoID isEqualToString:self.state[@"id"]]||[self.state[@"scrubbing"] boolValue])return;
    if(!self.scrubGesture)self.scrubGesture=NSUUID.UUID.UUIDString;
    // Throttle only accepted bridge requests, not attempts dropped while busy.
    self.command(@"scrubPreview",self.dragTime,self.scrubGesture);
}
- (BOOL)clockContainsX:(CGFloat)x {
    double w=NSWidth(self.bounds);
    return isfinite(x)&&x>=fmax(0,w-self.modeClockWidth)&&x<w;
}
- (void)beginX:(CGFloat)x {[self beginX:x at:CACurrentMediaTime()];}
- (void)beginX:(CGFloat)x at:(double)timestamp {
    if(self.modeTransitionActive||self.titleScroll.tracking)return;
    if([NSProcessInfo.processInfo.arguments containsObject:@"--verbose"])os_log(OS_LOG_DEFAULT,"input began mode=%ld x=%.1f width=%.1f browser=%d settling=%d",(long)self.displayMode,x,self.bounds.size.width,[self.state[@"scrubbing"] boolValue],[self.state[@"scrubSettling"] boolValue]);
    if([self.state[@"duration"] doubleValue]<=0||self.bounds.size.width<8||!isfinite(x)||[self.state[@"scrubbing"] boolValue])return;
    if(self.displayMode!=CB_MODE_TIMELINE){
        if(self.modeClockWidth<=0){
            double now=CACurrentMediaTime();
            [self updateAlternateLayoutAt:now time:[self displayTimeAt:now]];
        }
        if([self clockContainsX:x]){
            self.clockTracking=!self.clockLocked;
            self.originX=x;
            return;
        }
    }
    if(self.displayMode==CB_MODE_CAROUSEL){[self beginCarouselAt:x time:timestamp];return;}
    if(self.displayMode==CB_MODE_WIDE){
        double now=CACurrentMediaTime();
        if(NSIsEmptyRect(self.modeTrackRect))[self updateAlternateLayoutAt:now time:[self displayTimeAt:now]];
        if([self beginTitleAt:x time:timestamp])return;
        NSRect r=self.modeTrackRect;if(r.size.width<8||x<NSMinX(r)||x>NSMaxX(r))return;
        self.modeInputRect=r;
        CBModeMotion motion=self.wideMotion;cb_motion_target(&motion,self.wideRenderedLayout.titleWidth,now,0,true);self.wideMotion=motion;
    }
    self.scrubGesture=nil;
    [self expireTouchLearning];
    self.dragVideoID=self.state[@"id"];self.dragging=YES;self.originX=x;self.inputBeganAt=timestamp;TBTouchModel model=self.touchModel;self.inputThreshold=self.touchIdentity?tb_touch_threshold(&model):TB_LONG_PRESS_SECONDS;self.moved=NO;[self updateDragX:x];self.needsDisplay=YES;
}
- (void)endX:(CGFloat)x at:(double)timestamp {
    if(self.clockTracking){
        self.clockTracking=NO;
        if(!self.clockLocked&&[self clockContainsX:x]&&!tb_dragged(self.originX,x,NO))
            [self selectRemainingTime:!self.remainingTime];
        return;
    }
    if(self.titleScroll.tracking){[self moveTitleTo:x release:YES time:timestamp];return;}
    if(self.displayMode==CB_MODE_CAROUSEL){[self endCarouselAt:x time:timestamp];return;}
    if(!self.dragging)return;
    if(!isfinite(x)||self.bounds.size.width<8){[self cancelInput];return;}
    [self updateDragX:x];self.dragging=NO;
    if([self.dragVideoID isEqualToString:self.state[@"id"]]&&self.command){
        NSArray *chapters=self.state[@"chapters"];NSUInteger n=chapters.count;
        double held=timestamp-self.inputBeganAt;
        BOOL precise=self.moved||(isfinite(held)&&held>=self.inputThreshold);
        double target=self.dragTime;
        if(!precise&&n)target=[chapters[CBChapterIndex(chapters,target)][@"start"] doubleValue];
        if([NSProcessInfo.processInfo.arguments containsObject:@"--verbose"])NSLog(@"input %@ %.3f -> %.3f (held %.0fms, threshold %.0fms)",self.moved?@"drag":precise?@"long-press":@"tap",self.dragTime,target,held*1000,self.inputThreshold*1000);
        if(self.touchIdentity&&n>0)[self observeTouch:held];
        if(self.moved&&!self.scrubGesture)self.scrubGesture=NSUUID.UUID.UUIDString;
        self.command(self.scrubGesture?@"scrubEnd":@"seek",target,self.scrubGesture);
    }
    self.scrubGesture=nil;self.dragVideoID=nil;self.needsDisplay=YES;
}
- (void)cancelInput {
    self.clockTracking=NO;
    if(self.dragging||self.carouselTracking)NSLog(@"input cancelled: mode=%ld drag=%d carousel=%d",(long)self.displayMode,self.dragging,self.carouselTracking);
    self.titleScroll=(CBTitleScroll){0};
    [self cancelCarouselInput];
    NSString *gesture=self.scrubGesture;self.scrubGesture=nil;
    self.dragging=NO;self.touchIdentity=nil;self.dragVideoID=nil;self.needsDisplay=YES;
    if(gesture&&self.command)self.command(@"scrubCancel",0,gesture);
}
- (void)touchesBeganWithEvent:(NSEvent *)event {
    if(self.touchIdentity)return;
    for(NSTouch *t in [event touchesMatchingPhase:NSTouchPhaseBegan inView:self]){
        if(t.type!=NSTouchTypeDirect)continue;
        self.touchIdentity=t.identity;[self beginX:[t locationInView:self].x at:event.timestamp];break;
    }
}
- (void)moveInputToX:(CGFloat)x {[self moveInputToX:x at:CACurrentMediaTime()];}
- (void)moveInputToX:(CGFloat)x at:(double)timestamp {
    if(self.clockTracking){
        if(![self clockContainsX:x]||tb_dragged(self.originX,x,NO))self.clockTracking=NO;
    }else if(self.titleScroll.tracking)[self moveTitleTo:x release:NO time:timestamp];
    else if(self.carouselTracking)[self moveCarouselTo:x time:timestamp];
    else if(self.dragging){[self updateDragX:x];[self sendScrubPreview];}
}
- (void)touchesMovedWithEvent:(NSEvent *)event {
    for(NSTouch *t in [event touchesMatchingPhase:NSTouchPhaseMoved inView:self])
        if([t.identity isEqual:self.touchIdentity])[self moveInputToX:[t locationInView:self].x at:event.timestamp];
}
- (void)touchesEndedWithEvent:(NSEvent *)event {
    for(NSTouch *t in [event touchesMatchingPhase:NSTouchPhaseEnded inView:self])if([t.identity isEqual:self.touchIdentity]){[self endX:[t locationInView:self].x at:event.timestamp];self.touchIdentity=nil;break;}
}
- (void)touchesCancelledWithEvent:(NSEvent *)event {
    if(!self.touchIdentity)return;
    for(NSTouch *t in [event touchesMatchingPhase:NSTouchPhaseCancelled inView:self]){
        if([t.identity isEqual:self.touchIdentity]){NSLog(@"input cancel: direct touch cancelled");[self cancelInput];break;}
    }
}
- (void)mouseDown:(NSEvent *)e {if(!self.touchIdentity)[self beginX:[self convertPoint:e.locationInWindow fromView:nil].x at:e.timestamp];}
- (void)mouseDragged:(NSEvent *)e {
    if(!self.touchIdentity)[self moveInputToX:[self convertPoint:e.locationInWindow fromView:nil].x at:e.timestamp];
}
- (void)scrollWheel:(NSEvent *)event {
    if(self.modeTransitionActive)return;
    if(self.displayMode!=CB_MODE_CAROUSEL){[super scrollWheel:event];return;}
    if(self.carouselTracking||self.carouselExpandedIndex>=0||[self.state[@"scrubbing"] boolValue])return;
    BOOL momentum=event.momentumPhase!=NSEventPhaseNone;
    if(momentum&&self.carouselWheel.absorbed)return;
    BOOL contact=!momentum&&(event.phase&(NSEventPhaseBegan|NSEventPhaseChanged|NSEventPhaseStationary));
    CBScrollWheel wheel=self.carouselWheel;
    BOOL begin=!momentum&&(!wheel.tracking||(event.phase&NSEventPhaseBegan));
    double delta=cb_wheel_delta(&wheel,event.scrollingDeltaX,event.scrollingDeltaY,begin);
    if(delta==0&&!wheel.tracking)return;
    // Conventional wheels report lines. Precise devices already report points.
    if(!event.hasPreciseScrollingDeltas)delta*=16;
    double now=CACurrentMediaTime();[self updateAlternateLayoutAt:now time:[self displayTimeAt:now]];
    double width=NSWidth(self.carouselViewport);
    if(self.carouselLength<=width||width<=0)return;
    CBCarouselPan pan=self.carouselPan;
    self.carouselOffset=cb_wheel_step(&wheel,&pan,width,self.carouselLength,self.carouselOffset,
        delta,event.timestamp,contact,momentum,self.reduceScrollMotion);
    // The system can still be scrolling after the fingers lift. Keep the
    // viewport settled until its final phase, without adding a second fling.
    if(momentum&&!wheel.absorbed)
        wheel.tracking=(event.momentumPhase&(NSEventPhaseBegan|NSEventPhaseChanged|NSEventPhaseStationary))!=0;
    if(pan.running)pan.released=now;
    self.carouselWheel=wheel;self.carouselPan=pan;
    CBModeMotion motion=self.carouselMotion;cb_motion_target(&motion,self.carouselOffset,now,0,true);self.carouselMotion=motion;
    self.carouselBrowseUntil=pan.running?0:now+CB_CAROUSEL_BROWSE_SECONDS;
    self.needsDisplay=YES;[self updateFrameDriver:YES];
}
- (void)mouseUp:(NSEvent *)e {if(!self.touchIdentity)[self endX:[self convertPoint:e.locationInWindow fromView:nil].x at:e.timestamp];}

@end
