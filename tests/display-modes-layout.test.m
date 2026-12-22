#import "../src/time_format.h"
#import "../src/timeline.h"
#import <QuartzCore/QuartzCore.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>
static NSDictionary *state(NSArray *chapters,double t){
    return @{@"id":@"video",@"documentToken":@"doc",@"duration":@300,@"time":@(t),@"paused":@YES,@"rate":@1,@"seeking":@NO,@"chapters":chapters,@"diagnostics":@{}};
}
static NSDictionary *ch(double t,NSString *title){return @{@"start":@(t),@"title":title};}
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
    void (^draw)(double,CGFloat)=^(double t,CGFloat alpha){
        NSString *s=[v clockAt:t duration:300 total:@"05:00"];
        [v drawClockLabel:s rect:NSMakeRect(420,0,135,30) attributes:font alpha:alpha upper:NO];
    };
    for(int i=0;i<600;i++)draw(12+i/60.,1);
    assert(probe.updates==10 && [probe.reading isEqual:@"00:21"]);
    assert([[duration valueForKey:@"text"] isEqual:@" / 05:00"]);
    v.remainingTime=YES;
    draw(21.5,1);
    assert(probe.updates==11 && [probe.reading isEqual:@"−04:39"]);
    draw(215,1);
    assert(probe.updates==12 && [probe.reading isEqual:@"−01:25"]);
    draw(215,0);
    assert(probe.hidden && duration.hidden);
    draw(215,1);
    assert(probe.updates==13 && !probe.hidden && !duration.hidden);
}
int main(void){@autoreleasepool{
    test_clock_delivery();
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
    Timeline *v=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,555,30)];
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
    // Restore the long-title geometry before the existing input checks.
    [v resetModeLayout];[v updateAlternateLayoutAt:3.5 time:11];
    __block int seeks=0;__block double target=-1;v.command=^(NSString *op,double t,NSString *g){(void)g;if([op isEqual:@"seek"]){seeks++;target=t;}};
    [v beginX:0];assert(!v.dragging);[v endX:0 at:4];
    Timeline *reader=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,360,30)];
    [reader acceptState:state(chapters,11)];reader.displayMode=CB_MODE_WIDE;
    [reader updateAlternateLayoutAt:1 time:11];reader.command=v.command;
    [reader beginX:40];assert(reader.titleScroll.tracking&&!reader.dragging);
    [reader moveTitleTo:10 release:NO];assert(reader.titleScroll.x==-30);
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
    assert([v beginCarouselAt:cx]);[v endCarouselAt:cx];assert(seeks==2&&target==10);
    assert([v beginCarouselAt:cx]);[v moveCarouselTo:cx+20];[v endCarouselAt:cx+20];assert(seeks==2&&v.carouselOffset==off);
    // A stationary long touch expands the pressed card, including when
    // the entire strip fits. The viewport maps only to its chapter.
    __block int previews=0,ends=0,cancels=0;__block NSString *gesture=nil;
    v.command=^(NSString *op,double t,NSString *g){
        if([op isEqual:@"seek"]){seeks++;target=t;}
        if([op isEqual:@"scrubPreview"]){previews++;target=t;gesture=g;}
        if([op isEqual:@"scrubEnd"]){ends++;target=t;assert([gesture isEqual:g]);}
        if([op isEqual:@"scrubCancel"]){cancels++;assert([gesture isEqual:g]);}
    };
    assert([v beginCarouselAt:cx]);
    [v activateCarouselHoldAt:v.carouselHoldDeadline-.01];assert(!v.carouselScrubbing);
    [v acceptState:state(@[],1)];assert(v.carouselTracking&&v.carouselHoldTimer&&[v.state[@"chapters"] count]==3);
    [v acceptState:state(@[ch(0,@"Changed"),ch(10,@"Two"),ch(100,@"Three")],1)];assert(v.carouselTracking&&[v.state[@"chapters"] isEqual:few]);
    v.carouselHoldDeadline=CACurrentMediaTime()-.01;[v activateCarouselHoldAt:CACurrentMediaTime()];
    assert(v.carouselScrubbing&&v.dragging&&v.carouselExpandedIndex==1&&previews==1);
    assert(v.carouselScrubStart==10&&v.carouselScrubEnd==100);
    double vx=NSWidth(v.carouselViewport);
    [v moveCarouselTo:vx*.5];assert(fabs(v.dragTime-55)<.001);
    [v acceptState:state(@[],1)];assert(v.carouselScrubbing&&v.dragging&&v.carouselExpandedIndex==1);
    [v moveCarouselTo:vx+20];assert(v.dragTime==99.95&&target<100);
    [v moveCarouselTo:-20];assert(v.dragTime==10&&target==10);
    [v moveCarouselTo:vx+20];assert(v.dragTime==99.95);
    [v updateAlternateLayoutAt:CACurrentMediaTime() time:v.dragTime];assert(v.carouselActive==1);
    [v endCarouselAt:vx+20];assert(ends==1&&target==99.95&&!v.dragging&&!v.carouselTracking&&!v.carouselScrubbing&&seeks==2);
    [v resetModeLayout];[v updateAlternateLayoutAt:6.5 time:1];
    assert([v beginCarouselAt:cx]);v.carouselHoldDeadline=CACurrentMediaTime()-.01;[v activateCarouselHoldAt:CACurrentMediaTime()];
    [v cancelInput];assert(cancels==1&&ends==1&&!v.carouselScrubbing&&v.carouselExpandedIndex==-1&&!v.carouselHoldTimer);
    assert([v beginCarouselAt:cx]);[v moveCarouselTo:cx+20];assert(!v.carouselHoldTimer&&!v.carouselScrubbing);
    [v endCarouselAt:cx+20];assert(ends==1&&seeks==2);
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
    assert([v beginCarouselAt:20]);
    assert(!v.carouselPan.running&&!v.carouselHoldTimer);
    [v endCarouselAt:20];assert(seeks==beforeCatch);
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
