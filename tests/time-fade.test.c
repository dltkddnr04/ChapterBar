#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
static void close_to(double a,double b){assert(fabs(a-b)<1e-8);}
int main(void){
 TBTimeFade f={0};
 assert(!tb_time_fade_step(&f,TB_TIME_RIGHT,0));close_to(f.alpha,1);
 assert(tb_time_fade_step(&f,TB_TIME_LEFT,100));assert(f.side==TB_TIME_RIGHT);close_to(f.alpha,1);
 assert(tb_time_fade_step(&f,TB_TIME_LEFT,100.125));assert(f.side==TB_TIME_RIGHT);close_to(f.alpha,.5);
 assert(tb_time_fade_step(&f,TB_TIME_LEFT,100.251));assert(f.side==TB_TIME_LEFT);close_to(f.alpha,0);
 assert(tb_time_fade_step(&f,TB_TIME_LEFT,100.376));assert(f.side==TB_TIME_LEFT);close_to(f.alpha,.5);
 assert(!tb_time_fade_step(&f,TB_TIME_LEFT,100.502));close_to(f.alpha,1);
 // Reverse direction.
 assert(tb_time_fade_step(&f,TB_TIME_RIGHT,101));assert(f.side==TB_TIME_LEFT);
 assert(tb_time_fade_step(&f,TB_TIME_RIGHT,101.251));assert(f.side==TB_TIME_RIGHT);close_to(f.alpha,0);
 assert(!tb_time_fade_step(&f,TB_TIME_RIGHT,101.502));close_to(f.alpha,1);
 // Preflight fade to hidden, then fade in at the chapter boundary.
 assert(tb_time_fade_step(&f,TB_TIME_HIDDEN,102));
 assert(!tb_time_fade_step(&f,TB_TIME_HIDDEN,102.251));assert(f.side==TB_TIME_HIDDEN);close_to(f.alpha,0);
 assert(tb_time_fade_step(&f,TB_TIME_LEFT,102.28));assert(f.side==TB_TIME_LEFT);close_to(f.alpha,0);
 assert(!tb_time_fade_step(&f,TB_TIME_LEFT,102.54));close_to(f.alpha,1);
 // A cancelled move reverses on the original side, never flashes the other side.
 assert(tb_time_fade_step(&f,TB_TIME_RIGHT,103));
 assert(tb_time_fade_step(&f,TB_TIME_RIGHT,103.125));close_to(f.alpha,.5);
 assert(tb_time_fade_step(&f,TB_TIME_LEFT,103.13));assert(f.side==TB_TIME_LEFT);close_to(f.alpha,.5);
 assert(!tb_time_fade_step(&f,TB_TIME_LEFT,103.26));close_to(f.alpha,1);
 // Hidden state, reopening and geometry changes.
 tb_time_fade_reset(&f);assert(!tb_time_fade_step(&f,TB_TIME_HIDDEN,200));close_to(f.alpha,0);
 assert(tb_time_fade_step(&f,TB_TIME_RIGHT,201));close_to(f.alpha,0);
 assert(!tb_time_fade_step(&f,TB_TIME_RIGHT,201.26));close_to(f.alpha,1);
 tb_time_fade_reset(&f);assert(!tb_time_fade_step(&f,TB_TIME_LEFT,300));close_to(f.alpha,1);
 TBOverlayLayout o=tb_overlay_layout(3,513,500,80,62,6);
 assert(tb_time_side_fits(o,TB_TIME_LEFT,3,513,62,6));
 assert(!tb_time_side_fits(o,TB_TIME_RIGHT,3,513,62,6));
 o=tb_overlay_layout(3,513,250,900,62,6);
 assert(!tb_time_side_fits(o,TB_TIME_RIGHT,3,513,62,6));assert(!tb_time_side_fits(o,TB_TIME_LEFT,3,513,62,6));
 // Every side change in repeated transitions must occur at zero opacity.
 tb_time_fade_reset(&f);tb_time_fade_step(&f,TB_TIME_RIGHT,0);
 for(int i=1;i<3000;i++){
    TBTimeSide old=f.side;TBTimeSide desired=(TBTimeSide)((i/29)%3);
    tb_time_fade_step(&f,desired,i/60.0);
    assert(f.alpha>=0&&f.alpha<=1);if(old!=f.side)close_to(f.alpha,0);
 }
 // Integration regression: the old renderer gated visibility on geometry.
 // Abruptly move the head into the old clock's space; the clock must remain
 // drawable at every nonzero alpha and the title retains its full width.
 tb_time_fade_reset(&f);tb_time_fade_step(&f,TB_TIME_RIGHT,0);
 o=tb_overlay_layout(3,589,585,140,65,6);
 assert(o.side==TB_TIME_LEFT&&!tb_time_side_fits(o,TB_TIME_RIGHT,3,589,65,6));
 for(int i=0;i<=15;i++){
     tb_time_fade_step(&f,o.side,1+i/60.0);
     TBOverlayLayout r=tb_overlay_during_fade(o,f,3,589,65,6);
     close_to(r.titleWidth,o.titleWidth);
     if(i<15){assert(f.side==TB_TIME_RIGHT&&tb_time_should_draw(f));assert(tb_time_side_fits(r,f.side,3,589,65,6));}
     else {assert(f.side==TB_TIME_LEFT&&!tb_time_should_draw(f));close_to(r.titleX,o.titleX);}
 }
 tb_time_fade_step(&f,TB_TIME_LEFT,1.375);assert(tb_time_should_draw(f));close_to(f.alpha,.5);
 // A very long title must not be truncated to make room for the clock.
 o=tb_overlay_layout(3,589,300,560,65,6);assert(o.side==TB_TIME_HIDDEN);
 assert(!tb_title_can_share_clock(589,o.titleWidth,65,6));
 tb_time_fade_step(&f,TB_TIME_HIDDEN,2);assert(tb_time_should_draw(f));
 TBOverlayLayout r=tb_overlay_during_fade(o,f,3,589,65,6);close_to(r.titleWidth,560);
 tb_time_fade_step(&f,TB_TIME_HIDDEN,2.126);assert(!tb_time_should_draw(f));
 // Sweep abrupt position changes in both directions, preserving full title width.
 int cases=0;
 for(int side=TB_TIME_RIGHT;side<=TB_TIME_LEFT;side++)for(int pos=0;pos<=589;pos++)for(int tw=10;tw<=510;tw+=10){
     TBTimeFade clock={(TBTimeSide)side,TB_TIME_HIDDEN,.5,0,true};
     o=tb_overlay_layout(3,589,3+pos,tw,65,6);
     r=tb_overlay_during_fade(o,clock,3,589,65,6);
     assert(tb_time_should_draw(clock));close_to(r.titleWidth,o.titleWidth);
     assert(r.titleX>=3-1e-8&&r.titleX+r.titleWidth<=592+1e-8);
     assert(tb_time_side_fits(r,clock.side,3,589,65,6));
     if(tb_time_side_fits(o,clock.side,3,589,65,6))close_to(r.titleX,o.titleX);
     cases++;
 }
 printf("PASS: clock render visibility during collision, %d collision layout cases\n",cases);
 puts("PASS: sequential fade, reverse, preflight, cancellation, reset, title priority and 2999-frame stress test");
}
