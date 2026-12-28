#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    TBSessionSchedule s={.phase=TB_SESSION_IDLE,.lastPoll=100,.hasVideo=true,.paused=true,.timeoutAt=INFINITY,.previewAt=INFINITY};
    assert(tb_session_wake_at(s)==100.10);
    s.paused=false;assert(tb_session_wake_at(s)==100.05);
    s.phase=TB_SESSION_INTERACTIVE;s.browserHeld=true;
    assert(tb_session_wake_at(s)==100+CB_ANIMATION_FRAME_INTERVAL);
    s.stationary=.21;assert(tb_session_wake_at(s)==100+2*CB_ANIMATION_FRAME_INTERVAL);
    s.browserHeld=false;s.previewAt=100.4;
    assert(isinf(tb_session_poll_at(s))&&tb_session_wake_at(s)==100.4);
    s.outstanding=true;
    assert(isinf(tb_session_wake_at(s)));
    s.timeoutAt=101.2;assert(tb_session_wake_at(s)==101.2);
    s.previewAt=INFINITY;s.outstanding=false;s.draining=true;
    assert(tb_session_wake_at(s)==101.2);
    s.phase=TB_SESSION_DISABLED;assert(isinf(tb_session_wake_at(s)));
    s.phase=TB_SESSION_SETUP;assert(isinf(tb_session_wake_at(s)));
 const double starts[]={0,12,40,120};
 assert(tb_target(25,false,starts,4)==12);
 assert(tb_target(40,false,starts,4)==40);
 assert(tb_target(299,false,starts,4)==120);
 assert(tb_target(11,false,starts,4)==0);
 assert(tb_target(25,true,starts,4)==25);
 assert(tb_target(25,false,NULL,0)==25);
 assert(!tb_dragged(20,24,false));
 assert(tb_dragged(20,25,false));
 assert(tb_dragged(20,20,true));
 // Only short stationary taps snap to a chapter; long presses and drags seek precisely.
 assert(!tb_precise_seek(false,0));
 assert(!tb_precise_seek(false,0.1764));
 assert(tb_precise_seek(false,0.1765));
 assert(tb_precise_seek(false,1.0));
 assert(tb_precise_seek(true,0.01));
 assert(!tb_precise_seek(false,NAN));
 assert(tb_target(25,tb_precise_seek(false,0.1764),starts,4)==12);
 assert(tb_target(25,tb_precise_seek(false,0.1765),starts,4)==25);
 assert(tb_target(25,tb_precise_seek(true,0.01),starts,4)==25);
 assert(tb_target(25,tb_precise_seek(false,0.1765),NULL,0)==25);
 assert(tb_time(3,555,300)==0);
 assert(tb_time(555,555,300)==300);
 assert(tb_axis_span(520)==517);
 assert(tb_time(3+517.0/2,520,300)==150);
 assert(tb_time(519,520,300)<300);
 assert(tb_time(520,520,300)==300);
 assert(tb_time(0,520,300)==0);
 assert(tb_time(489,555,300)<300);
 assert(!tb_seek_confirmed(18,100,.2,1,false));
 assert(tb_seek_confirmed(100.2,100,.2,1,false));
 assert(tb_seek_confirmed(102,100,2,1,false));
 assert(tb_seek_confirmed(100,100,2,1,true));
 assert(!tb_seek_confirmed(103,100,2,1,true));
 assert(!tb_seek_confirmed(100.5,100,0,1,true));
 assert(tb_deferred_intent_valid(10,11,true,true));
 assert(!tb_deferred_intent_valid(12,11,true,true));
 assert(!tb_deferred_intent_valid(10,11,false,true));
 assert(!tb_deferred_intent_valid(10,11,true,false));
 TBOverlayLayout o=tb_overlay_layout(3,513,100,80,62,6);
 assert(o.side==TB_TIME_RIGHT && o.timeX==454 && o.titleX==60);
 o=tb_overlay_layout(3,513,500,100,62,6);
 assert(o.side==TB_TIME_LEFT && o.timeX==3 && o.titleX==416 && o.titleWidth==100);
 o=tb_overlay_layout(3,513,500,80,62,6);
 assert(o.side==TB_TIME_LEFT && o.titleX==436);
 o=tb_overlay_layout(3,513,5,80,62,6);
 assert(o.side==TB_TIME_RIGHT && o.titleX==3);
 o=tb_overlay_layout(3,513,250,460,62,6);
 assert(o.side==TB_TIME_HIDDEN && o.titleWidth==460 && o.timeWidth==0);
 o=tb_overlay_layout(3,513,250,900,62,6);
 assert(o.side==TB_TIME_HIDDEN && o.titleX==3 && o.titleWidth==513);
 o=tb_overlay_layout(3,513,500,0,62,6);
 assert(o.side==TB_TIME_RIGHT && o.timeX==454);
 o=tb_overlay_layout(3,50,28,0,62,6);
 assert(o.side==TB_TIME_HIDDEN);
 o=tb_overlay_layout(3,513,400,96,62,6);
 assert(o.side==TB_TIME_RIGHT && o.titleX+o.titleWidth+6==o.timeX);
 for(int c=0;c<=520;c++)for(int t=0;t<=600;t+=5){
     o=tb_overlay_layout(3,513,c,t,62,6);
     assert(o.titleX>=3 && o.titleX+o.titleWidth<=516);
     if(o.side!=TB_TIME_HIDDEN){
         assert(o.timeX>=3 && o.timeX+o.timeWidth<=516);
         assert(o.titleWidth==0 || o.timeX>=o.titleX+o.titleWidth+6 || o.timeX+o.timeWidth+6<=o.titleX);
     }
 }
 puts("PASS: interaction, long-press threshold, exact seek, overlay cases and exhaustive overlay sweep (63041 combinations)");
}
