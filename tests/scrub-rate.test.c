#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    assert(tb_poll_interval(true,false,true,false)==CB_ANIMATION_FRAME_INTERVAL);
    assert(tb_poll_interval(true,false,true,true)==CB_ANIMATION_FRAME_INTERVAL);
    assert(tb_poll_interval(true,false,false,false)==.05);
    assert(tb_poll_interval(true,false,false,true)==.10);
    assert(tb_poll_interval(false,false,false,false)==.20);
    assert(tb_poll_interval(true,true,true,false)==.05);
    assert(tb_preview_due(false,0,false)); // new gesture
    assert(!tb_preview_due(true,.008,true));
    assert(tb_preview_due(true,.016,true)); // early timer
    assert(!tb_preview_due(true,.39,false));
    assert(tb_preview_due(true,.40,false)); // stationary lease
    double fallback=tb_preview_wake_at(10,10.008,true);
    assert(fallback>10+CB_ANIMATION_FRAME_INTERVAL&&fallback<10+CB_ANIMATION_FRAME_INTERVAL+.001);
    assert(tb_preview_wake_at(10,10.009,true)==fallback);
    assert(tb_preview_wake_at(10,10.025,true)<=10.025);
    assert(tb_preview_wake_at(10,10.010,false)==10+TB_PREVIEW_LEASE_SECONDS);
    assert(tb_scrub_follow_interval(true,0)==CB_ANIMATION_FRAME_INTERVAL);
    assert(tb_scrub_follow_interval(true,.25)==2*CB_ANIMATION_FRAME_INTERVAL);
    assert(tb_scrub_follow_interval(false,0)==2*CB_ANIMATION_FRAME_INTERVAL);
    // Simulate many fast replies, plus a stalled bridge. No backlog bursts.
    int dispatched=0;double last=-1;
    for(int i=0;i<1000;i++){
        double now=i*.001;
        if(i>300&&i<400)continue;
        if(tb_frame_due(now-last,tb_scrub_follow_interval(true,0))){
            assert(now-last>=.015);last=now;dispatched++;
        }
    }
    assert(dispatched>=52&&dispatched<=58);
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
    puts("PASS: frame-paced sampling, preview lease, bounded scrub interpolation and reversal");return 0;
}
