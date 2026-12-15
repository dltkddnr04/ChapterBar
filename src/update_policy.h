#ifndef CB_UPDATE_POLICY_H
#define CB_UPDATE_POLICY_H
#include <stdbool.h>
#include <math.h>
#define CB_AUTO_UPDATE_INITIAL_SECONDS 20.0
#define CB_AUTO_UPDATE_CHECK_SECONDS 1800.0
#define CB_AUTO_UPDATE_IDLE_SECONDS 15.0
#define CB_AUTO_UPDATE_STAGE_SECONDS 21600.0
#define CB_AUTO_UPDATE_RETRY_SECONDS 86400.0
// Browser activation, background videos and read-only discovery polls do
// not occupy the Touch Bar. Pending presentation and command work do.
static inline bool cb_auto_update_safe(bool enabled,bool presented,bool attached,bool pendingPresentation,bool command,bool ui){
    return enabled&&!presented&&!attached&&!pendingPresentation&&!command&&!ui;
}
// Once the helper is ready, let an already-running read-only poll finish
// before committing. It can still discover a newly active video.
static inline bool cb_auto_update_can_approve(bool safe,bool polling){
    return safe&&!polling;
}
static inline bool cb_auto_update_proof_valid(bool safe,bool polling,bool freshIdle,bool sameGeneration,bool deadlineValid){
    return cb_auto_update_can_approve(safe,polling)&&freshIdle&&sameGeneration&&deadlineValid;
}
#define CB_AUTO_UPDATE_METADATA_RETRY_SECONDS 60.0
static inline bool cb_auto_update_idle(double *since,double now,bool safe){
    if(!safe||!isfinite(now)){*since=-1;return false;}
    if(!isfinite(*since)||*since<0||now<*since){*since=now;return false;}
    return now-*since>=CB_AUTO_UPDATE_IDLE_SECONDS;
}
static inline bool cb_auto_update_stage_fresh(double prepared,double now){
    return isfinite(prepared)&&isfinite(now)&&now>=prepared&&now-prepared<CB_AUTO_UPDATE_STAGE_SECONDS;
}
static inline bool cb_auto_update_retry_allowed(bool sameTarget,double until,double now){
    return !sameTarget||(isfinite(now)&&isfinite(until)&&now>=until);
}
#endif
