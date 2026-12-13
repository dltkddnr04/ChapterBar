#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
static int near(double a,double b){return fabs(a-b)<1e-8;}
int main(void){
    TBSegment full=tb_segment(3,589,100,0,100,true);
    assert(near(full.left,3)&&near(full.width,589));
    TBSegment a=tb_segment(3,500,100,0,20,false),b=tb_segment(3,500,100,20,100,true);
    assert(near(a.left,3)&&near(a.width,98)&&near(b.left,103)&&near(b.width,400));
    assert(near(b.left-a.left-a.width,2));
    TBSegment tiny=tb_segment(3,100,1000,0,1,false);
    assert(near(tiny.width,.1));
    const double starts[]={0,36,55,229,497,588,806,915,1072,1161,1255,1527,1941,2040,2085.781};
    unsigned long n=0;
    for(int w=1;w<=1000;w++){
        double span=tb_axis_span(w),end=3;
        for(int i=0;i<14;i++){
            TBSegment s=tb_segment(3,span,starts[14],starts[i],starts[i+1],i==13);
            assert(s.left>=end-1e-8&&s.width>=0);
            assert(s.left+s.width<=3+span+1e-8);
            double raw=span*(starts[i+1]-starts[i])/starts[14];
            assert(s.width<=raw+1e-8);
            if(i<13&&raw>=2.5)assert(near(raw-s.width,2));
            if(i==13)assert(near(s.left+s.width,3+span));
            end=s.left+s.width;n++;
        }
    }
    printf("PASS: %lu segment geometry cases and explicit gap/continuous/tiny cases\n",n);
}
