#include <assert.h>
#include <stdio.h>
#include "../src/interaction.h"
int main(void){
    const double scales[]={1,2,3,-1,-2,-3,1.5};
    const double offsets[]={0,.125,-.375,17.7};
    unsigned n=0;
    for(unsigned s=0;s<sizeof(scales)/sizeof(scales[0]);s++){
        for(unsigned o=0;o<sizeof(offsets)/sizeof(offsets[0]);o++){
            double scale=scales[s],offset=offsets[o];
            for(int i=-1000;i<=1000;i++){
                double x=i*.03125,y=tb_snap_to_pixel(x,scale,offset);
                assert(fabs(y*scale+offset-round(y*scale+offset))<1e-9);
                assert(fabs(y-x)<=.5/fabs(scale)+1e-9);
                assert(fabs(tb_snap_to_pixel(y,scale,offset)-y)<1e-9);
                n++;
            }
        }
    }
    assert(tb_snap_to_pixel(10.2,2,0)==10);
    assert(tb_snap_to_pixel(10.3,2,0)==10.5);
    assert(tb_snap_to_pixel(7,0,0)==7);
    printf("PASS: %u device-pixel alignment cases\n",n);
}
