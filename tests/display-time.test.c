#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    assert(tb_display_time(30,100,1,.5,false,false)==30.5);
    assert(tb_display_time(30,100,2,.5,false,false)==31);
    assert(tb_display_time(30,100,1,5,false,false)==31.5);
    assert(tb_display_time(30,100,1,-2,false,false)==30);
    assert(tb_display_time(30,100,1,.5,true,false)==30);
    assert(tb_display_time(30,100,1,.5,false,true)==30);
    assert(tb_display_time(99,100,2,1,false,false)==100);
    assert(tb_display_time(0,100,-1,1,false,false)==0);
    assert(tb_display_time(NAN,100,1,1,false,false)==0);
    assert(tb_display_time(30,INFINITY,1,1,false,false)==0);
    assert(tb_display_time(30,100,NAN,1,false,false)==30);
    assert(tb_display_time(30,100,1,INFINITY,false,false)==30);
    puts("PASS: 12 playback interpolation assertions");
}
