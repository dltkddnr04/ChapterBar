#ifndef TB_ADAPTIVE_TOUCH_H
#define TB_ADAPTIVE_TOUCH_H
#include "interaction.h"
// Local, unlabeled contact durations only. Never train on the classifier's own output.
#define TB_TOUCH_WINDOW 128
#define TB_TOUCH_MIN_SAMPLES 24
#define TB_TOUCH_MIN_SECONDS 0.005
#define TB_TOUCH_MAX_SECONDS 1.600
#define TB_TOUCH_MIN_THRESHOLD 0.090
#define TB_TOUCH_MAX_THRESHOLD 0.750
#define TB_TOUCH_STEP 0.005
#define TB_TOUCH_GRID 321
#define TB_TOUCH_MAX_AGE (7.0*24*60*60)
typedef struct {
    double samples[TB_TOUCH_WINDOW],timestamps[TB_TOUCH_WINDOW];
    size_t count,next,updates;
    double threshold;
} TBTouchModel;
static inline void tb_touch_init(TBTouchModel *m){*m=(TBTouchModel){0};m->threshold=TB_LONG_PRESS_SECONDS;}
static inline bool tb_touch_sample_valid(double t){return isfinite(t)&&t>=TB_TOUCH_MIN_SECONDS&&t<=TB_TOUCH_MAX_SECONDS;}
static inline bool tb_touch_append(TBTouchModel *m,double t,double now){
    if(!tb_touch_sample_valid(t)||!isfinite(now)||now<=0)return false;
    m->samples[m->next]=t;m->timestamps[m->next]=now;m->next=(m->next+1)%TB_TOUCH_WINDOW;
    if(m->count<TB_TOUCH_WINDOW)m->count++;
    return true;
}
// Gaussian KDE on a 5 ms grid. Accept exactly one supported valley, not
// forced clusters or a tail gap. Both modes need a meaningful sample count.
static inline bool tb_touch_valley(const TBTouchModel *m,double bandwidth,double *out){
    if(m->count<TB_TOUCH_MIN_SAMPLES)return false;
    double density[TB_TOUCH_GRID]={0};size_t peaks[TB_TOUCH_GRID],n=0;
    for(size_t i=0;i<TB_TOUCH_GRID;i++){
        double t=i*TB_TOUCH_STEP;
        for(size_t j=0;j<m->count;j++){
            double z=(t-m->samples[j])/bandwidth;
            // Do not truncate Gaussian tails: wide gaps would become a false flat zero valley.
            density[i]+=exp(-0.5*z*z);
        }
    }
    for(size_t i=1;i+1<TB_TOUCH_GRID;i++)
        if(density[i]>density[i-1]&&density[i]>=density[i+1])peaks[n++]=i;
    // A right-edge peak can be a truncated tail, not a reliable second mode.
    size_t accepted=0;double candidate=0;
    for(size_t p=0;p+1<n;p++){
        size_t a=peaks[p],b=peaks[p+1];
        if((b-a)*TB_TOUCH_STEP<0.100||a*TB_TOUCH_STEP>0.450||b*TB_TOUCH_STEP<0.180)continue;
        size_t v=a+1;
        for(size_t i=a+1;i<b;i++)if(density[i]<density[v])v=i;
        double t=v*TB_TOUCH_STEP;
        if(t<TB_TOUCH_MIN_THRESHOLD||t>TB_TOUCH_MAX_THRESHOLD)continue;
        if((v-a)*TB_TOUCH_STEP<0.025||(b-v)*TB_TOUCH_STEP<0.025||density[v]>0.55*fmin(density[a],density[b]))continue;
        // Require mass near both peaks, not just a few isolated long contacts.
        size_t left=0,right=0;
        for(size_t j=0;j<m->count;j++){
            double x=m->samples[j];
            if(x<t&&fabs(x-a*TB_TOUCH_STEP)<=2*bandwidth)left++;
            if(x>t&&fabs(x-b*TB_TOUCH_STEP)<=2*bandwidth)right++;
        }
        size_t minimum=(m->count+9)/10;if(minimum<6)minimum=6;
        if(left<minimum||right<minimum)continue;
        accepted++;candidate=t;
    }
    if(accepted!=1)return false;
    *out=candidate;return true;
}
static inline bool tb_touch_estimate(const TBTouchModel *m,double *out){
    double a=0,b=0;
    // A real valley should survive a moderate bandwidth change.
    if(!tb_touch_valley(m,0.030,&a)||!tb_touch_valley(m,0.045,&b)||fabs(a-b)>0.050)return false;
    *out=(a+b)/2;return true;
}
// Drop expired or future-dated contacts, including after a clock change.
// A stale model without a supported valley returns to the initial threshold.
static inline bool tb_touch_prune(TBTouchModel *m,double now){
    if(!isfinite(now)||now<=0)return false;
    TBTouchModel fresh;tb_touch_init(&fresh);
    size_t first=(m->next+TB_TOUCH_WINDOW-m->count)%TB_TOUCH_WINDOW;
    for(size_t i=0;i<m->count;i++){
        size_t j=(first+i)%TB_TOUCH_WINDOW;
        double age=now-m->timestamps[j];
        if(age>=0&&age<=TB_TOUCH_MAX_AGE)tb_touch_append(&fresh,m->samples[j],m->timestamps[j]);
    }
    if(fresh.count==m->count)return false;
    double target;
    if(tb_touch_estimate(&fresh,&target))fresh.threshold=tb_clamp(m->threshold,TB_TOUCH_MIN_THRESHOLD,TB_TOUCH_MAX_THRESHOLD);
    *m=fresh;return true;
}
static inline double tb_touch_threshold(const TBTouchModel *m){
    return isfinite(m->threshold)&&m->threshold>=TB_TOUCH_MIN_THRESHOLD&&m->threshold<=TB_TOUCH_MAX_THRESHOLD?m->threshold:TB_LONG_PRESS_SECONDS;
}
static inline bool tb_touch_precise(const TBTouchModel *m,bool dragged,double held){
    return dragged||(isfinite(held)&&held>=tb_touch_threshold(m));
}
// Classify the current gesture first, then observe it for subsequent gestures.
// Every four valid contacts, move at most 20 ms. If support vanishes, drift
// back toward the original threshold instead of trusting an old split forever.
static inline bool tb_touch_observe(TBTouchModel *m,bool dragged,double held,double now){
    if(dragged||!tb_touch_append(m,held,now))return false;
    if(++m->updates%4==0){
        double target=TB_LONG_PRESS_SECONDS;
        if(!tb_touch_estimate(m,&target))target=TB_LONG_PRESS_SECONDS;
        double old=tb_touch_threshold(m);
        m->threshold=tb_clamp(old+tb_clamp((target-old)*0.35,-0.020,0.020),TB_TOUCH_MIN_THRESHOLD,TB_TOUCH_MAX_THRESHOLD);
    }
    return true;
}
#endif
