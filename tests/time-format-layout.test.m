#import <Cocoa/Cocoa.h>
#import "../src/time_format.h"
#import "../src/interaction.h"
#include <assert.h>
int main(void){@autoreleasepool{
    NSFont *font=[NSFont monospacedDigitSystemFontOfSize:9 weight:NSFontWeightRegular];
    NSDictionary *attr=@{NSFontAttributeName:font};
    const uint64_t totals[]={599,600,3599,3600,5400,35999,36000,43200};
    const uint64_t samples[]={0,9,59,60,599,600,3599,3600,35999,36000};
    for(size_t i=0;i<sizeof(totals)/sizeof(totals[0]);i++){
        char a[CB_CLOCK_BUFFER],b[CB_CLOCK_BUFFER];
        cb_clock_format(b,sizeof(b),totals[i],totals[i]);
        NSString *end=[NSString stringWithUTF8String:b];
        NSString *maxLabel=[NSString stringWithFormat:@"%@ / %@",end,end];
        double natural=[maxLabel sizeWithAttributes:attr].width;
        double budget=ceil(natural)+2;
        for(size_t j=0;j<sizeof(samples)/sizeof(samples[0]);j++){
            cb_clock_format(a,sizeof(a),samples[j],totals[i]);
            NSString *label=[NSString stringWithFormat:@"%s / %@",a,end];
            double w=[label sizeWithAttributes:attr].width;
            assert(fabs(w-natural)<.05&&w<=budget);
            // Use the existing collision/fade layout with the new clock budget.
            for(int x=0;x<=550;x+=5){
                TBOverlayLayout o=tb_overlay_layout(3,550,x,100,budget,6);
                if(o.side!=TB_TIME_HIDDEN)assert(tb_time_side_fits(o,o.side,3,550,budget,6));
            }
        }
    }
    puts("PASS: AppKit monospaced clock widths and collision layout");
}return 0;}
