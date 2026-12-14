#include "../src/adaptive_touch.h"
#include <assert.h>
#include <stdio.h>
static void train(TBTouchModel *m,double tap,double hold,int n){
    for(int i=0;i<n;i++){
        double jitter=((i%9)-4)*0.009;
        assert(tb_touch_observe(m,false,tap+jitter));
        assert(tb_touch_observe(m,false,hold+jitter));
    }
}
int main(void){
    TBTouchModel m;tb_touch_init(&m);
    assert(tb_touch_threshold(&m)==0.500);
    assert(!tb_touch_precise(&m,false,0.499));
    assert(tb_touch_precise(&m,false,0.500));
    assert(tb_touch_precise(&m,true,0.010));
    assert(!tb_touch_observe(&m,true,0.400));
    assert(!tb_touch_observe(&m,false,NAN));
    assert(!tb_touch_observe(&m,false,0.010));
    assert(!tb_touch_observe(&m,false,3.0));
    assert(m.count==0);
    train(&m,0.100,0.420,10);
    assert(tb_touch_threshold(&m)==0.500);
    train(&m,0.100,0.420,100);
    double valley;
    assert(tb_touch_estimate(&m,&valley));
    assert(valley>0.220&&valley<0.300);
    assert(tb_touch_threshold(&m)>0.220&&tb_touch_threshold(&m)<0.300);
    assert(tb_touch_precise(&m,false,0.350));
    assert(!tb_touch_precise(&m,false,0.140));
    assert(m.count==TB_TOUCH_WINDOW);
    for(int i=0;i<240;i++)tb_touch_observe(&m,false,0.120+(i%11-5)*0.008);
    assert(!tb_touch_estimate(&m,&valley));
    assert(fabs(tb_touch_threshold(&m)-0.500)<0.002);
    tb_touch_init(&m);train(&m,0.310,0.950,100);
    assert(tb_touch_estimate(&m,&valley));
    assert(valley>0.560&&valley<0.690);
    assert(tb_touch_threshold(&m)>0.560&&tb_touch_threshold(&m)<0.690);
    tb_touch_init(&m);
    for(int i=0;i<128;i++)tb_touch_observe(&m,false,0.080+i*0.005);
    assert(!tb_touch_estimate(&m,&valley));
    assert(tb_touch_threshold(&m)==0.500);
    tb_touch_init(&m);
    for(int i=0;i<124;i++)tb_touch_observe(&m,false,0.120+(i%7)*0.010);
    for(int i=0;i<4;i++)tb_touch_observe(&m,false,0.850+i*0.010);
    assert(!tb_touch_estimate(&m,&valley));
    assert(tb_touch_threshold(&m)==0.500);
    tb_touch_init(&m);
    for(int i=0;i<128;i++){
        double old=tb_touch_threshold(&m);
        tb_touch_observe(&m,false,i%2?0.450:0.100);
        assert(fabs(tb_touch_threshold(&m)-old)<=0.02000001);
    }
    puts("PASS: adaptive KDE valley, fast/slow users, warmup, single mode, sparse tail, bounded updates");
}
