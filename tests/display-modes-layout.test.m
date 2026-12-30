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
@property BOOL useDisplayClock;
@end
@implementation PlaybackProbe
- (double)displayTimeAt:(double)now { return self.useDisplayClock?[super displayTimeAt:now]:[self.state[@"time"] doubleValue]; }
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
@interface Timeline (ChapterRowTests)
- (void)drawChapterRow:(NSArray *)chapters before:(TBChapterFade)before now:(double)now;
@end
@interface ChapterRowFrame : PlaybackProbe
@property TBChapterFade previous;
@property double sampleTime;
@end
@implementation ChapterRowFrame
- (void)drawDynamic {
    CGContextClearRect(NSGraphicsContext.currentContext.CGContext,self.bounds);
    [self drawChapterRow:self.state[@"chapters"] before:self.previous now:self.sampleTime];
}
@end
static void test_interrupted_labels(void){
    ChapterRowFrame *v=[[ChapterRowFrame alloc] initWithFrame:NSMakeRect(0,0,300,30)];
    NSArray *cs=@[ch(0,@"Start"),ch(100,@"Middle"),ch(200,@"End")];
    [v acceptState:state(cs,0)];
    v.geometrySegments=CBTrackSegments(cs,0,300,300,nil);
    // Compare real glyph coverage in each third with the unobscured strip.
    double full[3]={0};
    const double steps[][5]={
        // time, active chapter, expected lower-row opacities
        {0,-1,1,1,1},{1,0,0,1,1},{2,1,0,1,1},{2.10,1,0,.5,1},
        {2.12,2,0,.5,1},{2.16,2,0,.7,.5},{2.20,2,0,.9,0},
        {2.25,1,0,0,0},{2.35,1,.5,0,.5},{2.46,1,1,0,1}
    };
    for(size_t i=0;i<sizeof(steps)/sizeof(*steps);i++){
        v.sampleTime=steps[i][0];long index=(long)steps[i][1];
        TBChapterFade fade=i==1?(TBChapterFade){0}:v.chapterFade;
        v.previous=fade;
        tb_chapter_step(&fade,(TBChapterKey){index,0},v.sampleTime);
        v.chapterFade=fade;v.otherChapterTitle=fade.other.index<0?nil:cs[fade.other.index][@"title"];
        NSData *pixels=bottomRow(v,2);
        const unsigned char *bytes=pixels.bytes;
        double coverage[3]={0};
        for(NSUInteger p=0;p<pixels.length/4;p++)coverage[p%600/200]+=bytes[p*4+3];
        for(int n=0;n<3;n++){
            if(!i)full[n]=coverage[n];
            assert(full[n]>0&&fabs(coverage[n]/full[n]-steps[i][n+2])<.02);
        }
    }
    assert(![v valueForKey:@"returningLabels"]);
    puts("PASS: interrupted chapter labels recover from their last painted opacity without a stale frame");
}
@interface AnimatedRow : PlaybackProbe
@property(copy) NSString *sample;
@end
@implementation AnimatedRow
- (void)drawDynamic {
    CGContextClearRect(NSGraphicsContext.currentContext.CGContext,self.bounds);
    CGFloat x=0;
    for(NSNumber *width in @[@6,@10,@15,@18.25,@26.75,@34,@51,@98,@164]){
        [self drawBottomLabel:self.sample inRect:NSMakeRect(x+.375,0,width.doubleValue,10)
                        alpha:.73 moving:YES widths:NSMakeSize(5,120)];
        x+=width.doubleValue+2;
    }
}
@end
static void test_animated_labels(void){
    AnimatedRow *v=[[AnimatedRow alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    for(NSString *title in @[@"Chapter 003",@"시작 부분",@"Café 山手線",@"e\u0301cole",@"פרק הבא",@"العربية",@"👨‍👩‍👧",@"😃",@"A\nB"]){
        v.sample=title;
        for(int scale=1;scale<=3;scale++)@autoreleasepool{
            // The first 3x gradient can differ even between two direct
            // AppKit draws. Prime the rasterizer, then shape from scratch.
            (void)bottomRow(v,scale);
            [[v valueForKey:@"bottomLines"] removeAllObjects];
            NSData *cached=bottomRow(v,scale);
            NSCache *lines=[v valueForKey:@"bottomLines"];
            assert(lines.countLimit==128);
            if([title isEqual:@"Chapter 003"])assert([lines objectForKey:title]&&[lines objectForKey:title]!=NSNull.null);
            if([title isEqual:@"A\nB"]||[title isEqual:@"😃"])assert([lines objectForKey:title]==NSNull.null);
            NSString *first=[title substringWithRange:[title rangeOfComposedCharacterSequenceAtIndex:0]];
            for(NSString *s in @[title,first,@"..."])[lines setObject:NSNull.null forKey:s];
            assert([cached isEqual:bottomRow(v,scale)]);
        }
    }
    [v clearState];
    assert(![[v valueForKey:@"bottomLines"] objectForKey:@"..."]);
    puts("PASS: moving labels and ellipses match direct AppKit at 1x, 2x and 3x");
}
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
            // The complete Wide row can move above the bottom 10 pt.
            NSData *reference=modePixels(direct,scale,NO);
            assert([modePixels(cached,scale,NO) isEqual:reference]);
            NSBitmapImageRep *strip=[cached valueForKey:@"labelStrip"];
            assert(strip.pixelsWide==555*scale && strip.pixelsHigh==10*scale);
            assert([modePixels(cached,scale,NO) isEqual:reference]);
            assert([cached valueForKey:@"labelStrip"]==strip);
        }
        NSBitmapImageRep *before=[cached valueForKey:@"labelStrip"];
        NSMutableArray *changed=[chapters mutableCopy];changed[2]=ch(90,@"New label");
        for(Timeline *v in @[cached,direct])[v acceptState:state(changed,22)];
        assert([modePixels(cached,3,NO) isEqual:modePixels(direct,3,NO)]);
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
    // Red and blue must never appear in the same frame. The midpoint
    // stays completely clear and never replaces the cached full strip.
    [v setValue:v.heatImage forKey:@"heatPrevious"];
    v.heatImage=heat(NSColor.blueColor);
    NSUInteger sample=(10*555*2+250*2)*4;
    for(int phase=-1;phase<=1;phase++){
        [v setValue:@(phase*.5) forKey:@"heatPhase"];
        NSData *pixels=modePixels(v,2,NO);
        const unsigned char *p=(const unsigned char *)pixels.bytes+sample;
        if(phase<0)assert(p[0]>=125&&p[0]<=130&&p[2]==0);
        if(phase==0)assert(p[0]==0&&p[2]==0&&p[3]==0);
        if(phase>0)assert(p[0]==0&&p[2]>=125&&p[2]<=130);
    }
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
    puts("PASS: heat fades through zero, preserves the cache and follows scale, layout and mode changes");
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
        for(NSNumber *n in @[@8,@11,@12,@13,@14,@23,@24,@32,@33,@110,@111,@537,@2048]){
            NSMutableArray *chapters=[NSMutableArray array];
            for(int i=0;i<n.intValue;i++){
                // Unequal durations put several rounded ends in one device
                // column, including the seam between two batches.
                double start=n.intValue==110?i*i/n.doubleValue:i;
                [chapters addObject:ch(start,@"")];
            }
            NSData *geometry=CBTrackSegments(chapters,3.75,235.5,n.intValue,nil);
            for(int scale=1;scale<=3;scale++)for(NSNumber *head in @[@(INFINITY),@3.75,@45.33,@121.5,@239.25])@autoreleasepool{
                // The unbatched 2,048-segment reference is expensive. Run
                // its worst density once, at the real panel scale.
                if(n.intValue==2048&&(mode!=CB_MODE_WIDE||scale!=2||head.doubleValue!=121.5))continue;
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
// Composite the opaque back plane and transparent playback plane as AppKit does.
@interface TrackDamage : NSView
@property NSRect dirty;
@end
@implementation TrackDamage
- (void)setNeedsDisplayInRect:(NSRect)rect {self.dirty=rect;}
@end
@interface TrackFrame : PlaybackProbe
@end
@implementation TrackFrame
- (void)drawDynamic {
    [self drawStatic];
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
    CGContextBeginTransparencyLayer(ctx,NULL);
    [super drawDynamic];
    CGContextEndTransparencyLayer(ctx);
}
@end
// The buffered fixtures below have no heat. Empty chapter lists leave
// only the centered thumb. Every non-empty fixture has visible labels.
static double bufferedBandY(Timeline *v,int scale){
    if(![v.state[@"chapters"] count])return round(12.5*scale)/scale;
    return v.renderedMode==CB_MODE_WIDE?11+round(6*v.modeLabelAlpha*scale)/scale:11;
}
static int bandPixel(Timeline *v,NSData *pixels,int scale,double time){
    NSRect track=v.renderedMode==CB_MODE_TIMELINE?v.bounds:v.modeTrackRect;
    double x=NSMinX(track)+tb_axis_left()+tb_axis_span(NSWidth(track))*time/300;
    NSUInteger height=NSHeight(v.bounds)*scale,stride=pixels.length/(4*height),row=height-1-floor((bufferedBandY(v,scale)+2.5)*scale);
    NSUInteger index=4*(row*stride+(NSUInteger)floor(x*scale));
    assert(index+3<pixels.length);
    const unsigned char *p=(const unsigned char *)pixels.bytes+index;
    assert(p[0]==p[1]&&p[1]==p[2]&&p[3]==255);
    return p[0];
}
static void test_buffered_track(void){
    for(int mode=CB_MODE_TIMELINE;mode<=CB_MODE_CAROUSEL;mode++)
    for(NSNumber *count in @[@0,@4,@40])for(int scale=1;scale<=3;scale++)@autoreleasepool{
        TrackFrame *v=[[TrackFrame alloc] initWithFrame:NSMakeRect(0,0,604,30)];
        v.reduced=YES;v.displayMode=mode;
        NSMutableArray *chapters=[NSMutableArray array];
        for(int i=0;i<count.intValue;i++)[chapters addObject:ch(i*300./count.doubleValue,@"Title")];
        NSMutableDictionary *sample=[state(chapters.copy,60) mutableCopy];
        [v acceptState:sample.copy];
        NSData *plain=modePixels(v,scale,NO);
        NSBitmapImageRep *strip=[v valueForKey:@"trackStrip"];
        TrackDamage *back=[[TrackDamage alloc] initWithFrame:v.bounds];
        v.staticView=back;back.dirty=NSZeroRect;v.repaints=0;
        sample[@"buffered"]=@[@0,@110,@140,@217];
        [v acceptState:sample.copy];
        assert((v.repaints!=0)==(mode==CB_MODE_WIDE));
        assert(NSEqualRects(back.dirty,mode==CB_MODE_TIMELINE?NSMakeRect(0,bufferedBandY(v,scale),604,5):NSZeroRect));
        NSData *paint=modePixels(v,scale,NO);
        assert([v valueForKey:@"trackStrip"]==strip);
        if(mode==CB_MODE_CAROUSEL){
            assert([paint isEqualToData:plain]);
            continue;
        }
        int white=bandPixel(v,paint,scale,33.75),gray=bandPixel(v,paint,scale,93.75);
        int dark=bandPixel(v,paint,scale,123.75);
        assert(white==bandPixel(v,plain,scale,33.75)&&dark==bandPixel(v,plain,scale,93.75));
        assert(white>gray+45&&gray>dark+45&&abs(2*gray-white-dark)<12);
        assert(bandPixel(v,paint,scale,168.75)==dark&&bandPixel(v,paint,scale,243.75)==dark);
        if(count.intValue)assert(bandPixel(v,paint,scale,150)==0);
        v.repaints=0;back.dirty=NSZeroRect;
        // Changes to disconnected data must not trigger either render plane.
        sample[@"buffered"]=@[@0,@110,@140,@226];
        [v acceptState:sample.copy];
        assert(!v.repaints&&NSIsEmptyRect(back.dirty));
        if(mode==CB_MODE_WIDE){
            NSRect settled=v.modeTrackRect;
            v.resizingTrack=YES;v.wideFraction=.5;v.resizeProgress=.5;
            NSData *mid=modePixels(v,scale,NO);
            assert(NSWidth(v.modeTrackRect)>NSWidth(settled));
            assert(bandPixel(v,mid,scale,93.75)==gray&&bandPixel(v,mid,scale,123.75)==dark);
            if(count.intValue)assert(bandPixel(v,mid,scale,150)==0);
            v.resizingTrack=NO;v.wideFraction=1;v.resizeProgress=1;
        }
        sample[@"time"]=@110;
        [v acceptState:sample.copy];
        assert(bandPixel(v,modePixels(v,scale,NO),scale,168.75)==dark);
        sample[@"time"]=@140;
        [v acceptState:sample.copy];
        assert(bandPixel(v,modePixels(v,scale,NO),scale,168.75)==gray);
        sample[@"time"]=@195;
        [v acceptState:sample.copy];
        assert(bandPixel(v,modePixels(v,scale,NO),scale,168.75)==white);
        sample[@"time"]=@60;
        sample[@"buffered"]=@[@0,@110,@110,@217];
        [v acceptState:sample.copy];
        assert(bandPixel(v,modePixels(v,scale,NO),scale,168.75)==gray);
        sample[@"buffered"]=@[@0,@110,@110.001,@217];
        [v acceptState:sample.copy];
        assert(bandPixel(v,modePixels(v,scale,NO),scale,168.75)==dark);
        sample[@"buffered"]=@[];
        [v acceptState:sample.copy];
        assert(bandPixel(v,modePixels(v,scale,NO),scale,93.75)==dark);
    }
    puts("PASS: only continuous forward buffer, exact boundaries, real gaps, inactive updates and unchanged carousel");
}
static void test_buffered_scrub(void){
    for(int mode=CB_MODE_TIMELINE;mode<=CB_MODE_WIDE;mode++)@autoreleasepool{
        TrackFrame *v=[[TrackFrame alloc] initWithFrame:NSMakeRect(0,0,604,30)];
        v.useDisplayClock=YES;v.reduced=YES;v.displayMode=mode;
        NSMutableDictionary *s=[state(@[],60) mutableCopy];
        s[@"buffered"]=@[@0,@110,@140,@217];
        [v acceptState:s.copy];
        NSData *original=modePixels(v,2,NO);
        int gray=bandPixel(v,original,2,95),dark=bandPixel(v,original,2,175);
        assert(gray>dark+45);
        TrackDamage *back=[[TrackDamage alloc] initWithFrame:v.bounds];v.staticView=back;
        NSRect track=mode==CB_MODE_TIMELINE?v.bounds:v.modeTrackRect;
        double (^x)(double)=^double(double t){return NSMinX(track)+tb_axis_left()+tb_axis_span(NSWidth(track))*t/300;};
        // Move the Touch Bar playhead without another media sample.
        [v beginX:x(60) at:1];assert(v.dragging);
        back.dirty=NSZeroRect;
        [v updateDragX:x(72)];assert(NSIsEmptyRect(back.dirty));
        [v updateDragX:x(125)];
        if(!mode)assert(NSEqualRects(back.dirty,NSMakeRect(0,12.5,604,5)));
        assert(bandPixel(v,modePixels(v,2,NO),2,175)==dark);
        back.dirty=NSZeroRect;
        [v updateDragX:x(153)];
        if(!mode)assert(!NSIsEmptyRect(back.dirty));
        assert(bandPixel(v,modePixels(v,2,NO),2,175)==gray);
        [v updateDragX:x(65)];
        NSData *backwards=modePixels(v,2,NO);
        assert(bandPixel(v,backwards,2,95)==gray&&bandPixel(v,backwards,2,175)==dark);
        [v cancelInput];
        s[@"scrubbing"]=@YES;s[@"scrubTime"]=@150;
        [v acceptState:s.copy];
        assert(bandPixel(v,modePixels(v,2,NO),2,175)==gray);
        s[@"scrubbing"]=@NO;s[@"scrubSettling"]=@YES;s[@"scrubTime"]=@125;
        [v acceptState:s.copy];
        assert(bandPixel(v,modePixels(v,2,NO),2,175)==dark);
        [v clearState];
    }
    puts("PASS: continuous buffer follows Touch Bar and Safari previews without stale remote segments");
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
static id frameDriver(Timeline *view){
    id link=nil;
    if(@available(macOS 14.0,*))link=[view valueForKey:@"frameLink"];
    assert(!link||!view.frameTimer);
    return link?:((view.frameTimer.valid)?view.frameTimer:nil);
}
@interface Timeline (TransitionTests)
- (void)animateFrameAt:(double)now;
- (void)startHeatFade:(NSImage *)prior;
- (CBModeMotion)trackReflow;
@end
static NSString *encodedHeat(void){
    NSBitmapImageRep *png=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:2 pixelsHigh:2 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:8 bitsPerPixel:32];
    memset(png.bitmapData,255,16);
    return [[png representationUsingType:NSBitmapImageFileTypePNG properties:@{}] base64EncodedStringWithOptions:0];
}
static void waitForHeat(Timeline *v){
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:5];
    while(!v.heatImage&&deadline.timeIntervalSinceNow>0)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    assert(v.heatImage);
}
static void test_track_rows(void){
    NSImage *red=[NSImage imageWithSize:NSMakeSize(200,30) flipped:NO drawingHandler:^BOOL(NSRect rect){
        [NSColor.redColor setFill];NSRectFill(rect);return YES;
    }];
    NSArray *cases=@[@[],@[ch(0,@""),ch(150,@" \t")],@[ch(0,@"처음"),ch(150,@"끝")],@[ch(0,@"한 장")],
                     // The only known label cannot fit even one character.
                     @[ch(0,@"가"),ch(.1,@""),ch(150,@"")]];
    for(int mode=CB_MODE_TIMELINE;mode<=CB_MODE_WIDE;mode++)
    for(int scale=1;scale<=3;scale++)for(int heat=0;heat<=1;heat++)
    for(NSUInteger k=0;k<cases.count;k++)@autoreleasepool{
        TrackFrame *v=[[TrackFrame alloc] initWithFrame:NSMakeRect(0,0,604,30)];
        v.reduced=YES;v.displayMode=mode;
        NSMutableDictionary *s=[state(cases[k],60) mutableCopy];
        s[@"buffered"]=@[@40,@240];
        if(heat)s[@"heatToken"]=@"mask";
        [v acceptState:s.copy];
        if(heat){v.heatImage=red;v.heatImageKey=@"mask";}
        NSData *pixels=modePixels(v,scale,NO);
        BOOL labels=k==2||(k==3&&mode==CB_MODE_WIDE);
        assert(v.trackHasLabels==labels);
        int bar=labels?(mode==CB_MODE_WIDE&&!heat?17:11)*scale:heat?2*scale:(int)round(12.5*scale);
        int heatBase=(labels?18:9)*scale;
        NSRect track=mode==CB_MODE_TIMELINE?v.bounds:v.modeTrackRect;
        double left=NSMinX(track)+tb_axis_left(),span=tb_axis_span(NSWidth(track));
        int x=floor((left+span*.63)*scale),boundary=floor((left+span*.5)*scale);
        int stride=(int)(pixels.length/(30*scale));
        // Read actual pixels away from text, the thumb and end caps.
        // A name can be unknown even when there is an exact chapter break.
        for(int y=0;y<30*scale;y++){
            const unsigned char *row=(const unsigned char *)pixels.bytes+(30*scale-1-y)*stride;
            const unsigned char *p=row+x*4,*gap=row+boundary*4;
            BOOL buffered=y>=bar&&y<bar+5*scale,hot=heat&&y>=heatBase&&y<29*scale;
            assert((p[0]>=146&&p[0]<=150&&p[0]==p[1]&&p[1]==p[2])==buffered);
            assert((p[0]>240&&p[1]<10&&p[2]<10)==hot);
            if(buffered||hot)assert((gap[0]<10)==([cases[k] count]>1));
        }
        if(mode==CB_MODE_WIDE&&heat){
            NSBitmapImageRep *strip=[v valueForKey:@"wideHeatStrip"];
            assert(strip.pixelsHigh==(labels?11:20)*scale);
            (void)modePixels(v,scale,NO);
            assert([v valueForKey:@"wideHeatStrip"]==strip);
        }else if(mode==CB_MODE_TIMELINE){
            TrackDamage *back=[[TrackDamage alloc] initWithFrame:v.bounds];v.staticView=back;
            s[@"buffered"]=@[@80,@145];[v acceptState:s.copy];
            assert(NSEqualRects(back.dirty,NSMakeRect(0,(double)bar/scale,604,5)));
        }
    }
    for(int mode=CB_MODE_TIMELINE;mode<=CB_MODE_WIDE;mode++){
        TrackFrame *v=[[TrackFrame alloc] initWithFrame:NSMakeRect(0,0,604,30)];
        v.reduced=YES;v.displayMode=mode;
        v.hideChapterNames=YES;v.hideHeatmap=YES;
        [v acceptState:state(cases[2],60)];
        v.heatImage=red;
        for(int mask=0;mask<4;mask++){
            v.hideHeatmap=!(mask&1);v.hideChapterNames=!(mask&2);
            NSData *pixels=modePixels(v,2,NO);
            assert(v.trackHasLabels==!!(mask&2));
            assert(v.heatImage==red);
            double expected=cb_track_lift(mask&2,mask&1,mode==CB_MODE_WIDE);
            assert(v.trackLayout.lift==expected);
            const unsigned char *bytes=pixels.bytes;
            BOOL painted=NO;
            for(NSUInteger i=0;i<pixels.length;i+=4)
                if(bytes[i]>240&&bytes[i+1]<10&&bytes[i+2]<10){painted=YES;break;}
            assert(painted==!!(mask&1));
        }
    }
    puts("PASS: saved track choices apply before metadata and toggle independently on a paused video");
    puts("PASS: track, buffered band, heat and chapter gaps align in all row combinations at 1x, 2x and 3x");
}
static void test_track_reflow(void){
    for(int mode=CB_MODE_TIMELINE;mode<=CB_MODE_WIDE;mode++)@autoreleasepool{
        TrackFrame *v=[[TrackFrame alloc] initWithFrame:NSMakeRect(0,0,604,30)];
        NSWindow *window=[[NSWindow alloc] initWithContentRect:v.frame styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
        v.displayMode=mode;window.contentView=v;
        NSMutableDictionary *s=[state(@[ch(0,@"A"),ch(150,@"B")],60) mutableCopy];
        s[@"heatToken"]=@"heat";s[@"heatImage"]=encodedHeat();
        [v acceptState:s.copy];waitForHeat(v);
        // A cached raster may arrive before the first layout.
        (void)modePixels(v,2,NO);
        assert(!v.trackReflow.valid&&v.trackLayout.lift==0);
        [v clearState];s[@"chapters"]=@[];
        NSDictionary *bare=state(@[],60);
        [v acceptState:bare];(void)modePixels(v,2,NO);
        assert(v.trackLayout.lift==1.5&&!frameDriver(v));
        [v acceptState:s.copy];waitForHeat(v);
        CBModeMotion entry=v.trackReflow;
        assert(entry.valid&&frameDriver(v));
        [v animateFrameAt:entry.start+entry.duration*.5];(void)modePixels(v,2,NO);
        double middle=v.trackLayout.lift;
        assert(middle<1.5&&middle> -9);
        [v acceptState:bare];
        CBModeMotion reverse=v.trackReflow;
        assert(reverse.valid&&fabs(v.trackLayout.lift-middle)<.001);
        [v animateFrameAt:reverse.start+reverse.duration+.01];(void)modePixels(v,2,NO);
        assert(v.trackLayout.lift==1.5&&!frameDriver(v));
        v.reduced=YES;[v acceptState:s.copy];waitForHeat(v);
        (void)modePixels(v,2,NO);
        assert(v.trackLayout.lift==-9&&!frameDriver(v));
        // Titles arriving for the same raster shrink the heatmap without
        // moving its top edge or rebuilding the decoded image.
        NSImage *image=v.heatImage;
        v.reduced=NO;s[@"chapters"]=@[ch(0,@"A"),ch(150,@"B")];
        [v acceptState:s.copy];(void)modePixels(v,2,NO);
        CBModeMotion titles=v.trackReflow;
        assert(titles.valid&&v.trackLayout.lift==-9);
        [v animateFrameAt:titles.start+titles.duration*.5];(void)modePixels(v,2,NO);
        CBTrackLayout rows=v.trackLayout;
        assert(rows.lift> -9&&rows.lift<0&&rows.lift+rows.heatHeight==11);
        assert(v.heatImage==image);
        [v clearState];
        assert(!v.trackReflow.valid&&!frameDriver(v));
    }
    puts("PASS: first and late heat, smooth reversal, reduced motion and no residual frame driver");
}
static unsigned long visibleInk(NSData *pixelData){
    const unsigned char *bytes=pixelData.bytes;
    unsigned long sum=0;
    for(NSUInteger i=0;i+3<pixelData.length;i+=4)sum+=bytes[i]+bytes[i+1]+bytes[i+2];
    return sum;
}
static void test_metadata_swap(void){
    PlaybackProbe *v=[[PlaybackProbe alloc] initWithFrame:NSMakeRect(0,0,604,30)];
    NSWindow *window=[[NSWindow alloc] initWithContentRect:v.frame styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
    window.contentView=v;
    NSArray *chapters=@[ch(0,@"One"),ch(100,@"Two"),ch(200,@"Three")];
    v.displayMode=CB_MODE_CAROUSEL;
    [v acceptState:state(chapters,130)];
    (void)modePixels(v,2,NO);
    for(NSNumber *mode in @[@(CB_MODE_WIDE),@(CB_MODE_CAROUSEL)]){
        BOOL losing=mode.intValue==CB_MODE_WIDE;
        [v acceptState:state(losing?@[]:chapters,130)];
        v.displayMode=mode.intValue;
        double t=[[v valueForKey:@"modeStart"] doubleValue];
        for(int i=1;i<=12;i++){
            [v animateFrameAt:t+CB_SWAP_FADE_SECONDS*i/6.];
            (void)modePixels(v,2,NO);
            BOOL cards=i<6?losing:!losing;
            assert(v.renderedMode==(cards?CB_MODE_CAROUSEL:CB_MODE_WIDE));
            if(cards)assert([v.carouselChapters isEqual:chapters]);
            else assert(v.wideGeometryChapters.count==1);
        }
    }
    [v clearState];
    puts("PASS: metadata changes preserve outgoing cards and track until zero opacity");
}
static void test_mode_frames(void){
    PlaybackProbe *v=[[PlaybackProbe alloc] initWithFrame:NSMakeRect(0,0,604,30)];
    NSWindow *window=[[NSWindow alloc] initWithContentRect:v.frame styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
    window.contentView=v;
    [v acceptState:state(@[ch(0,@"Chapter One"),ch(60,@"Two"),ch(120,@"Three"),ch(180,@"Four")],130)];
    unsigned long ink=visibleInk(modePixels(v,2,NO));
    assert(ink>0&&!frameDriver(v));
    v.displayMode=CB_MODE_WIDE;
    double t=[[v valueForKey:@"modeStart"] doubleValue];
    id driver=frameDriver(v);
    assert(driver&&v.modeTransitionActive);
    double x=0;
    for(int i=1;i<12;i++){
        [v animateFrameAt:t+CB_WIDE_RESIZE_SECONDS*i/12.];
        assert(visibleInk(modePixels(v,2,NO))>0);
        assert(NSMinX(v.modeTrackRect)>x&&frameDriver(v)==driver&&v.wideLabelRanges);
        NSData *ranges=v.wideLabelRanges;
        (void)modePixels(v,2,NO);
        assert(v.wideLabelRanges==ranges);
        x=NSMinX(v.modeTrackRect);
        if(i==5){
            v.displayMode=CB_MODE_TIMELINE;
            (void)modePixels(v,2,NO);
            assert(fabs(NSMinX(v.modeTrackRect)-x)<.001);
            v.displayMode=CB_MODE_WIDE;
            t=[[v valueForKey:@"modeStart"] doubleValue]-CB_WIDE_RESIZE_SECONDS*i/12.;
        }
    }
    [v animateFrameAt:t+1];(void)modePixels(v,2,NO);
    assert(!v.modeTransitionActive&&!frameDriver(v)&&NSMinX(v.modeTrackRect)>x&&!v.wideLabelRanges);
    NSView *clock=[v valueForKey:@"readingSurface"],*suffix=[v valueForKey:@"durationView"];
    for(NSNumber *target in @[@2,@1,@2,@0,@2,@0]){
        CBDisplayMode from=v.renderedMode,to=(CBDisplayMode)target.intValue;
        BOOL common=from!=CB_MODE_TIMELINE&&to!=CB_MODE_TIMELINE;
        v.displayMode=to;
        assert(v.modeTransitionActive&&frameDriver(v));
        t=[[v valueForKey:@"modeStart"] doubleValue];
        for(int i=0;i<=12;i++){
            [v animateFrameAt:t+CB_SWAP_FADE_SECONDS*i/6.];
            (void)modePixels(v,2,NO);
            double body=v.alphaValue*v.dynamicView.alphaValue*(1-v.contentFade);
            assert(v.renderedMode==(i<6?from:to));
            assert(fabs(body-cb_label_ease(fabs(i-6.)/6))<1e-6);
            if(i==6)assert(body==0);
            if(common)assert(v.alphaValue==1);
            if(clock&&v.renderedMode!=CB_MODE_TIMELINE){
                assert(!clock.hidden&&!suffix.hidden);
                assert(clock.alphaValue==1&&suffix.alphaValue==1);
            }
        }
        assert(!v.modeTransitionActive&&!frameDriver(v));
        if(clock)assert(clock.hidden==(to==CB_MODE_TIMELINE));
    }
    // Cancel a replacement before the old mode is gone. The same content
    // comes back from its current level. A late frame still lands at zero.
    v.displayMode=CB_MODE_CAROUSEL;
    t=[[v valueForKey:@"modeStart"] doubleValue];
    [v animateFrameAt:t+.06];
    assert(v.renderedMode==CB_MODE_TIMELINE&&fabs(v.alphaValue-.5)<1e-6);
    v.displayMode=CB_MODE_TIMELINE;
    assert(fabs(v.alphaValue-.5)<1e-6);
    [v animateFrameAt:[[v valueForKey:@"modeStart"] doubleValue]+1];
    assert(!v.modeTransitionActive&&v.alphaValue==1);
    // Switch to cards while the clock is partly offscreen. Preserve the
    // position and opacity of both native views on the first frame.
    v.displayMode=CB_MODE_WIDE;
    [v animateFrameAt:[[v valueForKey:@"modeStart"] doubleValue]+.78*CB_WIDE_RESIZE_SECONDS];
    (void)modePixels(v,2,NO);
    NSRect reading=clock.frame,tail=suffix.frame;
    double opacity=clock.alphaValue;
    if(clock)assert(NSMaxX(tail)>NSMaxX(v.bounds)&&opacity>0&&opacity<1);
    v.displayMode=CB_MODE_CAROUSEL;
    (void)modePixels(v,2,NO);
    if(clock){
        assert(NSEqualRects(reading,clock.frame)&&NSEqualRects(tail,suffix.frame));
        assert(fabs(clock.alphaValue-opacity)<1e-6&&fabs(suffix.alphaValue-opacity)<1e-6);
    }
    t=[[v valueForKey:@"modeStart"] doubleValue];
    [v animateFrameAt:t+.09];(void)modePixels(v,2,NO);
    assert(v.renderedMode==CB_MODE_WIDE&&v.alphaValue>0&&v.alphaValue<1);
    double previousAlpha=v.alphaValue;
    v.displayMode=CB_MODE_WIDE;
    assert(v.alphaValue==previousAlpha);
    t=[[v valueForKey:@"modeStart"] doubleValue];
    [v animateFrameAt:t+.03];(void)modePixels(v,2,NO);
    assert(v.alphaValue>previousAlpha&&v.resizingTrack&&v.resizeProgress>.78);
    [v animateFrameAt:t+.4];(void)modePixels(v,2,NO);
    assert(v.renderedMode==CB_MODE_WIDE&&v.alphaValue==1);
    // Retarget a shared-clock fade to a different clock location.
    v.displayMode=CB_MODE_CAROUSEL;
    [v animateFrameAt:[[v valueForKey:@"modeStart"] doubleValue]+.06];
    assert(v.alphaValue==1&&v.renderedMode==CB_MODE_WIDE);
    v.displayMode=CB_MODE_TIMELINE;
    t=[[v valueForKey:@"modeStart"] doubleValue];
    [v animateFrameAt:t+.03];assert(v.alphaValue>0&&v.alphaValue<1);
    [v animateFrameAt:t+.1];assert(v.alphaValue>0&&v.renderedMode==CB_MODE_WIDE);
    [v animateFrameAt:t+.13];assert(v.alphaValue==0&&v.renderedMode==CB_MODE_TIMELINE);
    [v animateFrameAt:t+.3];(void)modePixels(v,2,NO);
    assert(v.alphaValue==1&&!v.modeTransitionActive);
    v.displayMode=CB_MODE_CAROUSEL;
    v.reduced=YES;
    v.displayMode=CB_MODE_TIMELINE;(void)modePixels(v,2,NO);
    assert(!v.modeTransitionActive&&v.alphaValue==1&&!frameDriver(v));
    v.reduced=NO;v.displayMode=CB_MODE_CAROUSEL;
    window.contentView=nil;
    assert(!v.modeTransitionActive&&!frameDriver(v)&&v.alphaValue==1);
    puts("PASS: moving track at both endpoints, reversible transitions, sequential mode fades and live shared clock");
}
static void test_drag_fade_wake(void){
    ScrollProbe *v=[[ScrollProbe alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    v.displayMode=CB_MODE_WIDE;
    NSWindow *window=[[NSWindow alloc] initWithContentRect:v.frame styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
    window.contentView=v;
    [v acceptState:state(@[ch(0,@"Intro"),ch(150,@"Last")],30)];
    (void)modePixels(v,2,NO);
    NSRect r=v.modeTrackRect;
    [v beginX:NSMinX(r)+NSWidth(r)*.1];
    for(int i=0;i<3;i++){
        [v moveInputToX:NSMinX(r)+NSWidth(r)*(.7+.03*i) at:CACurrentMediaTime()];
        (void)modePixels(v,2,NO);
        assert(v.moved&&v.dragging&&v.wideTitleFade.phase==CB_WIDE_OUT);
        assert(v.modeWakeTimer.valid&&!frameDriver(v)&&v.modeNextFrameTime==0);
        assert(v.modeFrameTime==v.dragTime&&NSEqualRects(v.modeTrackRect,r));
    }
    // No new sample arrived. One wake resumes the animation while held.
    [v.modeWakeTimer fire];(void)modePixels(v,2,NO);
    assert(frameDriver(v)&&!v.modeWakeTimer&&v.dragging);
    [v cancelInput];window.contentView=nil;
    assert(!v.modeWakeTimer&&!frameDriver(v));
    puts("PASS: wide drag coalesces redundant fade wakes and resumes on a stationary touch");
}
static void test_sliding_clock(void){
    for(int capped=0;capped<2;capped++){
        ScrollProbe *v=[[ScrollProbe alloc] initWithFrame:NSMakeRect(0,0,604,30)];
        v.displayMode=CB_MODE_CAROUSEL;
        NSMutableArray *list=[NSMutableArray array];
        NSString *longTitle=[@"" stringByPaddingToLength:160 withString:@"Long " startingAtIndex:0];
        for(int i=0;i<15;i++)[list addObject:ch(i*20,capped&&i==2?longTitle:@"Section 8")];
        [v acceptState:state(list.copy,125)];
        [v updateAlternateLayoutAt:0 time:125];
        double start=v.carouselOffset;
        const CBCardGeometry *initial=v.carouselGeometry.bytes;
        double fillDistance=initial[11].left-initial[6].left;
        [v updateAlternateLayoutAt:1 time:225];
        for(int i=1;i<=27;i++){
            if(i==7)[v selectRemainingTime:YES];
            if(i==14)[v selectRemainingTime:NO];
            double now=1+i/60.,prior=v.carouselOffset,priorFill=v.carouselFillEdge;
            [v updateAlternateLayoutAt:now time:225];
            double distance=fabs(v.carouselMotion.to-start);
            assert(distance>200);
            assert(fabs(v.carouselOffset-prior)<distance*.075+2);
            assert(fabs(v.carouselFillEdge-priorFill)<fillDistance*.075+2);
            if(i<25){
                assert(cb_motion_active(v.carouselMotion,now)&&v.carouselMotion.start==1);
                assert(cb_carousel_fill_active(v.carouselFill,now)&&v.carouselFill.correction.start==1);
            }
        }
        [v updateAlternateLayoutAt:2 time:225];
        const CBCardGeometry *cards=v.carouselGeometry.bytes;
        double target=cb_carousel_center(NSWidth(v.carouselViewport),v.carouselLength,cards[11].left+cards[11].width*.5);
        assert(fabs(v.carouselOffset-target)<.001);
        assert(fabs(v.carouselFillEdge-(cards[11].left+cards[11].width*.25))<.001);
    }
    puts("PASS: changing clock width mid-slide preserves carousel and fill motion with and without capped cards");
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
    assert(!frameDriver(track) && track.modeWakeTimer.valid && track.modeNextFrameTime==120.06);
    track.repaints=0;playing[@"time"]=@120.04;[track acceptState:playing.copy];assert(!track.repaints);
    playing[@"time"]=@120.06;[track acceptState:playing.copy];assert(track.repaints>0);
    [track drawDynamic];assert(frameDriver(track) && !track.modeWakeTimer);
    [track stopFrameDriver];host.contentView=nil;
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
        assert(wake.valid && !frameDriver(v) && v.modeFrameTime==120 && v.modeNextFrameTime==120.1);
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
        assert(!frameDriver(v) && !v.modeWakeTimer && v.modeNextFrameTime==0);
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
        assert(!v.modeClockHeld&&v.clockMotion.to>heldWidth&&frameDriver(v));
        if(clock){
            assert([[v valueForKey:@"sentReading"] isEqual:@"−12:24"]);
            if(!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion)
                assert(!clock.subviews.firstObject.hidden);
        }else assert(v.clockFading);
        [v stopFrameDriver];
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
    [v updateFrameDriver:YES];
    id driver=frameDriver(v);
    assert(driver);
    if(@available(macOS 14.0,*)){
        CADisplayLink *link=[v valueForKey:@"frameLink"];
        if(link)assert(link.preferredFrameRateRange.maximum==60);
    }
    v.carouselPan=(CBCarouselPan){.running=true};
    [v updateFrameDriver:YES];assert(frameDriver(v)==driver);
    v.carouselPan=(CBCarouselPan){0};
    [v updateFrameDriver:YES];assert(frameDriver(v)==driver);
    v.titleScroll=(CBTitleScroll){.manual=true,.pan={.running=true}};
    [v updateFrameDriver:YES];assert(frameDriver(v)==driver);
    [v updateFrameDriver:NO];assert(!frameDriver(v));
    NSImage *a=[[NSImage alloc] initWithSize:NSMakeSize(1,1)];
    NSImage *b=[[NSImage alloc] initWithSize:NSMakeSize(1,1)];
    NSImage *c=[[NSImage alloc] initWithSize:NSMakeSize(1,1)];
    v.heatImage=b;[v startHeatFade:a];
    double t=[[v valueForKey:@"heatFadeLast"] doubleValue];
    [v animateFrameAt:t+.05];assert(frameDriver(v));
    v.heatImage=c;[v startHeatFade:b];
    assert([v valueForKey:@"heatPrevious"]==a&&fabs([[v valueForKey:@"heatPhase"] doubleValue]+.5)<1e-6);
    t=[[v valueForKey:@"heatFadeLast"] doubleValue];
    [v animateFrameAt:t+.08];assert([[v valueForKey:@"heatPhase"] doubleValue]==0);
    [v animateFrameAt:t+.13];
    v.heatImage=b;[v startHeatFade:c];
    assert([v valueForKey:@"heatPrevious"]==c&&fabs([[v valueForKey:@"heatPhase"] doubleValue]+.5)<1e-6);
    v.heatImage=c;[v startHeatFade:b];
    assert(fabs([[v valueForKey:@"heatPhase"] doubleValue]-.5)<1e-6);
    host.contentView=nil;assert(!frameDriver(v)&&![v valueForKey:@"heatPrevious"]);
    puts("PASS: shared animation driver, timer fallback, no restart on coast and teardown on detach");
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
    s=(CBTitleScroll){.x=-300,.saved={.offset=300,.phase=-1,.atEnd=true,.valid=true,.last=9,.holdUntil=12}};
    assert(cb_title_begin(&s,100,400,50,10,false));
    cb_title_move(&s,0,10.03);assert(s.x < -300&&s.x > -350);
    cb_title_end(&s,10.03);cb_title_step(&s,11);
    assert(s.x==-300&&!s.pan.running);
    cb_title_step(&s,14);assert(!s.manual&&s.saved.holdUntil==16);
    assert(cb_marquee_step(&s.saved,400,100,15.99)==300);
    assert(cb_marquee_step(&s.saved,400,100,16)==300);
    assert(cb_marquee_step(&s.saved,400,100,16+CB_SWAP_FADE_SECONDS)==0&&cb_marquee_alpha(s.saved)==0);
    assert(cb_marquee_step(&s.saved,400,100,16+2*CB_SWAP_FADE_SECONDS)==0&&cb_marquee_alpha(s.saved)==1);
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
@property BOOL animated;
@property(copy) NSString *reading;
@end
@implementation ClockProbe
- (CGFloat)readingWidthForTotal:(NSString *)total { return 58; }
- (CGFloat)readingInsetForRemaining:(BOOL)remaining {return remaining?.5:9;}
- (double)signTransitionDuration { return .24; }
- (void)resetReading { self.reading=nil; }
- (void)updateReading:(NSString *)text elapsed:(NSInteger)seconds remaining:(BOOL)remaining animate:(BOOL)animate {
    self.updates++;self.reading=text;self.animated=animate;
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
    v.resizingTrack=YES;
    draw(21.5,.998);draw(21.5,.82);draw(21.5,.3);
    assert(probe.updates==10&&fabs(probe.alphaValue-.3)<1e-6&&fabs(duration.alphaValue-.3)<1e-6);
    draw(21.5,1);
    assert(probe.updates==10);
    v.resizingTrack=NO;
    v.remainingTime=YES;
    draw(21.5,1);
    assert(probe.updates==11 && [probe.reading isEqual:@"−4:39"]);
    draw(215,1);
    assert(probe.updates==12 && [probe.reading isEqual:@"−1:25"]);
    draw(215,0);
    assert(probe.hidden && duration.hidden);
    draw(215,1);
    assert(probe.updates==13 && !probe.hidden && !duration.hidden);
    draw(215,1);
    // A headless runner can have Reduce Motion enabled. Verify the host
    // policy first, then exercise the opposite delivery path on this view.
    BOOL hostRolls=!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    for(NSNumber *roll in @[@(hostRolls),@(!hostRolls)]){
        v.clockMotion=cb_motion_between(widths.remaining,widths.elapsed,12,CB_CLOCK_RELEASE_SECONDS,0);
        v.remainingTime=NO;
        NSString *label=[v clockAt:215 duration:300 total:@"5:00"];
        assert([[v valueForKey:@"readingCanRoll"] boolValue]==hostRolls);
        if(roll.boolValue!=hostRolls)[v setValue:roll forKey:@"readingCanRoll"];
        [v drawClockLabel:label rect:NSMakeRect(555-clockWidth,0,clockWidth,30) attributes:font alpha:1 upper:NO];
        assert(probe.animated==roll.boolValue);
        // Only a rolling clock supplies a sign duration. A disabled wave
        // must leave the supplied layout motion untouched.
        assert(v.clockMotion.duration==(roll.boolValue?.24:CB_CLOCK_RELEASE_SECONDS));
        v.remainingTime=YES;draw(215,1);
    }
    v.resizingTrack=YES;v.dragging=YES;
    draw(220,.86);
    assert([probe.reading isEqual:@"−1:20"]&&![[v valueForKey:@"sentAnimate"] boolValue]);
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
    test_metadata_swap();
    test_mode_frames();
    test_drag_fade_wake();
    test_sliding_clock();
    test_label_strip();
    test_interrupted_labels();
    test_wide_heat_strip();
    test_progress_strip();
    test_buffered_track();
    test_buffered_scrub();
    test_track_rows();
    test_track_reflow();
    test_wide_band_threshold();
    test_animated_labels();
    test_carousel_text();
    test_carousel_metrics();
    test_clock_delivery();
    test_clock_layout();
    test_wheel_clock_hold();
    assert(cb_clock_phase(-1,1,0)==-1);
    assert(cb_clock_phase(-1,1,.12)==0);
    assert(cb_clock_phase(1,0,.12)==0);
    assert(cb_clock_phase(1,0,.24)==0&&cb_clock_phase(0,0,.12)==-1);
    assert(cb_clock_phase(-1,1,.24)==0&&cb_clock_phase(0,1,.12)==1);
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
    CBModeMotion still={0},changing={20,80,1,.25,true,0};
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
    assert([v.wideShownTitleKey.lastObject isEqual:@"Intro"]&&NSWidth(v.modeTrackRect)<first);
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
    ScrollProbe *reader=[[ScrollProbe alloc] initWithFrame:NSMakeRect(0,0,360,30)];
    [reader acceptState:state(chapters,11)];reader.displayMode=CB_MODE_WIDE;
    [reader updateAlternateLayoutAt:1 time:11];reader.command=v.command;
    double started=CACurrentMediaTime();
    [reader beginX:40 at:started];assert(reader.titleScroll.tracking&&!reader.dragging);
    [reader moveTitleTo:10 release:NO time:started+.03];assert(reader.titleScroll.x==-30);
    NSRect reading=reader.modeTrackRect;
    [reader updateAlternateLayoutAt:started+.04 time:101];
    [reader updateAlternateLayoutAt:started+.3 time:101];
    assert(reader.titleScroll.tracking&&NSEqualRects(reader.modeTrackRect,reading));
    [reader endX:0 at:started+.31];assert(!reader.titleScroll.tracking&&reader.titleScroll.pan.running&&seeks==0);
    [reader updateAlternateLayoutAt:started+.6 time:101];
    assert(reader.titleScroll.manual&&NSEqualRects(reader.modeTrackRect,reading));
    // The draw pass releases the hold once the coast has actually landed.
    CBTitleScroll title=reader.titleScroll;
    double settled=title.pan.released+2;
    cb_title_step(&title,settled);reader.titleScroll=title;
    [reader updateAlternateLayoutAt:settled time:101];
    [reader updateAlternateLayoutAt:settled+CB_FADE_OUT_SECONDS time:101];
    assert(!reader.titleScroll.manual&&[reader.wideShownTitleKey.lastObject isEqual:@"End"]);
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
    NSString *encoded=encodedHeat();
    NSMutableDictionary *old=[state(chapters,1) mutableCopy];old[@"heatToken"]=@"old";old[@"heatImage"]=encoded;
    [rasterView acceptState:old];
    assert(rasterView.heatImage==nil);
    NSMutableDictionary *fresh=[state(chapters,2) mutableCopy];fresh[@"documentToken"]=@"new-doc";fresh[@"heatSource"]=@"server-markers";fresh[@"heatToken"]=@"new";fresh[@"heatImage"]=encoded;
    [rasterView acceptState:fresh];
    waitForHeat(rasterView);
    assert(rasterView.heatImage&&[rasterView.heatImageKey isEqual:@"new"]);
    // A malformed replacement must not blank the fallback. Retry the same
    // token after the decode backoff, then drop it on a real video switch.
    NSMutableDictionary *upgrade=[fresh mutableCopy];
    upgrade[@"heatToken"]=@"curve";upgrade[@"heatSource"]=@"player-svg-raster";
    upgrade[@"heatImage"]=@"broken";
    [rasterView acceptState:upgrade];
    assert([rasterView.heatImageKey isEqual:@"new"]);
    NSMutableDictionary *retry=[upgrade mutableCopy];retry[@"heatImage"]=encoded;
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:6];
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
