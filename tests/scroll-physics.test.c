#include "../src/display_modes.h"
#include <assert.h>
#include <stdio.h>

static CBCarouselPan release(double view,double length,double x,double v){
    CBCarouselPan p={.speed=v,.sampleTime=1};
    cb_pan_release(&p,view,length,x,1);
    return p;
}

static void test_velocity(void){
    for(int hz=30;hz<=240;hz*=2){
        CBCarouselPan p={.sampleX=-500};
        for(int i=1;i<=hz/5;i++)cb_pan_sample(&p,-500-800.*i/hz,(double)i/hz);
        // The last fractional point of lift is not a reverse flick.
        cb_pan_sample(&p,-659.6,.202);
        cb_pan_release(&p,320,3000,-659.6,.203);
        assert(fabs(p.speed+800)<1e-7);
        assert(cb_pan_value(&p,320,3000,1.2)<-820&&!p.running);
    }
    CBCarouselPan p={.sampleX=-500};
    cb_pan_sample(&p,-540,.04);
    cb_pan_sample(&p,-535,.05);
    assert(p.speed>0);
    cb_pan_sample(&p,-535,.2);
    cb_pan_release(&p,320,3000,-535,.21);
    assert(!p.running);
    cb_pan_sample(&p,-525,.22);
    assert(fabs(p.speed-500)<1e-7);
    puts("PASS: pan velocity across event rates, lift jitter, reversal and stationary release");
}

static void test_springs(void){
    for(int width=30;width<=470;width+=55){
        double w=width,l=w+1200,limit=cb_pan_limit(w);
        double eps=1e-7;
        assert(fabs(cb_pan_drag(w,l,0,eps)/eps-1)<1e-6);
        for(int speed=100;speed<=3600;speed+=100){
            CBCarouselPan p=release(w,l,0,speed);
            assert(fabs(cb_pan_value(&p,w,l,1+eps)/eps-speed)<.02);
            double last=0;bool returning=false;
            for(int i=1;p.running&&i<=120;i++){
                double x=cb_pan_value(&p,w,l,1+i/120.);
                assert(x>=0&&x<limit);
                if(x<last)returning=true;
                if(returning)assert(x<=last);
                assert(fabs(cb_pan_drag(w,l,x,0)-x)<1e-7);
                last=x;
            }
            assert(!p.running&&last==0);
        }
        // Crossing the edge on an inward release must not eat the flick.
        CBCarouselPan p=release(w,l,2,-1200);
        assert(cb_pan_value(&p,w,l,1.2)<-100);
        // A resized viewport can turn a resting overscroll into an interior point.
        p=release(w,l,-1202,0);
        assert(cb_pan_value(&p,w,l+10,1.2)==-1202&&!p.running);
    }
    puts("PASS: spring impact velocity, monotone return, recapture and inward momentum");
}

static void test_frames(void){
    for(int length=321;length<=1400;length+=127){
        for(int x=-length+260;x<=60;x+=17)for(int speed=-3600;speed<=3600;speed+=90){
            CBCarouselPan p=release(320,length,x,speed);
            CBCarouselPan mirror=release(320,length,320-length-x,-speed);
            CBCarouselPan skipped=p;
            double a=0,b=0;
            for(int frame=0;frame<=120;frame++){
                double now=1+frame/60.;
                a=cb_pan_value(&p,320,length,now);
                b=cb_pan_value(&mirror,320,length,now);
                assert(fabs(a+b-(320-length))<1e-6);
                assert(a>=320-length-cb_pan_limit(320)&&a<=cb_pan_limit(320));
                if(frame%12==0)assert(fabs(a-cb_pan_value(&skipped,320,length,now))<1e-6);
                if(!p.running&&!skipped.running)break;
            }
            assert(!p.running&&!mirror.running&&!skipped.running&&a>=320-length&&a<=0);
        }
    }
    puts("PASS: symmetric scroll bounds and identical paths with dropped frames");
}

static void test_wheel(void){
    CBScrollWheel w={0};CBCarouselPan p={0};
    assert(cb_wheel_delta(&w,3.1,-3,true)==3.1);
    assert(cb_wheel_delta(&w,3,-3.1,false)==3);
    double x=cb_wheel_step(&w,&p,300,900,-20,45,1,true,false,false);
    assert(x>0&&x<25&&w.tracking&&!p.running);
    x=cb_wheel_step(&w,&p,300,900,x,-30,1.01,true,false,false);
    assert(fabs(x+5)<1e-6);
    x=cb_wheel_step(&w,&p,300,900,x,0,1.02,false,false,false);
    assert(!w.tracking&&!p.running);
    assert(cb_wheel_delta(&w,1,-2,false)==1);
    assert(cb_wheel_delta(&w,1,-2,true)==-2);
    assert(cb_wheel_delta(&w,3,-1,false)==-1);
    x=cb_wheel_step(&w,&p,300,900,x,8,1.03,false,true,false);
    assert(x>0&&p.running&&w.absorbed);
    double y=cb_wheel_step(&w,&p,300,900,x,30,1.04,false,true,false);
    assert(y==x&&p.released==1.03&&cb_pan_value(&p,300,900,2)==0);
    x=cb_wheel_step(&w,&p,300,900,0,-70,2.1,true,false,false);
    assert(x==-70&&!p.running&&!w.absorbed);
    x=cb_wheel_step(&w,&p,300,900,x,-35,2.2,false,true,false);
    assert(x==-105&&!p.running);
    x=cb_wheel_step(&w,&p,300,900,x,-700,2.3,false,true,true);
    assert(x==-600&&!p.running);
    puts("PASS: trackpad resistance and a single edge spring without duplicate momentum");
}

int main(void){
    test_velocity();test_springs();test_frames();test_wheel();
}
