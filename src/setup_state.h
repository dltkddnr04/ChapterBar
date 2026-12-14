#ifndef CB_SETUP_STATE_H
#define CB_SETUP_STATE_H
#include <stdbool.h>
typedef enum {CBProbeUnknown,CBProbeNoSafari,CBProbeNeedsAutomation,CBProbeNoTab,CBProbeNeedsJS,CBProbeReady} CBProbe;
typedef enum {CBSetupDeveloper,CBSetupJS,CBSetupConnect,CBSetupComplete} CBSetupStage;
static inline CBSetupStage cb_setup_stage(bool dev,bool js,CBProbe probe){
    if(probe==CBProbeReady)return CBSetupComplete;
    if(probe==CBProbeNeedsJS)return CBSetupJS;
    if(js)return CBSetupConnect;
    return dev?CBSetupJS:CBSetupDeveloper;
}
#endif
