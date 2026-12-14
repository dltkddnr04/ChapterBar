#include "../src/transport_metrics.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    assert(cb_poll_interval(0,true,false,true)==0);
    assert(cb_poll_interval(4,true,false,true)==0);
    assert(cb_poll_interval(1,true,false,true)==1.0/60.0);
    assert(cb_poll_interval(0,true,false,false)==.05);
    assert(cb_poll_interval(0,false,false,false)==.20);
    assert(cb_poll_interval(0,true,true,true)==.05);
    CBMetric m={0};for(int i=1;i<=100;i++)cb_metric_add(&m,10+i*.01,i);
    CBMetricStats s=cb_metric_stats(&m,12,7);assert(s.n==100&&s.hz==20&&s.mean==50.5&&s.p95==95&&s.p99==99);
    assert(cb_metric_stats(&m,17,7).n==0);
    for(int i=0;i<3000;i++)cb_metric_add(&m,20+i*.001,4);
    assert(m.count==CB_METRIC_CAP);assert(cb_metric_stats(&m,23,18).p95==4);
    puts("PASS: completion-triggered scheduling and rolling transport metrics");
}
