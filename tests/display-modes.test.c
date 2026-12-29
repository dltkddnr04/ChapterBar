#include "../src/display_modes.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    // Original 30 pt composition, free space reclaimed at the bottom,
    // centered thumb and a centered two-row Wide track, respectively.
    assert(cb_track_lift(true,true,1)==0&&cb_track_layout(0,30,2).heatHeight==11);
    double expanded=cb_track_lift(false,true,1);
    assert(10+expanded==1&&cb_track_layout(expanded,30,2).heatHeight==20);
    for(int scale=1;scale<=3;scale++)for(int h=30;h<=36;h++){
        CBTrackLayout bare=cb_track_layout(1.5,h,scale),heat=cb_track_layout(expanded,h,scale);
        assert(fabs(13.5+bare.lift-h*.5)<=.500001/scale);
        assert(heat.heatHeight==20&&fabs((18+heat.lift+heat.heatHeight)-(h*.5+14))<=.500001/scale);
    }
    assert(13.5+cb_track_lift(false,false,1)==15);
    assert((1+17)*.5+cb_track_lift(true,false,1)==15);
    for(int hz=30;hz<=120;hz*=2){
        CBModeMotion edge={0};
        double x=cb_clock_width_step(&edge,0,94,0,false,false);
        assert(x==94);
        for(int n=1;n<=hz*3;n++){
            double time=(double)n/hz;
            double goal=(n/5)%2?103:94;
            double before=cb_motion_value(edge,time);
            x=cb_clock_width_step(&edge,x,goal,time,false,false);
            assert(fabs(x-before)<=.01&&x>=94&&x<=103);
        }
        x=cb_clock_width_step(&edge,x,103,4,false,false);
        assert(cb_clock_width_step(&edge,x,103,5,false,false)==103);
        // Restart after a near-complete drag interruption.
        x=cb_clock_width_step(&edge,102.999,103,6,true,false);
        assert(x==102.999&&cb_clock_width_step(&edge,x,103,7,false,false)==103);
    }
    for(int i=0;i<=1000;i++){
        double p=i/1000.;
        assert(cb_mode_label_alpha(p)*cb_mode_label_alpha(1-p)==0);
        double visible=cb_mode_label_alpha(p);
        assert(cb_track_lift(true,true,visible)==0&&cb_track_lift(false,true,visible)==expanded);
        assert(cb_track_lift(false,false,visible)==1.5);
        if(cb_mode_label_alpha(1-p)>0)assert(cb_track_lift(true,false,visible)==0);
        if(p<=.47)assert(cb_mode_label_alpha(1-p)>0);
        if(p>=.53)assert(cb_mode_label_alpha(p)>0);
    }
    // One visible mode at a time. Retarget exactly when only the shared
    // clock remains, and make sure even a late frame stops at zero.
    CBModeFade modeFade={1,1};
    assert(cb_mode_fade_step(&modeFade,true,true,.3)&&modeFade.body==0&&modeFade.clock==1);
    assert(!cb_mode_fade_step(&modeFade,true,false,.06)&&modeFade.body==0&&fabs(modeFade.clock-.5)<1e-8);
    assert(cb_mode_fade_step(&modeFade,true,false,.2)&&modeFade.body==0&&modeFade.clock==0);
    assert(cb_mode_fade_step(&modeFade,false,false,.3)&&modeFade.body==1&&modeFade.clock==1);
    for(int i=1;i<=10000;i++){
        bool out=(i/9)%2,shared=(i/5)%3==1;
        CBModeFade was=modeFade;
        bool done=cb_mode_fade_step(&modeFade,out,shared,(i%37+1)/1200.);
        assert(modeFade.body>=0&&modeFade.body<=modeFade.clock&&modeFade.clock<=1);
        assert(out?modeFade.body<=was.body:modeFade.body>=was.body);
        if(done)assert(out?modeFade.body==0&&(shared||modeFade.clock==0):modeFade.body==1);
    }
    CBWideFade fade={0};
    assert(cb_wide_fade_step(&fade,false,0)&&fade.alpha==1&&!cb_wide_fade_active(fade));
    assert(!cb_wide_fade_step(&fade,false,1)&&fade.phase==CB_WIDE_OUT&&fade.alpha==1);
    assert(!cb_wide_fade_step(&fade,false,1+CB_FADE_OUT_SECONDS*.5)&&fabs(fade.alpha-.5)<1e-8);
    assert(cb_wide_fade_step(&fade,false,1+CB_FADE_OUT_SECONDS)&&fade.alpha==0);
    assert(!cb_wide_fade_step(&fade,true,1+CB_FADE_OUT_SECONDS+CB_FADE_IN_SECONDS*.5)&&fabs(fade.alpha-.5)<1e-8);
    assert(!cb_wide_fade_step(&fade,true,1+CB_FADE_OUT_SECONDS+CB_FADE_IN_SECONDS)&&fade.alpha==1&&!cb_wide_fade_active(fade));
    // Reversal before swap preserves the displayed title, and a later request
    // may interrupt the incoming fade without flashing at full opacity.
    assert(!cb_wide_fade_step(&fade,false,2));
    assert(!cb_wide_fade_step(&fade,true,2+CB_FADE_OUT_SECONDS*.5)&&fade.phase==CB_WIDE_IN);
    assert(!cb_wide_fade_step(&fade,false,2+CB_FADE_OUT_SECONDS*.5)&&fabs(fade.alpha-.5)<1e-8);
    assert(cb_wide_fade_step(&fade,false,2+CB_FADE_OUT_SECONDS)&&fade.alpha==0);
    assert(cb_wide_fade_step(&fade,false,2.42)&&fade.phase==CB_WIDE_IN&&fade.alpha==0);
    assert(!cb_wide_fade_step(&fade,true,2.52)&&fabs(fade.alpha-.5)<1e-8);
    int shown=0;fade=(CBWideFade){0};
    for(int i=0;i<5000;i++){
        int requested=(i/7)%13;bool initial=!fade.valid;
        if(cb_wide_fade_step(&fade,shown==requested,i*CB_ANIMATION_FRAME_INTERVAL)){
            assert(initial||fade.alpha==0);shown=requested;
        }
        assert(fade.alpha>=0&&fade.alpha<=1);
    }
    puts("PASS: wide sequential fade, cancellation, interruption and rapid seeks");
    assert(cb_display_mode(-1)==CB_MODE_TIMELINE&&cb_display_mode(3)==CB_MODE_TIMELINE);
    assert(cb_display_mode(1)==CB_MODE_WIDE&&cb_display_mode(2)==CB_MODE_CAROUSEL);
    for(int w=0;w<=700;w+=7)for(int clock=0;clock<=200;clock+=13)for(int title=0;title<=800;title+=17){
        CBWideLayout l=cb_wide_layout(w,clock,cb_wide_title_target(w,clock,title));
        assert(l.titleWidth>=0&&l.trackWidth>=0&&l.clockWidth>=0);
        assert(l.trackX+l.trackWidth<=l.clockX+1e-8);
        assert(l.titleWidth<=l.trackX+1e-8);
        assert(l.clockX+l.clockWidth<=w+1e-8);
        double content=cb_content_width(w,clock);
        if(content>=50+cb_wide_title_gap())assert(l.trackWidth>=50-1e-8);
        assert(fabs(l.trackX+l.trackWidth-content)<1e-8);
        TBPanelLayout panel=tb_panel_layout(w+80);
        double gap=panel.timelineX-panel.buttonWidth;
        if(content>0)assert(fabs(l.clockX-content-gap)<1e-8);
        if(l.titleWidth>=cb_wide_title_gap())assert(fabs(l.trackX+tb_axis_left()-l.titleWidth-gap)<1e-8);
    }
    for(int v=0;v<700;v+=3)for(int l=0;l<1000;l+=7)for(int c=0;c<=l;c+=19){
        double x=cb_carousel_center(v,l,c);
        if(l<=v)assert(fabs(x-(v-l)*.5)<1e-8);
        else assert(x<=0&&x>=v-l);
    }
    assert(cb_carousel_card_width(400,1000)==344);
    assert(cb_carousel_card_width(400,20)==42);
    assert(cb_carousel_card_width(400,100)==116);
    for(int w=0;w<=700;w++)assert(cb_carousel_card_width(w,10000)>=0&&cb_carousel_card_width(w,10000)<=w);
    assert(CB_MARQUEE_SPEED==15.0&&CB_MARQUEE_DWELL==3.0);
    CBMarquee shortText={0},longText={0};
    assert(cb_marquee_step(&shortText,20,100,0)==0&&!shortText.valid);
    assert(cb_marquee_step(&shortText,175,100,0)==0);
    assert(cb_marquee_step(&longText,200,100,0)==0);
    for(int i=1;i<=32;i++){
        double now=i*.25;
        double a=cb_marquee_step(&shortText,175,100,now);
        double b=cb_marquee_step(&longText,200,100,now);
        assert(fabs(a-b)<1e-8);
        assert(fabs(a-fmax(0,now-3.0)*15.0)<1e-8);
    }
    assert(fabs(shortText.offset-75)<1e-8&&shortText.atEnd);
    for(int i=33;i<44;i++)assert(fabs(cb_marquee_step(&shortText,175,100,i*.25)-75)<1e-8);
    // The end must disappear completely before a single pixel of the
    // beginning returns, even if the compositor misses the midpoint.
    assert(cb_marquee_step(&shortText,175,100,11)==75&&cb_marquee_alpha(shortText)==1);
    assert(cb_marquee_step(&shortText,175,100,11.06)==75&&fabs(cb_marquee_alpha(shortText)-.5)<1e-8);
    assert(cb_marquee_step(&shortText,175,100,11.12)==0&&cb_marquee_alpha(shortText)==0);
    assert(cb_marquee_step(&shortText,175,100,11.18)==0&&fabs(cb_marquee_alpha(shortText)-.5)<1e-8);
    assert(cb_swap_step(-.3,.2,CB_SWAP_FADE_SECONDS)==0);
    assert(cb_marquee_step(&shortText,175,100,11.24)==0&&!shortText.atEnd);
    for(int i=45;i<=56;i++)assert(cb_marquee_step(&shortText,175,100,i*.25)<1e-8);
    assert(fabs(cb_marquee_step(&shortText,175,100,14.49)-3.75)<1e-8);
    assert(cb_marquee_step(&shortText,150,200,14.5)==0&&!shortText.valid);
    CBMarquee sleeping={0};assert(cb_marquee_step(&sleeping,175,100,0)==0);
    assert(cb_marquee_step(&sleeping,175,100,3)==0);assert(fabs(cb_marquee_step(&sleeping,175,100,3.1)-1.5)<1e-8);
    assert(fabs(cb_marquee_step(&sleeping,175,100,42)-1.5)<1e-8);
    assert(fabs(cb_marquee_step(&sleeping,175,100,42.1)-3)<1e-8);
    // Different overflow lengths still produce the same point velocity.
    CBMarquee loop={0};double prev=0;int jumps=0;
    for(int i=0;i<=3600;i++){
        double now=i/60.0,x=cb_marquee_step(&loop,176,100,now);
        if(x<prev-1e-8){assert(x==0&&fabs(prev-76)<1e-8&&cb_marquee_alpha(loop)==0);jumps++;}
        else assert(x-prev<=CB_MARQUEE_SPEED/60.0+1e-8);
        prev=x;
    }
    assert(jumps>=3);
    puts("PASS: carousel neighbor peek, one-way constant speed marquee, endpoint dwell and sequential fade");
    assert(cb_carousel_center(200,500,20)==0);
    assert(cb_carousel_center(200,500,480)==-300);
    assert(cb_carousel_center(200,500,250)==-150);
    CBCarouselEdgeState edges={0};
    CBCarouselEdges e=cb_carousel_edges(&edges,200,100,50,0);
    assert(e.width==0&&e.leftAlpha==0&&e.rightAlpha==0&&!cb_carousel_edges_active(edges));
    e=cb_carousel_edges(&edges,200,500,0,1);assert(e.leftAlpha==0&&e.rightAlpha==1);
    // A fraction of a point triggers precisely the same fade as a long drag.
    e=cb_carousel_edges(&edges,200,500,-.001,2);assert(e.leftAlpha==0&&cb_carousel_edges_active(edges));
    e=cb_carousel_edges(&edges,200,500,-.001,2+CB_FADE_IN_SECONDS*.5);assert(fabs(e.leftAlpha-.5)<1e-8&&e.rightAlpha==1);
    e=cb_carousel_edges(&edges,200,500,-.001,2+CB_FADE_IN_SECONDS);assert(e.leftAlpha==1&&e.rightAlpha==1&&!cb_carousel_edges_active(edges));
    e=cb_carousel_edges(&edges,200,500,0,3);assert(e.leftAlpha==1&&cb_carousel_edges_active(edges));
    e=cb_carousel_edges(&edges,200,500,0,3+CB_FADE_OUT_SECONDS*.5);assert(fabs(e.leftAlpha-.5)<1e-8);
    // Reverse at half alpha, with no discontinuity.
    e=cb_carousel_edges(&edges,200,500,-150,3+CB_FADE_OUT_SECONDS*.5);assert(fabs(e.leftAlpha-.5)<1e-8);
    e=cb_carousel_edges(&edges,200,500,-.001,3+CB_FADE_OUT_SECONDS*.5+CB_FADE_IN_SECONDS*.5);assert(e.leftAlpha==1);
    // Right fade is independent, and disappears only at the right endpoint.
    e=cb_carousel_edges(&edges,200,500,-300,4);assert(e.leftAlpha==1&&e.rightAlpha==1);
    e=cb_carousel_edges(&edges,200,500,-300,4+CB_FADE_OUT_SECONDS*.5);assert(e.leftAlpha==1&&fabs(e.rightAlpha-.5)<1e-8);
    e=cb_carousel_edges(&edges,200,500,-300,4+CB_FADE_OUT_SECONDS);assert(e.leftAlpha==1&&e.rightAlpha==0&&!cb_carousel_edges_active(edges));
    e=cb_carousel_edges(&edges,200,500,-299.999,5);assert(e.rightAlpha==0&&cb_carousel_edges_active(edges));
    e=cb_carousel_edges(&edges,200,500,-299.999,5+CB_FADE_IN_SECONDS);assert(e.rightAlpha==1);
    e=cb_carousel_edges(&edges,200,200,0,6);assert(e.width==0&&e.leftAlpha==0&&e.rightAlpha==0&&!cb_carousel_edges_active(edges));
    // Initial render reflects actual overflow, without a gratuitous animation.
    for(int v=1;v<700;v+=7)for(int l=v+1;l<v+100;l+=3){
        for(int x=0;x<=l-v;x++){
            edges=(CBCarouselEdgeState){0};
            e=cb_carousel_edges(&edges,v,l,-x,0);
            assert(e.width<=v*.25&&e.width<=18);
            assert(e.leftAlpha==(x>0?1:0));
            assert(e.rightAlpha==(x<l-v?1:0));
            assert(!cb_carousel_edges_active(edges));
        }
    }
    puts("PASS: carousel independent time-based edge fades, tiny overflow, reversal, endpoints and fitting strip");
    assert(cb_chapter_seek(0,400,10,100,true)==10);
    assert(cb_chapter_seek(200,400,10,100,true)==55);
    assert(cb_chapter_seek(400,400,10,100,true)==99.95);
    assert(cb_chapter_seek(-5,400,10,100,true)==10&&cb_chapter_seek(405,400,10,100,true)==99.95);
    assert(cb_chapter_seek(400,400,10,100,false)==100);
    assert(cb_chapter_seek(NAN,400,10,100,true)==10&&cb_chapter_seek(10,0,10,100,true)==10);
    for(int k=1;k<10000;k++){
        double a=k*100.0,b=a+(k%17+1)*.0001;
        double limit=cb_chapter_seek_limit(a,b,true);
        assert(limit>=a&&limit<b);
        assert(cb_chapter_seek(401,400,a,b,true)==limit);
    }
    // Forward and backward jumps sweep in card-space, including gaps,
    // not in seconds or with independently snapping card percentages.
    CBCarouselFill fill={0};
    CBCardGeometry strip[]={{0,40},{45,100},{150,50}};
    assert(cb_carousel_fill_step(&fill,20,0,1,false)==20);
    assert(cb_carousel_fill_step(&fill,175,2,2,false)==20);
    assert(cb_carousel_fill_active(fill,2.1));
    double edge=cb_carousel_fill_step(&fill,175,2,2.21,false);
    assert(fabs(edge-97.5)<1e-8);
    assert(cb_carousel_fill_progress(strip[0],edge)==1);
    assert(fabs(cb_carousel_fill_progress(strip[1],edge)-.525)<1e-8);
    assert(cb_carousel_fill_progress(strip[2],edge)==0);
    assert(fabs(cb_carousel_fill_step(&fill,10,0,2.21,false)-edge)<1e-8);
    assert(fabs(cb_carousel_fill_step(&fill,10,0,3,false)-10)<1e-8);
    assert(!cb_carousel_fill_active(fill,3));
    assert(cb_carousel_fill_step(&fill,190,2,4,true)==190);
    assert(cb_carousel_fill_step(&fill,192,2,4.1,false)==192);
    assert(!cb_carousel_fill_active(fill,4.1));
    puts("PASS: carousel fill sweeps across cards, reverses continuously and bypasses interpolation during scrub");
    CBModeMotion m={0};cb_motion_target(&m,100,0,CB_WIDE_RESIZE_SECONDS,false);
    cb_motion_target(&m,200,1,CB_WIDE_RESIZE_SECONDS,false);
    assert(cb_motion_value(m,1)==100&&cb_motion_active(m,1.1));
    double at=cb_motion_value(m,1.2);cb_motion_target(&m,40,1.2,CB_WIDE_RESIZE_SECONDS,false);
    assert(fabs(cb_motion_value(m,1.2)-at)<1e-8&&cb_motion_value(m,2)==40);
    assert(!cb_motion_active(m,2));
    // Same-direction changes maintain velocity. Even a tiny remaining
    // distance or rapid reversal cannot overshoot the new destination.
    m=cb_motion_between(0,120,0,.4,0);
    double v=cb_motion_velocity(m,.2);
    cb_motion_target(&m,240,.2,.4,false);
    assert(fabs(v-450)<1e-8&&fabs(cb_motion_velocity(m,.2)-v)<1e-8);
    for(int i=1;i<200;i++){
        double t=.2+i*.013,from=cb_motion_value(m,t),to=from+(i%3==0?-.22:11);
        cb_motion_target(&m,to,t,.38,false);
        assert(fabs(cb_motion_value(m,t)-from)<1e-8);
        double last=from;
        for(int j=1;j<=100;j++){
            double p=cb_motion_value(m,t+.0038*j);
            assert((p-last)*(to-from)>=-1e-8&&p>=fmin(from,to)-1e-8&&p<=fmax(from,to)+1e-8);
            last=p;
        }
    }
    CBCardGeometry cards[]={{0,40},{46,54},{106,30}};
    assert(cb_card_at(cards,3,39)==0&&cb_card_at(cards,3,43)==-1&&cb_card_at(cards,3,46)==1);
    assert(cb_first_card_after(NULL,0,0)==0&&cb_card_at(NULL,0,0)==-1);
    for(int i=-10;i<=580;i++){
        double x=i*.25;
        size_t first=0;
        while(first<3&&cards[first].left+cards[first].width<=x)first++;
        assert(cb_first_card_after(cards,3,x)==first);
        assert(cb_card_at(cards,3,x)==(first<3&&cards[first].left<=x?(long)first:-1));
    }
    assert(cb_card_progress(12,10,20)==.2&&cb_card_progress(30,10,20)==1&&cb_card_progress(0,10,20)==0);
    puts("PASS: display mode defaults, wide minimum track, bounded carousel, continuous retarget and card hit testing");return 0;
}
