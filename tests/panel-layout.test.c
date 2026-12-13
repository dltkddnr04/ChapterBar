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
    for(int e=0;e<2;e++)for(int t=0;t<2;t++)for(int l=0;l<2;l++){
        double budget=tb_panel_budget(e,t,l);
        assert(budget==((e&&!t&&!l)?676:600));
        for(int bounds=0;bounds<=1200;bounds++){
            double effective=fmin(bounds,budget);
            TBPanelLayout p=tb_panel_layout(effective);
            assert(p.timelineX+p.timelineWidth<=budget);
            if(effective>=88)assert(tb_time(tb_axis_left()+tb_axis_span(p.timelineWidth),p.timelineWidth,2085)==2085);
        }
    }
    TBPanelLayout compact=tb_panel_layout(tb_panel_budget(true,false,false));
    assert(compact.timelineWidth==596 && tb_axis_span(compact.timelineWidth)==593);
    assert(tb_panel_expanded_budget(676,false)==676);
    assert(tb_panel_expanded_budget(676,true)==684);
    assert(tb_panel_expanded_budget(600,true)==600);
    assert(tb_panel_expanded_budget(650,true)==650);
    TBPanelLayout expanded=tb_panel_layout(tb_panel_expanded_budget(676,true));
    assert(expanded.buttonWidth==72 && expanded.timelineX==80);
    assert(expanded.timelineWidth==604 && tb_axis_span(expanded.timelineWidth)==601);
    assert(tb_time(604,604,200)==200);
    for(int w=8;w<=1200;w++){
        double span=tb_axis_span(w);
        assert(tb_axis_left()+span==w);
        for(int i=0;i<=100;i++){
            double center=tb_axis_left()+span*i/100;
            double left=tb_playhead_left(center,w);
            assert(left>=0 && left+7<=w);
            if(center>=3.5&&center<=w-3.5)assert(fabs(left+3.5-center)<1e-9);
        }
        assert(tb_playhead_left(w,w)==w-7);
    }
    puts("panel layout: 1201 width cases + 9608 capped cases + 120493 playhead cases passed");
}
