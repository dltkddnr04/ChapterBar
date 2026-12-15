#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    assert(tb_poll_interval(true,false,true,false)==0);
    assert(tb_poll_interval(true,false,true,true)==0);
    assert(tb_poll_interval(true,false,false,false)==.05);
    assert(tb_poll_interval(true,false,false,true)==.10);
    assert(tb_poll_interval(false,false,false,false)==.20);
    assert(tb_poll_interval(true,true,true,false)==.05);
    TBScrubBlend blend={0};
    tb_scrub_blend_sample(&blend,20,1);
    assert(tb_scrub_blend_value(blend,1)==20);
    tb_scrub_blend_sample(&blend,40,1.05);
    assert(tb_scrub_blend_value(blend,1.05)==20);
    assert(fabs(tb_scrub_blend_value(blend,1.075)-30)<1e-8);
    // Reverse mid-flight; no jump at the retarget instant.
    double before=tb_scrub_blend_value(blend,1.075);
    tb_scrub_blend_sample(&blend,10,1.075);
    assert(fabs(tb_scrub_blend_value(blend,1.075)-before)<1e-8);
    assert(tb_scrub_blend_value(blend,1.09)<before);
    assert(tb_scrub_blend_value(blend,2)==10&&!tb_scrub_blend_active(blend,2));
    tb_scrub_blend_sample(&blend,100,3);
    assert(blend.duration==CB_SCRUB_BLEND_MAX_SECONDS);
    double at=blend.at;
    tb_scrub_blend_sample(&blend,100,3.01);assert(blend.at==at);
    assert(tb_scrub_blend_value(blend,4)==100);
    tb_scrub_blend_sample(&blend,50,2);assert(tb_scrub_blend_value(blend,2)==50);
    puts("PASS: completion-driven scheduling, bounded scrub interpolation and reversal");return 0;
}
