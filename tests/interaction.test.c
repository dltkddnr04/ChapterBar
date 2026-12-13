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
 puts("PASS: 22 assertions for tap/drag classification, chapter snap, timeline mapping and seek acknowledgement");
}
