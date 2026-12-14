#include "../src/setup_state.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    assert(cb_setup_stage(false,false,CBProbeUnknown)==CBSetupDeveloper);
    assert(cb_setup_stage(true,false,CBProbeNeedsAutomation)==CBSetupJS);
    assert(cb_setup_stage(true,true,CBProbeNeedsAutomation)==CBSetupConnect);
    assert(cb_setup_stage(true,true,CBProbeNeedsJS)==CBSetupJS);
    assert(cb_setup_stage(true,true,CBProbeNoTab)==CBSetupConnect);
    assert(cb_setup_stage(false,false,CBProbeNoTab)==CBSetupDeveloper);
    assert(cb_setup_stage(false,false,CBProbeReady)==CBSetupComplete);
    for(int p=CBProbeUnknown;p<CBProbeReady;p++)assert(cb_setup_stage(true,true,(CBProbe)p)!=CBSetupComplete);
    puts("PASS: setup stages and verified completion");
}
