#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
static void close_to(double a,double b){assert(fabs(a-b)<1e-8);}
int main(void){
 TBTimeFade f={0};
 assert(!tb_time_fade_step(&f,TB_TIME_RIGHT,0));close_to(f.alpha,1);
 assert(tb_time_fade_step(&f,TB_TIME_LEFT,100));assert(f.side==TB_TIME_RIGHT);close_to(f.alpha,1);
 assert(tb_time_fade_step(&f,TB_TIME_LEFT,100.075));assert(f.side==TB_TIME_RIGHT);close_to(f.alpha,.5);
 assert(tb_time_fade_step(&f,TB_TIME_LEFT,100.151));assert(f.side==TB_TIME_LEFT);close_to(f.alpha,0);
 assert(tb_time_fade_step(&f,TB_TIME_LEFT,100.241));assert(f.side==TB_TIME_LEFT);close_to(f.alpha,.5);
 assert(!tb_time_fade_step(&f,TB_TIME_LEFT,100.332));close_to(f.alpha,1);
 // Reverse direction.
 assert(tb_time_fade_step(&f,TB_TIME_RIGHT,101));assert(f.side==TB_TIME_LEFT);
 assert(tb_time_fade_step(&f,TB_TIME_RIGHT,101.151));assert(f.side==TB_TIME_RIGHT);close_to(f.alpha,0);
 assert(!tb_time_fade_step(&f,TB_TIME_RIGHT,101.34));close_to(f.alpha,1);
 // Preflight fade to hidden, then fade in at the chapter boundary.
 assert(tb_time_fade_step(&f,TB_TIME_HIDDEN,102));
 assert(!tb_time_fade_step(&f,TB_TIME_HIDDEN,102.151));assert(f.side==TB_TIME_HIDDEN);close_to(f.alpha,0);
 assert(tb_time_fade_step(&f,TB_TIME_LEFT,102.18));assert(f.side==TB_TIME_LEFT);close_to(f.alpha,0);
 assert(!tb_time_fade_step(&f,TB_TIME_LEFT,102.37));close_to(f.alpha,1);
 // A cancelled move reverses on the original side, never flashes the other side.
 assert(tb_time_fade_step(&f,TB_TIME_RIGHT,103));
 assert(tb_time_fade_step(&f,TB_TIME_RIGHT,103.075));close_to(f.alpha,.5);
 assert(tb_time_fade_step(&f,TB_TIME_LEFT,103.08));assert(f.side==TB_TIME_LEFT);close_to(f.alpha,.5);
 assert(!tb_time_fade_step(&f,TB_TIME_LEFT,103.18));close_to(f.alpha,1);
 // Hidden state, reopening and geometry changes.
 tb_time_fade_reset(&f);assert(!tb_time_fade_step(&f,TB_TIME_HIDDEN,200));close_to(f.alpha,0);
 assert(tb_time_fade_step(&f,TB_TIME_RIGHT,201));close_to(f.alpha,0);
 assert(!tb_time_fade_step(&f,TB_TIME_RIGHT,201.19));close_to(f.alpha,1);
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
 puts("PASS: sequential fade, reverse, preflight, cancellation, reset, title priority and 2999-frame stress test");
}
