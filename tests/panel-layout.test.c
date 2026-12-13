#include <assert.h>
#include <stdio.h>
#include "../src/interaction.h"
int main(void){
    TBPanelLayout old=tb_panel_layout(600),wide=tb_panel_layout(750);
    assert(old.buttonWidth==72 && old.timelineWidth==520);
    assert(wide.buttonWidth==72 && wide.timelineWidth==670);
    for(int w=0;w<=1200;w++){
        TBPanelLayout p=tb_panel_layout(w);
        assert(p.buttonWidth>=0 && p.buttonWidth<=72);
        assert(p.timelineX>=p.buttonWidth && p.timelineWidth>=0);
        assert(p.timelineX+p.timelineWidth==w);
        if(w>=88){assert(p.timelineWidth==w-80);assert(tb_time(tb_axis_left()+tb_axis_span(p.timelineWidth),p.timelineWidth,200)==200);}
    }
    puts("panel layout: 1201 width cases passed");
}
