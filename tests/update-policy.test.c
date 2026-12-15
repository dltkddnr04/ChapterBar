#include "../src/update_policy.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    // The idle context is identical for Finder, Safari showing another tab,
    // and a background video. No frontmost-application gate exists.
    assert(cb_auto_update_safe(true,false,false,false,false,false));
    assert(!cb_auto_update_safe(false,false,false,false,false,false));
    assert(!cb_auto_update_safe(true,true,false,false,false,false));  // modal requested
    assert(!cb_auto_update_safe(true,false,true,false,false,false));  // actual attachment
    assert(!cb_auto_update_safe(true,false,false,true,false,false));  // verified target pending display
    assert(!cb_auto_update_safe(true,false,false,false,true,false));  // command/gesture
    assert(!cb_auto_update_safe(true,false,false,false,false,true));  // setup/menu
    assert(!cb_auto_update_can_approve(true,true));   // drain an existing discovery
    assert(cb_auto_update_can_approve(true,false));
    assert(!cb_auto_update_can_approve(false,false)); // discovery found a target
    assert(!cb_auto_update_can_approve(false,true));
    for(unsigned mask=0;mask<32;mask++){
        bool safe=mask&1,polling=mask&2,fresh=mask&4,same=mask&8,deadline=mask&16;
        assert(cb_auto_update_proof_valid(safe,polling,fresh,same,deadline)==(mask==29));
    }
    double since=-1;
    assert(!cb_auto_update_idle(&since,100,true)&&since==100);
    assert(!cb_auto_update_idle(&since,114,true));
    assert(cb_auto_update_idle(&since,115,true));
    // Read-only polling does not reset the 15-second dwell; it only delays
    // the final handoff. Returning to a video resets it immediately.
    assert(cb_auto_update_idle(&since,116,cb_auto_update_safe(true,false,false,false,false,false)));
    assert(!cb_auto_update_can_approve(true,true));
    assert(!cb_auto_update_idle(&since,116,cb_auto_update_safe(true,false,true,false,false,false))&&since==-1);
    assert(!cb_auto_update_idle(&since,117,true));
    assert(!cb_auto_update_idle(&since,110,true)&&since==110);
    assert(!cb_auto_update_idle(&since,NAN,true));
    assert(cb_auto_update_stage_fresh(1,21600));
    assert(!cb_auto_update_stage_fresh(1,21601));
    assert(!cb_auto_update_stage_fresh(100,99));
    assert(!cb_auto_update_retry_allowed(true,1000,999));
    assert(cb_auto_update_retry_allowed(true,1000,1000));
    assert(cb_auto_update_retry_allowed(false,1000,999));
    puts("PASS: silent update eligibility, idle dwell, stage expiry and rollback cooldown");return 0;
}
