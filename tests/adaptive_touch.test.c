#include "../src/adaptive_touch.h"
#include <assert.h>
#include <stdio.h>
static double clockNow=1000000;
static bool observe(TBTouchModel *m,bool dragged,double held){
    return tb_touch_observe(m,dragged,held,clockNow+=1);
}
static void train(TBTouchModel *m,double tap,double hold,int n){
    for(int i=0;i<n;i++){
        double jitter=((i%9)-4)*0.009;
        assert(observe(m,false,tap+jitter));
        assert(observe(m,false,hold+jitter));
    }
}
int main(void){
    TBTouchModel m;tb_touch_init(&m);
    assert(tb_touch_threshold(&m)==TB_LONG_PRESS_SECONDS);
    assert(!tb_touch_precise(&m,false,0.1764));
    assert(tb_touch_precise(&m,false,TB_LONG_PRESS_SECONDS));
    assert(tb_touch_precise(&m,true,0.010));
    assert(!observe(&m,true,0.400));
    assert(!observe(&m,false,NAN));
    assert(!observe(&m,false,0.001));
    assert(!observe(&m,false,3.0));
    assert(m.count==0);
    train(&m,0.100,0.420,10);
    assert(tb_touch_threshold(&m)==TB_LONG_PRESS_SECONDS);
    train(&m,0.100,0.420,100);
    double valley;
    assert(tb_touch_estimate(&m,&valley));
    assert(valley>0.220&&valley<0.300);
    assert(tb_touch_threshold(&m)>0.220&&tb_touch_threshold(&m)<0.300);
    assert(tb_touch_precise(&m,false,0.350));
    assert(!tb_touch_precise(&m,false,0.140));
    assert(m.count==TB_TOUCH_WINDOW);
    for(int i=0;i<240;i++)observe(&m,false,0.120+(i%11-5)*0.008);
    assert(!tb_touch_estimate(&m,&valley));
    assert(fabs(tb_touch_threshold(&m)-TB_LONG_PRESS_SECONDS)<0.002);
    tb_touch_init(&m);train(&m,0.310,0.950,100);
    assert(tb_touch_estimate(&m,&valley));
    assert(valley>0.560&&valley<0.690);
    assert(tb_touch_threshold(&m)>0.560&&tb_touch_threshold(&m)<0.690);
    tb_touch_init(&m);
    for(int i=0;i<128;i++)observe(&m,false,0.080+i*0.005);
    assert(!tb_touch_estimate(&m,&valley));
    assert(tb_touch_threshold(&m)==TB_LONG_PRESS_SECONDS);
    tb_touch_init(&m);
    for(int i=0;i<124;i++)observe(&m,false,0.120+(i%7)*0.010);
    for(int i=0;i<4;i++)observe(&m,false,0.850+i*0.010);
    assert(!tb_touch_estimate(&m,&valley));
    assert(tb_touch_threshold(&m)==TB_LONG_PRESS_SECONDS);
    tb_touch_init(&m);
    for(int i=0;i<128;i++){
        double old=tb_touch_threshold(&m);
        observe(&m,false,i%2?0.450:0.100);
        assert(fabs(tb_touch_threshold(&m)-old)<=0.02000001);
    }
    // Fast contacts like those collected in the Touch Duration Lab must survive.
    tb_touch_init(&m);
    assert(observe(&m,false,0.010));
    assert(observe(&m,false,0.016));
    assert(observe(&m,false,0.033));
    train(&m,0.045,0.316,60);
    assert(tb_touch_estimate(&m,&valley));
    assert(valley>0.120&&valley<0.230);
    assert(tb_touch_threshold(&m)>0.120&&tb_touch_threshold(&m)<0.230);
    double last=clockNow;
    assert(!tb_touch_prune(&m,last+10));
    assert(tb_touch_prune(&m,last+TB_TOUCH_MAX_AGE+1));
    assert(m.count==0&&tb_touch_threshold(&m)==TB_LONG_PRESS_SECONDS);
    assert(observe(&m,false,0.025));
    assert(tb_touch_prune(&m,clockNow-1)); // future-dated sample
    assert(m.count==0);
    puts("PASS: adaptive KDE valley, fast/slow users, warmup, single mode, sparse tail, bounded updates");
}
