#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
static int near(double a,double b){return fabs(a-b)<1e-8;}
int main(void){
    TBSegment full=tb_segment(3,589,100,0,100,0,100);
    assert(near(full.left,3)&&near(full.width,589));
    TBSegment a=tb_segment(3,500,100,0,20,0,100),b=tb_segment(3,500,100,20,100,0,100);
    assert(near(a.left,3)&&near(a.width,99)&&near(b.left,104)&&near(b.width,399));
    assert(near(b.left-a.left-a.width,2));
    assert(near((a.left+a.width+b.left)/2,103));
    assert(near(tb_segment_fill(a,103),99)&&near(tb_segment_fill(b,103),0));
    assert(near(tb_segment_fill(b,114),10));
    TBSegment tiny=tb_segment(3,100,1000,0,1,0,1000);
    assert(near(tiny.width,.1));
    TBSegment tinyMiddle=tb_segment(3,100,1000,499,501,0,1000);
    assert(near(tinyMiddle.width,.2));
    const double starts[]={0,36,55,229,497,588,806,915,1072,1161,1255,1527,1941,2040,2085.781};
    unsigned long n=0;
    for(int w=1;w<=1000;w++){
        double span=tb_axis_span(w),end=3,d=starts[14];
        for(int i=0;i<14;i++){
            double lo=3+span*(starts[i]/d),hi=3+span*(starts[i+1]/d);
            TBSegment s=tb_segment(3,span,d,starts[i],starts[i+1],starts[i?i-1:i],starts[i<13?i+2:14]);
            assert(s.left>=end-1e-8&&s.width>0);
            assert(s.left>=lo-1e-8&&s.left+s.width<=hi+1e-8);
            double raw=span*(starts[i+1]-starts[i])/d;
            assert(s.width<=raw+1e-8&&s.width>=fmin(raw,.5)-1e-8);
            if(i>0){
                assert(near((end+s.left)/2,lo));
                assert(s.left-end<=2+1e-8);
                double prevRaw=span*(starts[i]-starts[i-1])/d;
                if(raw>=2.5&&prevRaw>=2.5)assert(near(s.left-end,2));
            }else assert(near(s.left,3));
            if(i==13)assert(near(s.left+s.width,3+span));
            assert(near(tb_segment_fill(s,lo),0));
            assert(near(tb_segment_fill(s,hi),s.width));
            end=s.left+s.width;n++;
        }
    }
    printf("PASS: %lu symmetric segment geometry cases and explicit gap/fill/tiny cases\n",n);
}
