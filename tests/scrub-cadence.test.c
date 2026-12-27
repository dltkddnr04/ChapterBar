#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    TBScrubBlend b={0};
    tb_scrub_blend_sample(&b,10,0);
    tb_scrub_blend_sample(&b,10,.025);
    tb_scrub_blend_sample(&b,20,.030);
    assert(fabs(b.duration-.030)<1e-8);
    double initial=b.at;
    tb_scrub_blend_sample(&b,20,.040);
    assert(b.at==initial);
    double previous=tb_scrub_blend_value(b,.055);
    tb_scrub_blend_sample(&b,5,.055);
    assert(fabs(tb_scrub_blend_value(b,.055)-previous)<1e-8);
    assert(tb_scrub_blend_value(b,.075)==5);
    tb_scrub_blend_sample(&b,5,3.0);
    tb_scrub_blend_sample(&b,45,3.01);
    assert(b.duration<=CB_ANIMATION_FRAME_INTERVAL+1e-8);
    // Two consecutive forward updates leave a display sample available
    // even when the next Safari response misses a frame.
    double frame=CB_ANIMATION_FRAME_INTERVAL;
    tb_scrub_blend_sample(&b,55,3.01+frame);
    double middle=tb_scrub_blend_value(b,3.01+2*frame);
    assert(middle>45&&middle<55);
    tb_scrub_blend_sample(&b,55,3.01+2*frame);
    assert(tb_scrub_blend_value(b,3.01+3.1*frame)==55);
    tb_scrub_blend_sample(&b,65,3.01+3.2*frame);
    tb_scrub_blend_sample(&b,35,3.01+4*frame);
    assert(b.duration==frame&&tb_scrub_blend_value(b,3.01+5.1*frame)==35);
    for(int i=0;i<2000;i++){
        double now=4+i*.011,target=100+50*sin(i*.22);
        double start=tb_scrub_blend_value(b,now);
        tb_scrub_blend_sample(&b,target,now);
        for(int j=0;j<=100;j++){
            double x=tb_scrub_blend_value(b,now+j*.001);
            assert(x>=fmin(start,target)-1e-9&&x<=fmax(start,target)+1e-9);
        }
    }
    puts("PASS: duplicate samples, reversal, restart and bounded motion");
}
