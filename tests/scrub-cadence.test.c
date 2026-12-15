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
    double previous=tb_scrub_blend_value(b,.045);
    tb_scrub_blend_sample(&b,5,.045);
    assert(fabs(tb_scrub_blend_value(b,.045)-previous)<1e-8);
    assert(tb_scrub_blend_value(b,.065)==5);
    tb_scrub_blend_sample(&b,5,3.0);
    tb_scrub_blend_sample(&b,45,3.01);
    assert(b.duration<=CB_ANIMATION_FRAME_INTERVAL+1e-8);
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
