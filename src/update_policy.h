#ifndef CB_UPDATE_POLICY_H
#define CB_UPDATE_POLICY_H
#include <stdbool.h>
#include <math.h>
#define CB_AUTO_UPDATE_INITIAL_SECONDS 20.0
#define CB_AUTO_UPDATE_CHECK_SECONDS 1800.0
#define CB_AUTO_UPDATE_IDLE_SECONDS 15.0
#define CB_AUTO_UPDATE_STAGE_SECONDS 21600.0
#define CB_AUTO_UPDATE_RETRY_SECONDS 86400.0
static inline bool cb_auto_update_safe(bool enabled,bool safari,bool panel,bool work,bool ui){
    return enabled&&!safari&&!panel&&!work&&!ui;
}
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
