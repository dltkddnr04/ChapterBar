#import "../src/timeline.h"
#import <QuartzCore/QuartzCore.h>
#include <assert.h>
#include <stdio.h>
static NSDictionary *state(NSArray *chapters,double t){
    return @{@"id":@"video",@"documentToken":@"doc",@"duration":@300,@"time":@(t),@"paused":@YES,@"rate":@1,@"seeking":@NO,@"chapters":chapters,@"diagnostics":@{}};
}
static NSDictionary *ch(double t,NSString *title){return @{@"start":@(t),@"title":title};}
int main(void){@autoreleasepool{
    Timeline *v=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    assert(v.displayMode==CB_MODE_TIMELINE);
    NSArray *chapters=@[ch(0,@"Intro"),ch(10,@"A much longer chapter title that must fade at the right edge"),ch(100,@"End")];
    [v acceptState:state(chapters,1)];v.displayMode=CB_MODE_WIDE;
    [v updateAlternateLayoutAt:1 time:1];double first=v.modeTrackRect.size.width;
    [v updateAlternateLayoutAt:2 time:11];assert(fabs(v.modeTrackRect.size.width-first)<.01);
    [v updateAlternateLayoutAt:3 time:11];assert(v.modeTrackRect.size.width<first&&v.modeTrackRect.size.width>=50);
    __block int seeks=0;__block double target=-1;v.command=^(NSString *op,double t,NSString *g){(void)g;if([op isEqual:@"seek"]){seeks++;target=t;}};
    [v beginX:0];assert(!v.dragging);
    double mid=NSMidX(v.modeTrackRect);[v beginX:mid];assert(v.dragging);
    NSRect captured=v.modeInputRect;
    [v updateAlternateLayoutAt:4 time:101];assert(NSEqualRects(captured,v.modeTrackRect));
    [v endX:mid at:v.inputBeganAt+1];assert(seeks==1&&target>100&&target<200);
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
    NSMutableArray *many=[NSMutableArray array];for(int i=0;i<20;i++)[many addObject:ch(i*10,[NSString stringWithFormat:@"Chapter %d with title",i])];
    [v acceptState:state(many,1)];[v updateAlternateLayoutAt:7 time:1];assert(v.carouselOffset==0);
    [v updateAlternateLayoutAt:8 time:195];[v updateAlternateLayoutAt:9 time:195];assert(fabs(v.carouselOffset-(NSWidth(v.carouselViewport)-v.carouselLength))<.01);
    // Resize invalidates the previous hit-test geometry, even before repaint.
    [v setFrameSize:NSMakeSize(490,30)];assert(NSIsEmptyRect(v.carouselViewport));
    [v updateAlternateLayoutAt:10 time:195];assert(v.carouselOffset>=NSWidth(v.carouselViewport)-v.carouselLength-.01);
    [v acceptState:state(many,195)];v.displayMode=CB_MODE_TIMELINE;
    assert(v.state!=nil&&v.displayMode==CB_MODE_TIMELINE&&!v.carouselTracking);
    puts("PASS: native mode transitions, wide stable seek coordinates, carousel fit and edge bounds, tap versus scroll");
}return 0;}
