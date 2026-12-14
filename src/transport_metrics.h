#ifndef CB_TRANSPORT_METRICS_H
#define CB_TRANSPORT_METRICS_H
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#include <math.h>
#include <stdlib.h>
#define CB_METRIC_CAP 2048
typedef struct {double at,value;} CBMetricSample;
typedef struct {CBMetricSample samples[CB_METRIC_CAP];size_t next,count;} CBMetric;
typedef struct {size_t n;double hz,mean,p95,p99;} CBMetricStats;
static inline void cb_metric_add(CBMetric *m,double at,double value){
    if(!isfinite(at)||!isfinite(value)||value<0)return;
    m->samples[m->next]=(CBMetricSample){at,value};
    m->next=(m->next+1)%CB_METRIC_CAP;if(m->count<CB_METRIC_CAP)m->count++;
}
static inline int cb_metric_cmp(const void *a,const void *b){
    double x=*(const double *)a,y=*(const double *)b;return (x>y)-(x<y);
}
static inline CBMetricStats cb_metric_stats(const CBMetric *m,double now,double start){
    CBMetricStats s={0};double values[CB_METRIC_CAP],sum=0;
    double span=fmin(5,fmax(.001,now-start));
    for(size_t i=0;i<m->count;i++){
        CBMetricSample x=m->samples[i];if(x.at>now||x.at<now-span)continue;
        values[s.n++]=x.value;sum+=x.value;
    }
    s.hz=s.n/span;
    if(s.n){qsort(values,s.n,sizeof(double),cb_metric_cmp);s.mean=sum/s.n;s.p95=values[(size_t)ceil(.95*s.n)-1];s.p99=values[(size_t)ceil(.99*s.n)-1];}
    return s;
}
// Idle checks discover events that cannot push from a standalone Apple Event
// bridge. Active mode advances on completion, not on a periodic 60 Hz clock.
static inline double cb_poll_interval(int mode,bool hasVideo,bool uncertain,bool interactive){
    if(uncertain)return .05;
    if(!hasVideo)return .20;
    if(interactive)return (mode==0||mode==4)?0:1.0/60.0;
    return .05;
}
#endif
