#import "../src/time_format.h"
#import "../src/timeline.h"
#import "../src/interaction.h"
#import <QuartzCore/QuartzCore.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>
static NSDictionary *state(NSArray *chapters,double t){
    return @{@"id":@"video",@"documentToken":@"doc",@"duration":@300,@"time":@(t),@"paused":@YES,@"rate":@1,@"seeking":@NO,@"chapters":chapters,@"diagnostics":@{}};
}
static NSDictionary *ch(double t,NSString *title){return @{@"start":@(t),@"title":title};}
// A tap and the rendered chapter must agree even at the two adjacent
// floating-point values around a boundary. Keep the old linear lookup as
// an independent reference, up to the largest accepted payload.
static void test_chapter_lookup(void){
    assert(CBChapterIndex(@[],0)==NSNotFound);
    double starts[2048]={0};
    NSMutableArray *chapters=[NSMutableArray array];
    for(NSUInteger i=0;i<2048;i++){
        if(i)starts[i]=starts[i-1]+.001+(i%13)*.37;
        [chapters addObject:ch(starts[i],@"")];
        if(i!=0&&i!=1&&i!=13&&i!=126&&i!=127&&i!=2047)continue;
        for(NSUInteger j=0;j<=i;j++){
            double times[]={nextafter(starts[j],-INFINITY),starts[j],nextafter(starts[j],INFINITY)};
            for(unsigned k=0;k<3;k++){
                NSUInteger index=CBChapterIndex(chapters,times[k]);
                assert(index<=i&&starts[index]==tb_target(times[k],false,starts,i+1));
            }
        }
        assert(CBChapterIndex(chapters,starts[i]+30)==i);
    }
}
// The host may have Reduce Motion enabled (including headless Macs).
// Control scrolling independently of the real playback clock and input.
@interface ScrollProbe : Timeline
@property BOOL reduced;
@end
@implementation ScrollProbe
- (BOOL)reduceScrollMotion {return self.reduced;}
@end
@interface PlaybackProbe : ScrollProbe
@property NSUInteger repaints;
@end
@implementation PlaybackProbe
- (double)displayTimeAt:(double)now { return [self.state[@"time"] doubleValue]; }
- (void)setNeedsDisplay:(BOOL)flag {
    if(flag)self.repaints++;
    [super setNeedsDisplay:flag];
}
@end
@interface DirectLabels : PlaybackProbe
@end
@implementation DirectLabels
- (BOOL)drawLabelStrip:(NSArray *)chapters geometry:(NSData *)geometry excluding:(long)first and:(long)second {
    return NO;
}
@end
// Isolate the same animation frame across two independent draws.
@interface Timeline (CarouselTest)
- (void)drawCarouselAt:(double)time duration:(double)duration now:(double)now;
@end
@interface CarouselFrame : PlaybackProbe
@end
@implementation CarouselFrame
- (void)drawDynamic {
    CGContextClearRect(NSGraphicsContext.currentContext.CGContext,self.bounds);
    [self drawCarouselAt:135 duration:300 now:10];
}
@end
static NSData *modePixels(Timeline *view,int scale,BOOL bottomOnly){
    NSInteger w=NSWidth(view.bounds)*scale,h=NSHeight(view.bounds)*scale;
    NSBitmapImageRep *bitmap=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    bitmap.size=view.bounds.size;
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    [view drawDynamic];
    [NSGraphicsContext restoreGraphicsState];
    NSInteger rows=bottomOnly?10*scale:h;
    return [NSData dataWithBytes:bitmap.bitmapData+(h-rows)*bitmap.bytesPerRow length:rows*bitmap.bytesPerRow];
}
static NSData *bottomRow(Timeline *view,int scale){return modePixels(view,scale,YES);}
static void test_carousel_text(void){
    // Exercise both text colors at several fill positions. The sentinel
    // forces the original AppKit renderer, including for ordinary titles.
    NSArray *titles=@[@"Chapter 003",@"시작 부분",@"Café 山手線",@"פרק הבא",@"👨‍👩‍👧",@"😃",@"A\nB"];
    for(NSString *title in titles)for(NSNumber *time in @[@0,@115,@150,@225,@300])@autoreleasepool{
        PlaybackProbe *view=[[PlaybackProbe alloc] initWithFrame:NSMakeRect(0,0,555,30)];
        view.displayMode=CB_MODE_CAROUSEL;
        [view acceptState:state(@[ch(0,title)],time.doubleValue)];
        for(int scale=1;scale<=3;scale++){
            [view.modeTitleLines removeAllObjects];
            NSData *cached=modePixels(view,scale,NO);
            id line=[view.modeTitleLines objectForKey:title];
            assert(line&&view.modeTitleLines.countLimit==32);
            if([title isEqual:@"Chapter 003"])assert(line!=NSNull.null);
            if([title isEqual:@"A\nB"]||[title isEqual:@"😃"])assert(line==NSNull.null);
            assert([modePixels(view,scale,NO) isEqual:cached]);
            assert([view.modeTitleLines objectForKey:title]==line);
            [view.modeTitleLines setObject:NSNull.null forKey:title];
            assert([modePixels(view,scale,NO) isEqual:cached]);
        }
        [view clearState];
        assert(![view.modeTitleLines objectForKey:title]);
    }
    CarouselFrame *frame=[[CarouselFrame alloc] initWithFrame:NSMakeRect(0,0,348,30)];
    frame.displayMode=CB_MODE_CAROUSEL;
    NSString *longTitle=@"긴 제목 Cafe\u0301 · פרק הבא · 챕터를 끝까지 부드럽게 스크롤합니다";
    NSArray *chapters=@[ch(0,@"시작"),ch(100,longTitle),ch(200,@"👨‍👩‍👧 End")];
    [frame acceptState:state(chapters,135)];
    [frame updateAlternateLayoutAt:1 time:135];
    frame.modeMarquees=[NSMutableDictionary dictionary];
    frame.modeMarqueeVisible=[NSMutableSet set];
    frame.carouselScrubStart=100;frame.carouselScrubEnd=200;
    frame.carouselEdges=(CBCarouselEdges){18,1,1};
    const CBCardGeometry *cards=frame.carouselGeometry.bytes;
    for(int i=0;i<6;i++)for(int scale=1;scale<=3;scale++)@autoreleasepool{
        frame.carouselOffset=-cards[1].left+22.125+i*.1875;
        frame.carouselExpandedIndex=i<3?-1:1;
        frame.carouselExpandMotion=(CBModeMotion){.valid=true,.to=.4};
        frame.carouselFillEdge=cards[1].left+cards[1].width*.35;
        [frame.modeTitleLines removeAllObjects];
        NSData *actual=modePixels(frame,scale,NO);
        for(NSDictionary *chapter in chapters)[frame.modeTitleLines setObject:NSNull.null forKey:chapter[@"title"]];
        assert([modePixels(frame,scale,NO) isEqual:actual]);
    }
    [frame clearState];
    puts("PASS: carousel shaped titles match AppKit at each scale, including fallback and progress colors");
}
static void test_label_strip(void){
    NSArray *chapters=@[ch(0,@"시작"),ch(48,@"Hello World"),ch(90,@"Double and single precision"),
                         ch(196,@"한글과 Latin 🇰🇷"),ch(260,@"결론")];
    for(int mode=CB_MODE_TIMELINE;mode<=CB_MODE_WIDE;mode++){
        NSRect frame=NSMakeRect(0,0,555,30);
        PlaybackProbe *cached=[[PlaybackProbe alloc] initWithFrame:frame];
        DirectLabels *direct=[[DirectLabels alloc] initWithFrame:frame];
        for(Timeline *v in @[cached,direct]){
            v.displayMode=mode;[v acceptState:state(chapters,22)];
        }
        for(int scale=1;scale<=3;scale++){
            NSData *reference=bottomRow(direct,scale);
            assert([bottomRow(cached,scale) isEqual:reference]);
            NSBitmapImageRep *strip=[cached valueForKey:@"labelStrip"];
            assert(strip.pixelsWide==555*scale && strip.pixelsHigh==10*scale);
            assert([bottomRow(cached,scale) isEqual:reference]);
            assert([cached valueForKey:@"labelStrip"]==strip);
        }
        NSBitmapImageRep *before=[cached valueForKey:@"labelStrip"];
        NSMutableArray *changed=[chapters mutableCopy];changed[2]=ch(90,@"New label");
        for(Timeline *v in @[cached,direct])[v acceptState:state(changed,22)];
        assert([bottomRow(cached,3) isEqual:bottomRow(direct,3)]);
        assert([cached valueForKey:@"labelStrip"]!=before);
        [cached clearState];assert(![cached valueForKey:@"labelStrip"]);
    }
    puts("PASS: cached and direct chapter labels match at 1x, 2x and 3x, including title changes");
}
static void test_wide_heat_strip(void){
    PlaybackProbe *v=[[PlaybackProbe alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    v.displayMode=CB_MODE_WIDE;
    [v acceptState:state(@[ch(0,@"A"),ch(124,@"B")],50)];
    NSImage *(^heat)(NSColor *)=^NSImage *(NSColor *color){
        return [NSImage imageWithSize:NSMakeSize(200,30) flipped:NO drawingHandler:^BOOL(NSRect rect){
            [color setFill];NSRectFill(rect);return YES;
        }];
    };
    v.heatImage=heat(NSColor.redColor);
    NSBitmapImageRep *previous=nil;
    for(int scale=1;scale<=3;scale++){
        (void)bottomRow(v,scale);
        NSBitmapImageRep *strip=[v valueForKey:@"wideHeatStrip"];
        assert(strip&&strip!=previous&&strip.pixelsWide==555*scale&&strip.pixelsHigh==11*scale);
        (void)bottomRow(v,scale);
        assert([v valueForKey:@"wideHeatStrip"]==strip);
        previous=strip;
    }
    // Neither a crossfade nor changing track geometry may cache a partial frame.
    [v setValue:v.heatImage forKey:@"heatPrevious"];
    v.heatImage=heat(NSColor.blueColor);
    (void)bottomRow(v,3);
    assert([v valueForKey:@"wideHeatStrip"]==previous);
    [v setValue:nil forKey:@"heatPrevious"];
    (void)bottomRow(v,3);
    NSBitmapImageRep *blue=[v valueForKey:@"wideHeatStrip"];
    assert(blue&&blue!=previous);
    assert(blue.bytesPerRow==previous.bytesPerRow&&blue.pixelsHigh==previous.pixelsHigh);
    assert(memcmp(blue.bitmapData,previous.bitmapData,blue.bytesPerRow*blue.pixelsHigh)!=0);
    [v setFrameSize:NSMakeSize(600,30)];(void)bottomRow(v,3);
    NSBitmapImageRep *resized=[v valueForKey:@"wideHeatStrip"];
    assert(resized.pixelsWide==1800);
    v.displayMode=CB_MODE_CAROUSEL;
    assert(![v valueForKey:@"wideHeatStrip"]);
    v.displayMode=CB_MODE_WIDE;(void)bottomRow(v,2);
    assert([v valueForKey:@"wideHeatStrip"]);
    [v clearState];assert(![v valueForKey:@"wideHeatStrip"]);
    puts("PASS: wide heat strip follows backing scale, image, crossfade, layout and mode changes");
}
// Compare the cached band and its moving edge with the original full path.
// Timeline draws the two planes separately. Wide composites both in one pass.
static NSData *progressPixels(Timeline *v,NSData *geometry,int scale,double x,BOOL reference){
    NSInteger w=NSWidth(v.bounds)*scale,h=NSHeight(v.bounds)*scale;
    NSBitmapImageRep *b=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:w*4 bitsPerPixel:32];
    b.size=v.bounds.size;
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:b];
    CGContextClearRect(NSGraphicsContext.currentContext.CGContext,v.bounds);
    const TBSegment *segments=geometry.bytes;
    for(int pass=0;pass<=1;pass++){
        if(!pass&&isfinite(x)&&v.renderedMode==CB_MODE_TIMELINE)continue;
        if(pass&&isinf(x))continue;
        double head=pass?x:INFINITY;
        if(!reference){[v drawProgress:geometry at:head transient:v.resizingTrack];continue;}
        [[NSColor colorWithWhite:pass?.88:.28 alpha:1] setFill];
        NSBezierPath *path=[NSBezierPath bezierPath];
        for(NSUInteger i=0;i<geometry.length/sizeof(TBSegment);i++){
            double width=tb_segment_fill(segments[i],head);
            if(width<=0)continue;
            NSRect r=NSMakeRect(segments[i].left,11,width,5);
            if(pass&&v.renderedMode==CB_MODE_TIMELINE)[[NSBezierPath bezierPathWithRoundedRect:r xRadius:2 yRadius:2] fill];
            else [path appendBezierPathWithRoundedRect:r xRadius:2 yRadius:2];
        }
        [path fill];
    }
    [NSGraphicsContext restoreGraphicsState];
    return [NSData dataWithBytes:b.bitmapData length:h*b.bytesPerRow];
}
static void test_progress_strip(void){
    for(int mode=CB_MODE_TIMELINE;mode<=CB_MODE_WIDE;mode++){
        Timeline *v=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,243,30)];
        v.displayMode=mode;
        for(NSNumber *n in @[@8,@14,@23,@24,@32,@33,@110,@111,@537]){
            NSMutableArray *chapters=[NSMutableArray array];
            for(int i=0;i<n.intValue;i++){
                // Unequal durations put several rounded ends in one device
                // column, including the seam between two batches.
                double start=n.intValue==110?i*i/n.doubleValue:i;
                [chapters addObject:ch(start,@"")];
            }
            NSData *geometry=CBTrackSegments(chapters,3.75,235.5,n.intValue,nil);
            for(int scale=1;scale<=3;scale++)for(NSNumber *head in @[@(INFINITY),@3.75,@45.33,@121.5,@239.25])@autoreleasepool{
                NSData *ref=progressPixels(v,geometry,scale,head.doubleValue,YES);
                NSData *out=progressPixels(v,geometry,scale,head.doubleValue,NO);
                const unsigned char *a=ref.bytes,*b=out.bytes;
                // Separate raster batches can round a partially covered edge
                // differently by one unit for each composited color.
                for(NSUInteger i=0;i<ref.length;i++)assert(abs(a[i]-b[i])<=2);
                if(mode==CB_MODE_WIDE){
                    v.resizingTrack=YES;
                    NSData *live=progressPixels(v,geometry,scale,head.doubleValue,NO);
                    v.resizingTrack=NO;
                    const unsigned char *p=live.bytes;
                    for(NSUInteger i=0;i<ref.length;i++)assert(abs(a[i]-p[i])<=2);
                }
            }
        }
        [v clearState];
        assert(![v valueForKey:@"playedStrip"]&&![v valueForKey:@"trackStrip"]);
    }
    puts("PASS: dense progress bands preserve subpixel edges across chapter counts, positions and scales");
}
static void test_wide_band_threshold(void){
    for(NSNumber *count in @[@11,@12,@14,@23,@24,@537]){
        PlaybackProbe *v=[[PlaybackProbe alloc] initWithFrame:NSMakeRect(0,0,604,30)];
        v.displayMode=CB_MODE_WIDE;
        NSMutableArray *chapters=[NSMutableArray array];
        for(int i=0;i<count.intValue;i++)[chapters addObject:ch(i*300./count.doubleValue,@"Title")];
        [v acceptState:state(chapters.copy,33)];
        v.resizingTrack=YES;v.wideFraction=1;
        (void)modePixels(v,2,NO);
        assert((v.wideGeometryBars!=nil)==(count.intValue<24)&&![v valueForKey:@"playedStrip"]);
        NSData *geometry=v.wideGeometrySegments;
        v.resizingTrack=NO;
        (void)modePixels(v,2,NO);
        assert(v.wideGeometrySegments==geometry);
        NSBitmapImageRep *cached=[v valueForKey:@"playedStrip"];
        assert((cached!=nil)==(count.intValue>=12));
        v.dragging=YES;v.modeInputRect=v.modeTrackRect;
        (void)modePixels(v,2,NO);
        assert([v valueForKey:@"playedStrip"]==cached);
        v.dragging=NO;
        [v selectRemainingTime:YES];
        (void)modePixels(v,2,NO);
        CBModeMotion clock=v.clockMotion;
        assert(clock.duration==CB_CLOCK_RESIZE_SECONDS);
        clock.duration=10;clock.start=CACurrentMediaTime()-5;
        v.clockMotion=clock;
        (void)modePixels(v,2,NO);
        assert(v.wideGeometrySegments!=geometry&&[v valueForKey:@"playedStrip"]==cached);
        clock.start-=10;v.clockMotion=clock;
        (void)modePixels(v,2,NO);
        if(cached)assert([v valueForKey:@"playedStrip"]!=cached);
        [v clearState];
    }
    puts("PASS: wide progress cache waits for a stable width, then follows a fixed drag track");
}
static void test_playback_delivery(void){
    [NSApplication sharedApplication];
    NSBitmapImageRep *bitmap=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:555 pixelsHigh:30 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    PlaybackProbe *track=[[PlaybackProbe alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    NSWindow *host=[[NSWindow alloc] initWithContentRect:track.frame styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
    host.contentView=track;
    NSMutableDictionary *playing=[state(@[ch(0,@"A"),ch(120.06,@"B")],120) mutableCopy];
    playing[@"paused"]=@NO;playing[@"advancing"]=@YES;
    [track acceptState:playing.copy];[track drawDynamic];
    assert(!track.timeFadeTimer && track.modeWakeTimer.valid && track.modeNextFrameTime==120.06);
    track.repaints=0;playing[@"time"]=@120.04;[track acceptState:playing.copy];assert(!track.repaints);
    playing[@"time"]=@120.06;[track acceptState:playing.copy];assert(track.repaints>0);
    [track drawDynamic];assert(track.timeFadeTimer.valid && !track.modeWakeTimer);
    [track stopTimeFadeTimer];host.contentView=nil;
    for(int mode=CB_MODE_WIDE;mode<=CB_MODE_CAROUSEL;mode++){
        PlaybackProbe *v=[[PlaybackProbe alloc] initWithFrame:NSMakeRect(0,0,555,30)];
        v.displayMode=(CBDisplayMode)mode;
        NSWindow *window=[[NSWindow alloc] initWithContentRect:v.frame styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
        window.contentView=v;
        NSMutableDictionary *sample=[state(@[ch(0,@"A"),ch(120.1,@"B")],120) mutableCopy];
        sample[@"duration"]=@863;
        sample[@"paused"]=@NO;sample[@"advancing"]=@YES;
        [v acceptState:sample.copy];
        [v drawAlternateMode];
        NSView *clock=[v valueForKey:@"readingSurface"];
        if(@available(macOS 14.0,*)){
            if([NSProcessInfo.processInfo.arguments containsObject:@"--legacy-clock"])assert(!clock);
            else{
                assert([clock isKindOfClass:NSClassFromString(@"CBClockView")] && !clock.hidden);
                assert(NSWidth(clock.frame)>=48 && NSMaxX(clock.frame)<=NSWidth(v.bounds));
                assert(![clock hitTest:NSMakePoint(1,1)]);
            }
        }else assert(!clock);
        NSTimer *wake=v.modeWakeTimer;
        assert(wake.valid && !v.timeFadeTimer && v.modeFrameTime==120 && v.modeNextFrameTime==120.1);
        v.repaints=0;
        for(int i=1;i<=9;i++){
            sample[@"time"]=@(120+i*.01);
            [v acceptState:sample.copy];
            assert([v.state[@"time"] isEqual:sample[@"time"]]);
        }
        assert(v.repaints==0 && v.modeWakeTimer==wake);
        NSArray *originalChapters=v.state[@"chapters"];
        sample[@"chapters"]=[originalChapters mutableCopy];
        sample[@"diagnostics"]=@{@"heatCount":@3,@"heatReason":@"full scan"};
        [v acceptState:sample.copy];
        assert(v.state[@"chapters"]==originalChapters && v.modeWakeTimer==wake && !v.repaints);
        assert([v.state[@"diagnostics"][@"heatCount"] intValue]==3);
        sample[@"diagnostics"]=@{@"activeIndex":@1,@"activeTitle":@"Changed title"};
        [v acceptState:sample.copy];assert(v.repaints>0);
        v.repaints=0;
        sample[@"time"]=@120.1;
        [v acceptState:sample.copy];
        assert(v.repaints>0); // chapter boundary
        v.repaints=0;sample[@"time"]=@119.99;
        [v acceptState:sample.copy];assert(v.repaints>0); // backward jump
        sample[@"time"]=@120.05;
        for(NSString *key in @[@"paused",@"seeking",@"scrubbing",@"scrubSettling"]){
            id original=sample[key];
            v.repaints=0;sample[key]=@YES;
            [v acceptState:sample.copy];assert(v.repaints>0);
            sample[key]=original;[v acceptState:sample.copy];
        }
        v.repaints=0;sample[@"rate"]=@2;
        [v acceptState:sample.copy];assert(v.repaints>0);
        sample[@"time"]=@119.9;[v acceptState:sample.copy];[v drawAlternateMode];
        assert(v.modeNextFrameTime==120 && v.modeWakeTimer.isValid); // whole second
        v.repaints=0;[v.modeWakeTimer fire];
        assert(v.repaints>0 && !v.modeWakeTimer);
        v.repaints=0;sample[@"time"]=@119.92;
        [v acceptState:sample.copy];assert(v.repaints>0); // no future wake
        [v drawAlternateMode];
        // Touch movement drives local display updates. Neither a stationary
        // finger nor a repeated bridge reply should drive a 60 Hz redraw.
        v.dragging=YES;v.dragVideoID=sample[@"id"];[v drawAlternateMode];
        assert(!v.timeFadeTimer && !v.modeWakeTimer && v.modeNextFrameTime==0);
        v.repaints=0;[v acceptState:sample.copy];
        sample[@"time"]=@119.95;[v acceptState:sample.copy];
        assert(v.repaints==0);
        v.modeInputRect=NSMakeRect(0,0,350,30);
        [v updateDragX:70];assert(v.repaints>0);
        v.repaints=0;[v updateDragX:70];assert(v.repaints==0);
        [v updateDragX:90];assert(v.repaints>0);
        v.dragging=NO;v.dragVideoID=nil;
        v.pendingVideoID=sample[@"id"];v.pendingTime=130;v.pendingDeadline=CACurrentMediaTime()+2;
        v.seekState=CB_SEEK_DELIVERED;[v drawAlternateMode];
        v.repaints=0;[v acceptState:sample.copy];assert(!v.repaints && v.pendingSeek);
        [v finishSeek:CB_SEEK_CONFIRMED];assert(v.repaints>0);
        v.repaints=0;sample[@"chapters"]=@[ch(0,@"Changed"),ch(120.1,@"B")];
        [v acceptState:sample.copy];assert(v.repaints>0);
        double heldWidth=v.modeClockWidth;
        v.dragging=YES;[v selectRemainingTime:YES];[v drawAlternateMode];
        assert(!v.modeWakeTimer && v.modeNextFrameTime==0);
        assert(v.modeClockHeld&&v.modeClockWidth==heldWidth&&!v.clockFading);
        if(clock){
            BOOL bitmap=[NSProcessInfo.processInfo.arguments containsObject:@"--bitmap-clock"];
            // Only the SwiftUI path swaps a live host for the scrub atlas.
            assert(clock.subviews.firstObject.hidden==!bitmap && !clock.hidden);
            assert([[v valueForKey:@"sentReading"] isEqual:@"01:59"]);
        }
        v.dragging=NO;[v drawAlternateMode];
        assert(!v.modeClockHeld&&v.clockMotion.to>heldWidth&&v.timeFadeTimer.isValid);
        if(clock){
            assert([[v valueForKey:@"sentReading"] isEqual:@"−12:24"]);
            if(!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion)
                assert(!clock.subviews.firstObject.hidden);
        }else assert(v.clockFading);
        [v stopTimeFadeTimer];
        window.contentView=nil;
        assert(!clock || clock.hidden);
    }
    [NSGraphicsContext restoreGraphicsState];
    puts("PASS: live playback timer, time-only samples and immediate input/metadata changes");
}
static void test_scroll_scheduler(void){
    PlaybackProbe *v=[[PlaybackProbe alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    NSWindow *host=[[NSWindow alloc] initWithContentRect:v.frame styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
    host.contentView=v;
    [v updateTimeFadeTimer:YES];
    NSTimer *previous=v.timeFadeTimer;
    assert(previous.valid);
    v.carouselPan=(CBCarouselPan){.running=true};
    [v updateTimeFadeTimer:YES];
    if(@available(macOS 14.0,*)){
        CADisplayLink *link=[v valueForKey:@"scrollLink"];
        // Headless or slow displays fall back to the normal frame timer.
        assert((link!=nil)!=v.timeFadeTimer.valid);
        if(link)assert(!previous.valid&&link.preferredFrameRateRange.maximum==60);
        [v updateTimeFadeTimer:YES];
        assert(link==[v valueForKey:@"scrollLink"]);
    }else assert(v.timeFadeTimer.valid);
    v.carouselPan=(CBCarouselPan){0};
    [v updateTimeFadeTimer:YES];
    assert(v.timeFadeTimer.valid&&![v valueForKey:@"scrollLink"]);
    v.titleScroll=(CBTitleScroll){.manual=true,.pan={.running=true}};
    [v updateTimeFadeTimer:YES];
    assert(([v valueForKey:@"scrollLink"]!=nil)!=v.timeFadeTimer.valid);
    [v updateTimeFadeTimer:NO];
    assert(!v.timeFadeTimer&&![v valueForKey:@"scrollLink"]);
    [v updateTimeFadeTimer:YES];
    host.contentView=nil;
    assert(!v.timeFadeTimer&&![v valueForKey:@"scrollLink"]);
    puts("PASS: one frame source while coasting, with timer fallback and teardown on detach");
}
static void test_reduced_scrolling(void){
    PlaybackProbe *v=[[PlaybackProbe alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    NSString *longTitle=[@"" stringByPaddingToLength:150 withString:@"Long title " startingAtIndex:0];
    NSArray *chapters=@[ch(0,longTitle),ch(100,longTitle),ch(200,longTitle)];
    v.displayMode=CB_MODE_CAROUSEL;
    [v acceptState:state(chapters,1)];
    double t=CACurrentMediaTime();
    [v updateAlternateLayoutAt:t time:1];
    [v beginX:100 at:t];[v endX:50 at:t+.05];
    assert(v.carouselPan.running);
    v.reduced=YES;
    [v updateAlternateLayoutAt:t+.1 time:1];
    assert(!v.carouselPan.running&&v.carouselOffset==-50);
    [v updateAlternateLayoutAt:t+2 time:1];
    assert(v.carouselOffset==0&&!cb_motion_active(v.carouselMotion,t+2));
    [v beginX:100 at:t+2];[v endX:170 at:t+2.05];
    assert(!v.carouselPan.running&&v.carouselOffset==0);
    (void)bottomRow(v,2);
    assert(!v.modeMarqueeAnimating&&!v.modeMarquees.count);
    // With no slide, the edge fade starts on the first layout at the
    // destination rather than on a later animation frame.
    [v resetModeLayout];
    [v updateAlternateLayoutAt:1 time:1];
    assert(v.carouselEdges.leftAlpha==0&&v.carouselEdges.rightAlpha==1);
    [v updateAlternateLayoutAt:2 time:201];
    assert(v.carouselOffset==NSWidth(v.carouselViewport)-v.carouselLength);
    assert(!cb_motion_active(v.carouselMotion,2)&&cb_carousel_edges_active(v.carouselEdgeState));
    [v updateAlternateLayoutAt:2+CB_FADE_OUT_SECONDS time:201];
    assert(v.carouselEdges.leftAlpha==1&&v.carouselEdges.rightAlpha==0);
    assert(!cb_carousel_edges_active(v.carouselEdgeState));
    v.displayMode=CB_MODE_WIDE;
    [v updateAlternateLayoutAt:t+3 time:1];
    (void)bottomRow(v,2);
    assert(!v.titleScroll.saved.valid&&!v.modeMarqueeAnimating);
    [v beginX:80 at:t+3];[v endX:20 at:t+3.05];
    assert(v.titleScroll.manual&&v.titleScroll.x==-60&&!v.titleScroll.pan.running);
    [v cancelInput];
    puts("PASS: reduced motion stops coasting, spring, automatic scrolling and animated return");
}
static void test_queued_scroll_input(void){
    PlaybackProbe *v=[[PlaybackProbe alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    v.displayMode=CB_MODE_CAROUSEL;
    NSMutableArray *chapters=[NSMutableArray array];
    for(int i=0;i<20;i++)[chapters addObject:ch(10*i,@"A reasonably long title")];
    [v acceptState:state(chapters,1)];
    __block int previews=0,cancels=0,ends=0,seeks=0;
    v.command=^(NSString *op,double t,NSString *gesture){
        if([op isEqual:@"scrubPreview"])previews++;
        if([op isEqual:@"scrubCancel"])cancels++;
        if([op isEqual:@"scrubEnd"])ends++;
        if([op isEqual:@"seek"])seeks++;
    };
    // Process the entire gesture a second late. Movement and lift both
    // preceded the hold deadline, even if the timer won the run-loop race.
    for(int timerFirst=0;timerFirst<2;timerFirst++){
        double t=CACurrentMediaTime()-1;
        [v resetModeLayout];[v updateAlternateLayoutAt:t time:1];
        [v beginX:80 at:t];
        assert(v.carouselTracking&&v.carouselHoldTimer);
        if(timerFirst)[v activateCarouselHoldAt:v.carouselHoldDeadline+.01];
        [v moveInputToX:40 at:t+.05];
        [v endX:40 at:t+.06];
        assert(!v.carouselTracking&&!v.carouselScrubbing&&!v.dragging&&!v.carouselHoldTimer);
        assert(!seeks&&!ends&&previews==timerFirst&&cancels==timerFirst);
        assert(v.carouselPan.running&&fabs(v.carouselPan.speed+800)<.001);
        // A backlog must not consume the animation before it is drawn.
        assert(v.carouselPan.released>=t+1);
        [v updateAlternateLayoutAt:v.carouselPan.released+1./60 time:1];
        assert(v.carouselPan.running&&v.carouselOffset< -40&&v.carouselOffset> -54);
    }
    // A coalesced touch can deliver its only motion in the final event.
    double t=CACurrentMediaTime()-1;
    [v resetModeLayout];[v updateAlternateLayoutAt:t time:1];
    [v beginX:80 at:t];
    [v endX:20 at:t+.06];
    assert(v.carouselOffset==-60&&!seeks&&!ends&&previews==1);
    [v resetModeLayout];[v updateAlternateLayoutAt:t time:1];
    [v beginX:80 at:t];
    [v activateCarouselHoldAt:v.carouselHoldDeadline+.01];
    [v endX:80 at:t+.04];
    assert(seeks==1&&!ends&&cancels==2&&!v.dragging);
    [v cancelInput];
    v.displayMode=CB_MODE_WIDE;
    NSString *longTitle=[@"" stringByPaddingToLength:150 withString:@"Long title " startingAtIndex:0];
    [v acceptState:state(@[ch(0,longTitle)],1)];
    [v updateAlternateLayoutAt:t time:1];
    [v beginX:60 at:t];[v endX:30 at:t+.05];
    CBTitleScroll title=v.titleScroll;
    assert(title.pan.running&&title.pan.released>=t+1);
    cb_title_step(&title,title.pan.released+1./60);
    assert(title.x< -30&&title.x> -40);
    [v cancelInput];
    puts("PASS: delayed scroll input, visible coast, hold race, coalesced release and tap recovery");
}
static void test_carousel_metrics(void){
    Timeline *v=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    NSArray *chapters=@[ch(0,@"A"),ch(100,@"Chapter two"),ch(200,@"")];
    v.displayMode=CB_MODE_CAROUSEL;
    [v acceptState:state(chapters,100)];
    [v updateAlternateLayoutAt:1 time:100];
    NSData *metrics=v.carouselTitleSizes,*geometry=v.carouselGeometry;
    assert(metrics.length==chapters.count*sizeof(NSSize)&&v.carouselActive==1);
    // Neither an equivalent full reply nor a viewport resize that leaves
    // the widest card uncapped needs to rebuild any card positions.
    [v acceptState:state(@[ch(0,@"A"),ch(100,@"Chapter two"),ch(200,@"")],110)];
    [v updateAlternateLayoutAt:2 time:110];
    assert(v.carouselGeometry==geometry&&v.carouselTitleSizes==metrics);
    [v setFrameSize:NSMakeSize(300,30)];
    [v updateAlternateLayoutAt:3 time:110];
    assert(v.carouselGeometry==geometry&&v.carouselTitleSizes==metrics);
    [v setFrameSize:NSMakeSize(171,30)];
    [v updateAlternateLayoutAt:3.1 time:110];
    assert(v.carouselGeometry!=geometry&&v.carouselTitleSizes==metrics);
    v.displayMode=CB_MODE_WIDE;v.displayMode=CB_MODE_CAROUSEL;
    [v updateAlternateLayoutAt:4 time:110];
    assert(v.carouselTitleSizes==metrics);
    [v acceptState:state(@[ch(0,@"A much wider replacement"),chapters[1],chapters[2]],110)];
    [v updateAlternateLayoutAt:5 time:110];
    assert(v.carouselTitleSizes!=metrics);
    assert(((const NSSize *)v.carouselTitleSizes.bytes)[0].width>((const NSSize *)metrics.bytes)[0].width);
    [v clearState];assert(!v.carouselTitleSizes&&!v.carouselGeometry);
    // Run the asynchronous path even on hosts with Reduce Motion enabled.
    NSArray *titles=@[@"한글", @"Chapter 2", @"👨‍👧", @"e\u0301", @"مرحبا", @""];
    NSMutableArray *large=[NSMutableArray array];
    for(int i=0;i<200;i++)[large addObject:ch(i,titles[i%titles.count])];
    NSDictionary *sample=state(large.copy,70);
    [v acceptState:sample];[v prepareCarouselTitles];
    assert(v.carouselMeasurement);
    double until=CACurrentMediaTime()+3;
    while(v.carouselMeasurement&&CACurrentMediaTime()<until)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    assert(!v.carouselMeasurement&&v.measuredChapters==sample[@"chapters"]);
    NSData *prepared=v.carouselTitleSizes;
    [v clearState];[v acceptState:sample];[v updateAlternateLayoutAt:6 time:70];
    assert([v.carouselTitleSizes isEqualToData:prepared]);
    [v clearState];[v acceptState:sample];[v prepareCarouselTitles];
    NSOperation *oldJob=v.carouselMeasurement;
    [v acceptState:state(chapters,1)];
    [oldJob waitUntilFinished];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    assert(!v.carouselTitleSizes&&!v.carouselMeasurement);
    [v acceptState:sample];[v prepareCarouselTitles];
    v.displayMode=CB_MODE_WIDE;
    assert(!v.carouselMeasurement);
    [v clearState];
    puts("PASS: carousel title metrics survive viewport and mode changes, then expire with the chapter list");
}
static void test_carousel_pan(void){
    const double view=320,length=1500;
    assert(cb_pan_drag(320,200,60,90)==60);
    double a=cb_pan_drag(view,length,0,50),b=cb_pan_drag(view,length,0,100);
    assert(a>0&&b>a&&b-a<a);
    assert(fabs(cb_pan_drag(view,length,a,0)-a)<1e-8);
    assert(fabs(cb_pan_drag(view,length,view-length,-50)-(view-length-a))<1e-8);
    CBCarouselPan sample={.sampleX=-100};
    cb_pan_sample(&sample,-130,.02);
    cb_pan_release(&sample,view,length,-130,.03);
    assert(sample.running&&cb_pan_value(&sample,view,length,.06)<-130);
    cb_pan_release(&sample,view,length,-130,.22);
    assert(!sample.running);
    for(int speed=-3600;speed<=3600;speed+=100){
        for(int origin=-1240;origin<=60;origin+=20){
            double final=0;
            for(int hz=30;hz<=120;hz*=2){
                CBCarouselPan p={.speed=speed};
                cb_pan_release(&p,view,length,origin,0);
                double x=origin;
                for(int frame=0;frame<=3*hz&&p.running;frame++){
                    x=cb_pan_value(&p,view,length,(double)frame/hz);
                    assert(isfinite(x)&&x>=view-length-84&&x<=84);
                }
                assert(!p.running&&x>=view-length&&x<=0);
                if(hz>30)assert(fabs(x-final)<1e-6);
                final=x;
            }
        }
    }
    CBCarouselPan edge={.speed=1200};
    cb_pan_release(&edge,view,length,-4,0);
    assert(cb_pan_value(&edge,view,length,.05)>0);
    assert(cb_pan_value(&edge,view,length,2)==0&&!edge.running);
}
static void test_wide_title_scroll(void){
    CBTitleScroll s={.x=-65,.saved={.offset=65,.last=1,.valid=true}};
    assert(!cb_title_begin(&s,100,99,50,1,false));
    assert(!cb_title_begin(&s,100,400,110,1,false));
    assert(cb_title_begin(&s,100,400,50,1,false));
    cb_title_move(&s,10,1.04);
    assert(s.x==-105);
    cb_title_end(&s,1.04);
    assert(s.pan.running);
    cb_title_step(&s,1.09);assert(s.x < -105);
    cb_title_step(&s,4);
    assert(!s.pan.running&&s.returnAt==4+CB_CAROUSEL_BROWSE_SECONDS);
    double parked=s.x,back=s.returnAt;
    cb_title_step(&s,back-.01);assert(s.x==parked);
    cb_title_step(&s,back+CB_CAROUSEL_SLIDE_SECONDS*.5);
    assert(fabs(s.x-(parked-65)*.5)<1e-6);
    double done=back+CB_CAROUSEL_SLIDE_SECONDS;
    cb_title_step(&s,done);assert(!s.manual&&s.x==-65);
    assert(fabs(cb_marquee_step(&s.saved,400,100,done+.1)-65-.1*CB_MARQUEE_SPEED)<1e-6);
    s=(CBTitleScroll){.x=-300,.saved={.offset=300,.atEnd=true,.valid=true,.last=9,.holdUntil=12}};
    assert(cb_title_begin(&s,100,400,50,10,false));
    cb_title_move(&s,0,10.03);assert(s.x < -300&&s.x > -350);
    cb_title_end(&s,10.03);cb_title_step(&s,11);
    assert(s.x==-300&&!s.pan.running);
    cb_title_step(&s,14);assert(!s.manual&&s.saved.holdUntil==16);
    assert(cb_marquee_step(&s.saved,400,100,15.99)==300);
    assert(cb_marquee_step(&s.saved,400,100,16)==0);
    s=(CBTitleScroll){.x=-50};
    assert(cb_title_begin(&s,100,400,50,20,false));
    cb_title_move(&s,20,20.04);cb_title_end(&s,20.04);cb_title_step(&s,20.08);
    double caught=s.x;
    assert(cb_title_begin(&s,100,400,60,20.08,false));
    assert(!s.pan.running&&s.x==caught);
    cb_title_move(&s,80,20.1);cb_title_end(&s,20.3);cb_title_step(&s,24);
    assert(s.x==caught);
}
@interface ClockProbe : NSView
@property NSInteger updates;
@property(copy) NSString *reading;
@end
@implementation ClockProbe
- (CGFloat)readingWidthForTotal:(NSString *)total { return 58; }
- (CGFloat)readingInsetForRemaining:(BOOL)remaining {return remaining?.5:9;}
- (void)resetReading { self.reading=nil; }
- (void)updateReading:(NSString *)text elapsed:(NSInteger)seconds remaining:(BOOL)remaining animate:(BOOL)animate {
    self.updates++;self.reading=text;
}
@end
static void test_clock_delivery(void){
    Timeline *v=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    v.renderedMode=CB_MODE_WIDE;
    ClockProbe *probe=[[ClockProbe alloc] initWithFrame:NSZeroRect];
    [v setValue:probe forKey:@"readingSurface"];
    NSView *duration=[[NSClassFromString(@"CBDurationView") alloc] initWithFrame:NSZeroRect];
    assert(duration);
    [v setValue:duration forKey:@"durationView"];
    NSDictionary *font=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:15 weight:NSFontWeightRegular]};
    CBClockWidths widths=[v clockWidthsForTotal:@"5:00" attributes:font];
    assert(widths.remaining-widths.elapsed==8.5);
    CGFloat clockWidth=widths.host;
    void (^draw)(double,CGFloat)=^(double t,CGFloat alpha){
        NSString *s=[v clockAt:t duration:300 total:@"5:00"];
        [v drawClockLabel:s rect:NSMakeRect(555-clockWidth,0,clockWidth,30) attributes:font alpha:alpha upper:NO];
    };
    for(int i=0;i<600;i++)draw(12+i/60.,1);
    assert(NSWidth(probe.frame)>=58 && NSMaxX(probe.frame)==NSMinX(duration.frame));
    assert(floor(NSMinX(duration.frame))==NSMinX(duration.frame) && NSMaxX(duration.frame)<=555);
    assert(probe.updates==10);assert([probe.reading isEqual:@"0:21"]);
    assert([[duration valueForKey:@"text"] isEqual:@" / 5:00"]);
    v.remainingTime=YES;
    draw(21.5,1);
    assert(probe.updates==11 && [probe.reading isEqual:@"−4:39"]);
    draw(215,1);
    assert(probe.updates==12 && [probe.reading isEqual:@"−1:25"]);
    draw(215,0);
    assert(probe.hidden && duration.hidden);
    draw(215,1);
    assert(probe.updates==13 && !probe.hidden && !duration.hidden);
}
static double contentEnd(Timeline *v){
    return NSMaxX(v.renderedMode==CB_MODE_WIDE?v.modeTrackRect:v.carouselViewport);
}
// Only the wheel event fields consumed by Timeline. Never post a system event.
@interface WheelSample : NSObject
@property NSEventPhase phase,momentumPhase;
@property CGFloat scrollingDeltaX,scrollingDeltaY;
@property BOOL hasPreciseScrollingDeltas;
@property NSTimeInterval timestamp;
@end
@implementation WheelSample
@end

static void test_wheel_clock_hold(void){
    ScrollProbe *v=[[ScrollProbe alloc] initWithFrame:NSMakeRect(0,0,400,30)];
    v.displayMode=CB_MODE_CAROUSEL;
    NSMutableArray *chapters=[NSMutableArray array];
    for(int i=0;i<15;i++)[chapters addObject:ch(20*i,@"Example")];
    [v acceptState:state(chapters,140)];
    [v updateAlternateLayoutAt:CACurrentMediaTime() time:140];
    double edge=contentEnd(v);
    WheelSample *event=[WheelSample new];
    event.scrollingDeltaX=-5;event.hasPreciseScrollingDeltas=YES;
    event.momentumPhase=NSEventPhaseChanged;event.timestamp=CACurrentMediaTime();
    [v scrollWheel:(id)event];[v selectRemainingTime:YES];
    [v updateAlternateLayoutAt:CACurrentMediaTime() time:140];
    assert(v.carouselWheel.tracking&&!v.carouselPan.running&&v.modeClockHeld&&contentEnd(v)==edge);
    event.momentumPhase=NSEventPhaseEnded;event.scrollingDeltaX=0;event.timestamp+=.01;
    [v scrollWheel:(id)event];
    double now=CACurrentMediaTime();
    [v updateAlternateLayoutAt:now time:140];[v updateAlternateLayoutAt:now+.5 time:140];
    assert(!v.carouselWheel.tracking&&!v.modeClockHeld&&contentEnd(v)<edge);
    [v clearState];
}
static void test_clock_layout(void){
    for(int mode=CB_MODE_WIDE;mode<=CB_MODE_CAROUSEL;mode++){
        ScrollProbe *v=[[ScrollProbe alloc] initWithFrame:NSMakeRect(0,0,604,30)];
        v.displayMode=mode;
        NSMutableArray *chapters=[NSMutableArray array];
        for(int i=0;i<15;i++)[chapters addObject:ch(20*i,@"Example")];
        [v acceptState:state(chapters,45)];
        [v updateAlternateLayoutAt:0 time:45];
        const double end=contentEnd(v),start=NSMinX(v.modeTrackRect);
        const double sign=v.modeClockWidths.remaining-v.modeClockWidths.elapsed;
        assert(sign>4 && sign<16);
        TBPanelLayout panel=tb_panel_layout(684);
        double gap=panel.timelineX-panel.buttonWidth;
        assert(fabs(604-v.modeClockWidths.elapsed-end-gap)<.001);
        NSData *cards=v.carouselGeometry;
        [v selectRemainingTime:YES];
        double previous=end;
        for(int i=0;i<=24;i++){
            [v updateAlternateLayoutAt:1+i/60. time:45];
            assert(NSMinX(v.modeTrackRect)==start&&contentEnd(v)<=previous+.001);
            assert(fabs(604-v.modeClockWidth-contentEnd(v)-gap)<.001);
            if(i==6)assert(contentEnd(v)<end&&contentEnd(v)>end-sign);
            previous=contentEnd(v);
        }
        assert(fabs(604-v.modeClockWidths.remaining-contentEnd(v)-gap)<.001);
        assert(v.carouselGeometry==cards);
        // A gutter tap must never start a seek or switch formats.
        double edge=contentEnd(v);
        [v beginX:edge+gap*.5 at:2];
        assert(!v.clockTracking&&!v.dragging&&!v.carouselTracking);
        [v endX:edge+gap*.5 at:2.01];
        [v beginX:edge+gap+1 at:2.1];assert(v.clockTracking);
        [v endX:edge+gap+1 at:2.11];assert(!v.remainingTime);
        [v updateAlternateLayoutAt:3 time:45];
        [v updateAlternateLayoutAt:3.2 time:45];
        double caught=contentEnd(v);
        assert(caught>edge&&caught<end);
        // Stop mid-transition at the exact last presented width. The
        // display mode and the input map must use the same edge.
        [v beginX:caught-1 at:4];
        assert(v.dragging||v.carouselTracking);
        [v updateAlternateLayoutAt:4.1 time:45];
        [v updateAlternateLayoutAt:5.1 time:45];
        assert(v.modeClockHeld&&contentEnd(v)==caught);
        if(mode==CB_MODE_WIDE){
            [v updateDragX:caught];
            assert(NSEqualRects(v.modeTrackRect,v.modeInputRect)&&v.dragTime==300);
        }
        [v cancelInput];
        [v updateAlternateLayoutAt:6 time:45];assert(contentEnd(v)==caught);
        [v updateAlternateLayoutAt:7 time:45];assert(contentEnd(v)==end);
        // Safari scrubbing and its final acknowledgement hold the same
        // input surface even when the menu changes twice in quick succession.
        for(NSString *key in @[@"scrubbing",@"scrubSettling"]){
            NSMutableDictionary *stateWithScrub=[v.state mutableCopy];
            stateWithScrub[key]=@YES;v.state=stateWithScrub;
            [v selectRemainingTime:YES];
            [v updateAlternateLayoutAt:8 time:45];
            [v updateAlternateLayoutAt:9 time:45];
            assert(v.modeClockHeld&&contentEnd(v)==end);
            [stateWithScrub removeObjectForKey:key];
            [v selectRemainingTime:NO];
            [v updateAlternateLayoutAt:10 time:45];assert(contentEnd(v)==end&&!v.modeClockHeld);
        }
        // Switch while a spring is moving, then finish without new input.
        if(mode==CB_MODE_CAROUSEL){
            CBCarouselPan pan={.running=true,.origin=4,.released=11};
            v.carouselPan=pan;
            [v selectRemainingTime:YES];[v updateAlternateLayoutAt:11.01 time:45];
            assert(v.carouselPan.running&&v.modeClockHeld&&contentEnd(v)==end);
            [v updateAlternateLayoutAt:12 time:45];
            assert(!v.carouselPan.running&&contentEnd(v)==end);
            [v updateAlternateLayoutAt:12.01 time:45];
            [v updateAlternateLayoutAt:12.5 time:45];assert(contentEnd(v)==edge);
        }
        v.reduced=YES;
        [v selectRemainingTime:NO];[v updateAlternateLayoutAt:13 time:45];
        assert(contentEnd(v)==end&&!cb_motion_active(v.clockMotion,13));
        [v selectRemainingTime:YES];[v updateAlternateLayoutAt:13.1 time:45];
        assert(contentEnd(v)==edge&&!cb_motion_active(v.clockMotion,13.1));
        [v clearState];
    }
    // Catch a capped, still-resizing title. Its own width must also stay
    // fixed while the title is held or coasting, not just the clock width.
    ScrollProbe *v=[[ScrollProbe alloc] initWithFrame:NSMakeRect(0,0,360,30)];
    v.displayMode=CB_MODE_WIDE;
    [v acceptState:state(@[ch(0,@"A title wide enough to fill the entire viewport more than once")],15)];
    [v updateAlternateLayoutAt:1 time:15];
    [v selectRemainingTime:YES];
    [v updateAlternateLayoutAt:2 time:15];[v updateAlternateLayoutAt:2.06 time:15];
    NSRect caught=v.modeTrackRect;
    assert(cb_motion_active(v.wideMotion,2.06)&&cb_motion_active(v.clockMotion,2.06));
    assert([v beginTitleAt:40 time:2.06]);
    [v moveTitleTo:10 release:NO time:2.1];
    [v updateAlternateLayoutAt:2.3 time:15];
    assert(NSEqualRects(caught,v.modeTrackRect));
    [v moveTitleTo:5 release:YES time:2.32];
    assert(v.titleScroll.pan.running);
    [v updateAlternateLayoutAt:2.4 time:15];
    assert(NSEqualRects(caught,v.modeTrackRect));
    [v cancelInput];[v updateAlternateLayoutAt:3 time:15];
    assert(NSEqualRects(caught,v.modeTrackRect));
    [v updateAlternateLayoutAt:3.5 time:15];
    assert(NSMaxX(v.modeTrackRect)<NSMaxX(caught)&&NSMinX(v.modeTrackRect)<NSMinX(caught));
    puts("PASS: shared control gaps, clock motion, held input, hit testing, spring release and reduced motion");
}
int main(void){@autoreleasepool{
    test_chapter_lookup();
    test_playback_delivery();
    test_label_strip();
    test_wide_heat_strip();
    test_progress_strip();
    test_wide_band_threshold();
    test_carousel_text();
    test_carousel_metrics();
    test_clock_delivery();
    test_clock_layout();
    test_wheel_clock_hold();
    assert(cb_clock_phase(-1,1,0)==-1);
    assert(cb_clock_phase(-1,1,.12)==0);
    assert(cb_clock_phase(1,0,.12)==0);
    assert(cb_clock_phase(1,0,.24)==-1);
    assert(cb_clock_phase(-1,1,.24)==1);
    double interrupted=cb_clock_phase(-1,1,.06);
    assert(interrupted==-.5&&cb_clock_phase(interrupted,0,.06)==-1);

    test_wide_title_scroll();
    NSDictionary *labelFont=@{NSFontAttributeName:[NSFont systemFontOfSize:8]};
    for(NSString *first in @[@"대",@"W",@"e\u0301",@"👩‍💻"]){
        NSString *title=[first stringByAppendingString:@"한민국 긴 제목"];
        CGFloat one=[first sizeWithAttributes:labelFont].width;
        NSString *dotted=[first stringByAppendingString:@"..."];
        assert([CBFitTitle(title,one,labelFont) isEqualToString:first]);
        assert(CBFitTitle(title,one-.01,labelFont).length==0);
        assert([CBFitTitle(title,[dotted sizeWithAttributes:labelFont].width,labelFont) isEqualToString:dotted]);
        assert([CBFitTitle(title,[title sizeWithAttributes:labelFont].width,labelFont) isEqualToString:title]);
    }
    test_carousel_pan();
    test_scroll_scheduler();
    test_reduced_scrolling();
    test_queued_scroll_input();
    for(int i=0;i<=100;i++){
        double w=49.9+i*.002;
        double dots=cb_dots_alpha(w,50,49.9,50.1);
        assert(dots==cb_dots_alpha(w,50,50.1,49.9));
        assert(fabs(dots-cb_label_ease(1-i*.01))<1e-9);
        assert(cb_dots_alpha(w,55,49.9,50.1)==1);
        assert(cb_dots_alpha(w,49,49.9,50.1)==0);
    }
    CBModeMotion still={0},changing={20,80,1,.25,true};
    assert(!cb_track_moving(false,0,false,still,1));
    assert(!cb_track_moving(true,0,false,still,1));
    assert(cb_track_moving(true,.5,false,still,1));
    assert(!cb_track_moving(true,1,false,still,1));
    assert(cb_track_moving(false,0,false,changing,1.24));
    assert(!cb_track_moving(false,0,false,changing,1.25));
    assert(!cb_track_moving(false,0,true,changing,1.1));
    for(int n=1;n<=300;n++){
        CBBottomLabel prev=cb_bottom_label(0,n,8);
        for(int i=1;i<=5200;i++){
            double w=i/16.0;
            CBBottomLabel cur=cb_bottom_label(w,n,8);
            assert(cur.opacity>=prev.opacity&&cur.opacity<=1);
            assert(cur.dotsAlpha<=prev.dotsAlpha&&cur.dotsAlpha>=0);
            assert(prev.dotsAlpha-cur.dotsAlpha<=.016);
            assert(cur.fadeStart>=0&&cur.fadeStart<=cur.dotsX);
            assert(cur.dotsX>=prev.dotsX&&cur.dotsX-prev.dotsX<=.0625);
            if(w>=n)assert(cur.dotsAlpha==0&&cur.left==(w-n)*.5);
            if(w<=8)assert(cur.opacity==0);
            if(w>=14&&w<=n-6)assert(cur.dotsAlpha==1&&cur.dotsX+8==w);
            prev=cur;
        }
    }
    Timeline *clockView=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    [clockView acceptState:state(@[ch(0,@"Title")],12)];
    __block int changes=0;
    clockView.clockChanged=^(BOOL remaining){(void)remaining;changes++;};
    clockView.displayMode=CB_MODE_WIDE;
    [clockView beginX:540];[clockView endX:540 at:1];
    assert(clockView.remainingTime&&changes==1&&!clockView.dragging);
    clockView.displayMode=CB_MODE_TIMELINE;
    assert([[clockView clockAt:599.9 duration:1409 total:@"23:29"] isEqual:@"−13:30 / 23:29"]);
    assert([[clockView clockAt:1410 duration:1409 total:@"23:29"] isEqual:@"−00:00 / 23:29"]);
    clockView.displayMode=CB_MODE_CAROUSEL;
    [clockView beginX:540];[clockView endX:540 at:2];
    assert(!clockView.remainingTime&&changes==2&&!clockView.carouselTracking);
    [clockView beginX:540];[clockView endX:500 at:3];
    [clockView beginX:540];[clockView cancelInput];[clockView endX:540 at:4];
    clockView.clockLocked=YES;
    [clockView beginX:540];[clockView endX:540 at:5];
    assert(!clockView.remainingTime&&changes==2);
    [clockView selectRemainingTime:YES];
    assert(clockView.remainingTime&&changes==3);
    ScrollProbe *v=[[ScrollProbe alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    v.reduced=NO;
    assert(v.displayMode==CB_MODE_TIMELINE);
    NSArray *chapters=@[ch(0,@"Intro"),ch(10,@"A much longer chapter title that must fade at the right edge"),ch(100,@"End")];
    [v acceptState:state(chapters,1)];v.displayMode=CB_MODE_WIDE;
    [v updateAlternateLayoutAt:1 time:1];double first=v.modeTrackRect.size.width;
    [v updateAlternateLayoutAt:2 time:11];assert(fabs(v.modeTrackRect.size.width-first)<.01);
    assert([v.wideShownTitleKey.lastObject isEqual:@"Intro"]&&v.wideTitleFade.alpha==1);
    [v updateAlternateLayoutAt:2+CB_FADE_OUT_SECONDS*.5 time:11];assert(fabs(v.wideTitleFade.alpha-.5)<1e-8);
    assert([v.wideShownTitleKey.lastObject isEqual:@"Intro"]);
    [v updateAlternateLayoutAt:2+CB_FADE_OUT_SECONDS time:11];assert(v.wideTitleFade.alpha==0);
    assert([v.wideShownTitleKey.lastObject isEqual:chapters[1][@"title"]]);
    [v updateAlternateLayoutAt:3 time:11];assert(v.wideTitleFade.alpha==1&&v.modeTrackRect.size.width<first&&v.modeTrackRect.size.width>=50);
    // A rapid seek during fade-out swaps directly to the latest title.
    [v updateAlternateLayoutAt:3.1 time:1];
    [v updateAlternateLayoutAt:3.2 time:101];
    [v updateAlternateLayoutAt:3.31 time:101];assert(v.wideTitleFade.alpha==0&&[v.wideShownTitleKey.lastObject isEqual:@"End"]);
    // Chapter text changes while a website drag is held, but the axis stays
    // fixed even if the initial layout was in the middle of a resize.
    [v updateAlternateLayoutAt:3.42 time:101];
    NSRect heldTrack=v.modeTrackRect;
    NSMutableDictionary *web=[state(chapters,101) mutableCopy];
    web[@"scrubbing"]=@YES;web[@"scrubTime"]=@11;
    [v acceptState:web.copy];
    for(int i=0;i<80;i++)[v updateAlternateLayoutAt:4+i/60. time:11];
    assert(NSEqualRects(heldTrack,v.modeTrackRect)&&[v.wideShownTitleKey.lastObject isEqual:chapters[1][@"title"]]);
    web[@"scrubbing"]=@NO;web[@"scrubSettling"]=@YES;[v acceptState:web.copy];
    [v updateAlternateLayoutAt:6 time:11];assert(NSEqualRects(heldTrack,v.modeTrackRect));
    [v acceptState:state(chapters,11)];[v updateAlternateLayoutAt:7 time:11];[v updateAlternateLayoutAt:8 time:11];
    assert(NSWidth(v.modeTrackRect)<NSWidth(heldTrack));
    // Restore the long-title geometry before the existing input checks.
    [v resetModeLayout];[v updateAlternateLayoutAt:3.5 time:11];
    __block int seeks=0;__block double target=-1;v.command=^(NSString *op,double t,NSString *g){(void)g;if([op isEqual:@"seek"]){seeks++;target=t;}};
    [v beginX:0];assert(!v.dragging);[v endX:0 at:4];
    Timeline *reader=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,360,30)];
    [reader acceptState:state(chapters,11)];reader.displayMode=CB_MODE_WIDE;
    [reader updateAlternateLayoutAt:1 time:11];reader.command=v.command;
    [reader beginX:40];assert(reader.titleScroll.tracking&&!reader.dragging);
    [reader moveTitleTo:10 release:NO time:reader.titleScroll.pan.sampleTime+.03];assert(reader.titleScroll.x==-30);
    [reader endX:10 at:2];assert(!reader.titleScroll.tracking&&reader.titleScroll.manual&&seeks==0);
    [reader updateAlternateLayoutAt:2 time:101];
    [reader updateAlternateLayoutAt:2+CB_FADE_OUT_SECONDS time:101];
    assert(!reader.titleScroll.manual);
    double mid=NSMidX(v.modeTrackRect);[v beginX:mid];assert(v.dragging);
    NSRect captured=v.modeInputRect;
    [v updateAlternateLayoutAt:4 time:101];assert(NSEqualRects(captured,v.modeTrackRect));
    [v endX:mid at:v.inputBeganAt+1];assert(seeks==1&&target>100&&target<200);
    // Timeline and wide both send preview and commit for a continuous drag.
    for(int mode=CB_MODE_TIMELINE;mode<=CB_MODE_WIDE;mode++){
        Timeline *drag=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,555,30)];
        [drag acceptState:state(chapters,1)];drag.displayMode=(CBDisplayMode)mode;
        [drag updateAlternateLayoutAt:1 time:1];
        NSRect track=mode==CB_MODE_WIDE?drag.modeTrackRect:drag.bounds;
        __block int previewCount=0,commitCount=0;__block NSString *previewGesture=nil;
        drag.command=^(NSString *op,double t,NSString *g){
            if([op isEqual:@"scrubPreview"]){previewCount++;previewGesture=g;assert(t>0&&t<300);}
            if([op isEqual:@"scrubEnd"]){commitCount++;assert([g isEqual:previewGesture]);assert(t>0&&t<300);}
        };
        [drag beginX:NSMinX(track)+NSWidth(track)*.2];
        [drag updateDragX:NSMinX(track)+NSWidth(track)*.5];[drag sendScrubPreview];
        assert(drag.dragging&&drag.moved&&previewCount==1);
        [drag acceptState:state(chapters,2)];assert(drag.dragging);
        [drag acceptState:state(@[],2)];assert(drag.dragging&&[drag.state[@"chapters"] count]==3);
        NSMutableDictionary *settling=[state(chapters,2) mutableCopy];settling[@"scrubSettling"]=@YES;settling[@"scrubTime"]=@2;
        [drag acceptState:settling];assert(drag.dragging&&![drag.state[@"scrubSettling"] boolValue]);
        [drag endX:NSMinX(track)+NSWidth(track)*.75 at:drag.inputBeganAt+1];
        assert(commitCount==1&&!drag.dragging);
    }
    v.displayMode=CB_MODE_CAROUSEL;assert(v.state!=nil);
    NSArray *few=@[ch(0,@"One"),ch(10,@"Two"),ch(100,@"Three")];
    [v acceptState:state(few,1)];[v updateAlternateLayoutAt:5 time:1];
    assert(v.carouselLength<NSWidth(v.carouselViewport));
    assert(fabs(v.carouselOffset-(NSWidth(v.carouselViewport)-v.carouselLength)/2)<.01);
    double off=v.carouselOffset;[v updateAlternateLayoutAt:6 time:101];assert(v.carouselOffset==off);
    const CBCardGeometry *cards=v.carouselGeometry.bytes;
    double cx=off+cards[1].left+cards[1].width*.5;
    assert([v beginCarouselAt:cx time:CACurrentMediaTime()]);[v endCarouselAt:cx time:CACurrentMediaTime()];assert(seeks==2&&target==10);
    assert([v beginCarouselAt:cx time:CACurrentMediaTime()]);[v moveCarouselTo:cx+20 time:CACurrentMediaTime()];[v endCarouselAt:cx+20 time:CACurrentMediaTime()];assert(seeks==2&&v.carouselOffset==off);
    // A stationary long touch expands the pressed card, including when
    // the entire strip fits. The viewport maps only to its chapter.
    __block int previews=0,ends=0,cancels=0;__block NSString *gesture=nil;
    v.command=^(NSString *op,double t,NSString *g){
        if([op isEqual:@"seek"]){seeks++;target=t;}
        if([op isEqual:@"scrubPreview"]){previews++;target=t;gesture=g;}
        if([op isEqual:@"scrubEnd"]){ends++;target=t;assert([gesture isEqual:g]);}
        if([op isEqual:@"scrubCancel"]){cancels++;assert([gesture isEqual:g]);}
    };
    assert([v beginCarouselAt:cx time:CACurrentMediaTime()]);
    [v activateCarouselHoldAt:v.carouselHoldDeadline-.01];assert(!v.carouselScrubbing);
    [v acceptState:state(@[],1)];assert(v.carouselTracking&&v.carouselHoldTimer&&[v.state[@"chapters"] count]==3);
    [v acceptState:state(@[ch(0,@"Changed"),ch(10,@"Two"),ch(100,@"Three")],1)];assert(v.carouselTracking&&[v.state[@"chapters"] isEqual:few]);
    v.carouselHoldDeadline=CACurrentMediaTime()-.01;[v activateCarouselHoldAt:CACurrentMediaTime()];
    assert(v.carouselScrubbing&&v.dragging&&v.carouselExpandedIndex==1&&previews==1);
    assert(v.carouselScrubStart==10&&v.carouselScrubEnd==100);
    double vx=NSWidth(v.carouselViewport);
    [v moveCarouselTo:vx*.5 time:CACurrentMediaTime()];assert(fabs(v.dragTime-55)<.001);
    [v acceptState:state(@[],1)];assert(v.carouselScrubbing&&v.dragging&&v.carouselExpandedIndex==1);
    [v moveCarouselTo:vx+20 time:CACurrentMediaTime()];assert(v.dragTime==99.95&&target<100);
    [v moveCarouselTo:-20 time:CACurrentMediaTime()];assert(v.dragTime==10&&target==10);
    [v moveCarouselTo:vx+20 time:CACurrentMediaTime()];assert(v.dragTime==99.95);
    [v updateAlternateLayoutAt:CACurrentMediaTime() time:v.dragTime];assert(v.carouselActive==1);
    [v endCarouselAt:vx+20 time:CACurrentMediaTime()];assert(ends==1&&target==99.95&&!v.dragging&&!v.carouselTracking&&!v.carouselScrubbing&&seeks==2);
    [v resetModeLayout];[v updateAlternateLayoutAt:6.5 time:1];
    assert([v beginCarouselAt:cx time:CACurrentMediaTime()]);v.carouselHoldDeadline=CACurrentMediaTime()-.01;[v activateCarouselHoldAt:CACurrentMediaTime()];
    [v cancelInput];assert(cancels==1&&ends==1&&!v.carouselScrubbing&&v.carouselExpandedIndex==-1&&!v.carouselHoldTimer);
    assert([v beginCarouselAt:cx time:CACurrentMediaTime()]);[v moveCarouselTo:cx+20 time:CACurrentMediaTime()];assert(!v.carouselHoldTimer&&!v.carouselScrubbing);
    [v endCarouselAt:cx+20 time:CACurrentMediaTime()];assert(ends==1&&seeks==2);
    NSMutableArray *many=[NSMutableArray array];for(int i=0;i<20;i++)[many addObject:ch(i*10,[NSString stringWithFormat:@"Chapter %d with title",i])];
    NSArray *longCards=@[ch(0,@"Previous"),ch(10,[@"" stringByPaddingToLength:300 withString:@"Long title " startingAtIndex:0]),ch(100,@"Next")];
    [v acceptState:state(longCards,11)];[v updateAlternateLayoutAt:6.8 time:11];
    const CBCardGeometry *longGeometry=v.carouselGeometry.bytes;
    double viewport=NSWidth(v.carouselViewport);
    assert(fabs(longGeometry[1].width-(viewport-2*CB_CAROUSEL_PEEK))<.01);
    double centered=cb_carousel_center(viewport,v.carouselLength,longGeometry[1].left+longGeometry[1].width*.5);
    assert(fabs(longGeometry[1].left+centered-CB_CAROUSEL_PEEK)<.01);
    [v acceptState:state(many,1)];[v resetModeLayout];[v updateAlternateLayoutAt:7 time:1];assert(v.carouselOffset==0);
    assert(v.carouselEdges.leftAlpha==0&&v.carouselEdges.rightAlpha==1);
    double initialFill=v.carouselFillEdge;
    [v updateAlternateLayoutAt:8 time:195];assert(fabs(v.carouselFillEdge-initialFill)<.01);
    [v updateAlternateLayoutAt:8.21 time:195];double middleFill=v.carouselFillEdge;
    assert(cb_motion_active(v.carouselMotion,8.21)&&v.carouselOffset<0);
    assert(middleFill>initialFill&&cb_carousel_fill_active(v.carouselFill,8.21));
    [v updateAlternateLayoutAt:9 time:195];assert(v.carouselFillEdge>middleFill&&!cb_carousel_fill_active(v.carouselFill,9));
    assert(fabs(v.carouselOffset-(NSWidth(v.carouselViewport)-v.carouselLength))<.01);
    // Arrival starts the right fade even when the video is paused and the
    // slide itself has ended. The fade state keeps the renderer animating.
    assert(v.carouselEdges.leftAlpha==1&&v.carouselEdges.rightAlpha==1);
    assert(cb_carousel_edges_active(v.carouselEdgeState));
    [v updateAlternateLayoutAt:9+CB_FADE_OUT_SECONDS*.5 time:195];
    assert(fabs(v.carouselEdges.rightAlpha-.5)<1e-8);
    [v updateAlternateLayoutAt:9+CB_FADE_OUT_SECONDS time:195];
    assert(v.carouselEdges.rightAlpha==0&&!cb_carousel_edges_active(v.carouselEdgeState));
    double endFill=v.carouselFillEdge;
    [v updateAlternateLayoutAt:9.3 time:1];assert(fabs(v.carouselFillEdge-endFill)<.01);
    [v updateAlternateLayoutAt:9.51 time:1];assert(v.carouselFillEdge<endFill);
    [v updateAlternateLayoutAt:9.8 time:195];
    // Resize invalidates the previous hit-test geometry, even before repaint.
    [v setFrameSize:NSMakeSize(490,30)];assert(NSIsEmptyRect(v.carouselViewport));
    [v updateAlternateLayoutAt:10 time:195];assert(v.carouselOffset>=NSWidth(v.carouselViewport)-v.carouselLength-.01);
    CBCarouselPan fling={.speed=-600,.sampleTime=11};
    cb_pan_release(&fling,NSWidth(v.carouselViewport),v.carouselLength,-100,11);
    v.carouselPan=fling;
    [v updateAlternateLayoutAt:11.05 time:195];
    assert(v.carouselOffset < -100&&v.carouselPan.running);
    int beforeCatch=seeks;
    assert([v beginCarouselAt:20 time:CACurrentMediaTime()]);
    assert(!v.carouselPan.running&&!v.carouselHoldTimer);
    [v endCarouselAt:20 time:CACurrentMediaTime()];assert(seeks==beforeCatch);
    v.carouselPan=fling;v.carouselBrowseUntil=0;
    [v updateAlternateLayoutAt:13 time:195];
    assert(!v.carouselPan.running&&fabs(v.carouselBrowseUntil-13-CB_CAROUSEL_BROWSE_SECONDS)<.001);
    [v acceptState:state(many,195)];v.displayMode=CB_MODE_TIMELINE;
    assert(v.state!=nil&&v.displayMode==CB_MODE_TIMELINE&&!v.carouselTracking);
    // Asynchronous raster completion must never replace a new video's image.
    Timeline *rasterView=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    NSBitmapImageRep *png=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:2 pixelsHigh:2 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:8 bitsPerPixel:32];
    memset(png.bitmapData,255,16);
    NSString *encoded=[[png representationUsingType:NSBitmapImageFileTypePNG properties:@{}] base64EncodedStringWithOptions:0];
    NSMutableDictionary *old=[state(chapters,1) mutableCopy];old[@"heatToken"]=@"old";old[@"heatImage"]=encoded;
    [rasterView acceptState:old];
    assert(rasterView.heatImage==nil);
    NSMutableDictionary *fresh=[state(chapters,2) mutableCopy];fresh[@"documentToken"]=@"new-doc";fresh[@"heatSource"]=@"server-markers";fresh[@"heatToken"]=@"new";fresh[@"heatImage"]=encoded;
    [rasterView acceptState:fresh];
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:5];
    while(!rasterView.heatImage&&deadline.timeIntervalSinceNow>0)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    assert(rasterView.heatImage&&[rasterView.heatImageKey isEqual:@"new"]);
    // A malformed replacement must not blank the fallback. Retry the same
    // token after the decode backoff, then drop it on a real video switch.
    NSMutableDictionary *upgrade=[fresh mutableCopy];
    upgrade[@"heatToken"]=@"curve";upgrade[@"heatSource"]=@"player-svg-raster";
    upgrade[@"heatImage"]=@"broken";
    [rasterView acceptState:upgrade];
    assert([rasterView.heatImageKey isEqual:@"new"]);
    NSMutableDictionary *retry=[upgrade mutableCopy];retry[@"heatImage"]=encoded;
    deadline=[NSDate dateWithTimeIntervalSinceNow:6];
    while(![rasterView.heatImageKey isEqual:@"curve"]&&deadline.timeIntervalSinceNow>0){
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.05]];
        [rasterView acceptState:retry];
        assert(rasterView.heatImage);
    }
    assert([rasterView.heatImageKey isEqual:@"curve"]);
    NSMutableDictionary *otherVideo=[fresh mutableCopy];otherVideo[@"id"]=@"next";
    [otherVideo removeObjectForKey:@"heatToken"];[otherVideo removeObjectForKey:@"heatImage"];
    [rasterView acceptState:otherVideo];assert(!rasterView.heatImage);
    [rasterView clearState];assert(!rasterView.heatImage&&!rasterView.state);
    puts("PASS: asynchronous heat raster is fenced by document and token");
    puts("PASS: native mode transitions, wide stable seek coordinates, carousel fit and edge bounds, tap versus scroll");
}return 0;}
