#include "../src/animation.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    assert(cb_playback_delay(2,1,.5,100)==.125);
    assert(cb_playback_delay(2,2,1,100)==.0625);
    assert(cb_playback_delay(2,1,12,100)==CB_ANIMATION_FRAME_INTERVAL);
    assert(cb_playback_delay(2,-1,1,100)==CB_ANIMATION_FRAME_INTERVAL);
    assert(fabs(cb_playback_delay(2.95,1,.5,100)-.05)<1e-8);
    assert(fabs(cb_playback_delay(2,2,.5,2.1)-.05)<1e-8);
    int requests=0;
    for(double t=0;t<10;t+=cb_playback_delay(t,1,400./863.,863))requests++;
    assert(requests==80);
    printf("PASS: %d steady playback timer intervals in 10s, clock and chapter boundaries hit\n",requests);
}
