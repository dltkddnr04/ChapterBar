#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
int main(void){
 const double starts[]={0,12,40,120};
 assert(tb_target(25,false,starts,4)==12);
 assert(tb_target(40,false,starts,4)==40);
 assert(tb_target(299,false,starts,4)==120);
 assert(tb_target(11,false,starts,4)==0);
 assert(tb_target(25,true,starts,4)==25);
 assert(tb_target(25,false,NULL,0)==25);
 assert(!tb_dragged(20,24,false));
 assert(tb_dragged(20,25,false));
 assert(tb_dragged(20,20,true));
 assert(tb_time(3,555,300)==0);
 assert(tb_time(551,555,300)==300);
 assert(tb_axis_span(520)==513);
 assert(tb_time(3+513.0/2,520,300)==150);
 assert(tb_time(516,520,300)==300);
 assert(tb_time(520,520,300)==300);
 assert(tb_time(0,520,300)==0);
 assert(tb_time(489,555,300)<300);
 assert(!tb_seek_confirmed(18,100,.2,1,false));
 assert(tb_seek_confirmed(100.2,100,.2,1,false));
 assert(tb_seek_confirmed(102,100,2,1,false));
 assert(tb_seek_confirmed(100,100,2,1,true));
 assert(!tb_seek_confirmed(103,100,2,1,true));
 TBOverlayLayout o=tb_overlay_layout(3,513,100,80,62,6);
 assert(o.side==TB_TIME_RIGHT && o.timeX==454 && o.titleX==60);
 o=tb_overlay_layout(3,513,500,100,62,6);
 assert(o.side==TB_TIME_LEFT && o.timeX==3 && o.titleX==416 && o.titleWidth==100);
 o=tb_overlay_layout(3,513,500,80,62,6);
 assert(o.side==TB_TIME_LEFT && o.titleX==436);
 o=tb_overlay_layout(3,513,5,80,62,6);
 assert(o.side==TB_TIME_RIGHT && o.titleX==3);
 o=tb_overlay_layout(3,513,250,460,62,6);
 assert(o.side==TB_TIME_HIDDEN && o.titleWidth==460 && o.timeWidth==0);
 o=tb_overlay_layout(3,513,250,900,62,6);
 assert(o.side==TB_TIME_HIDDEN && o.titleX==3 && o.titleWidth==513);
 o=tb_overlay_layout(3,513,500,0,62,6);
 assert(o.side==TB_TIME_RIGHT && o.timeX==454);
 o=tb_overlay_layout(3,50,28,0,62,6);
 assert(o.side==TB_TIME_HIDDEN);
 o=tb_overlay_layout(3,513,400,96,62,6);
 assert(o.side==TB_TIME_RIGHT && o.titleX+o.titleWidth+6==o.timeX);
 for(int c=0;c<=520;c++)for(int t=0;t<=600;t+=5){
     o=tb_overlay_layout(3,513,c,t,62,6);
     assert(o.titleX>=3 && o.titleX+o.titleWidth<=516);
     if(o.side!=TB_TIME_HIDDEN){
         assert(o.timeX>=3 && o.timeX+o.timeWidth<=516);
         assert(o.titleWidth==0 || o.timeX>=o.titleX+o.titleWidth+6 || o.timeX+o.timeWidth+6<=o.titleX);
     }
 }
 puts("PASS: 22 existing assertions, 9 overlay cases, exhaustive overlay sweep (63041 combinations)");
}
