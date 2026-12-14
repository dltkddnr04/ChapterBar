#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    assert(!tb_rearm_presentation(false,false,false,false,false));
    assert(!tb_rearm_presentation(true,true,true,true,false));
    assert(tb_rearm_presentation(true,true,false,true,false));
    assert(tb_rearm_presentation(true,true,true,false,false));
    assert(tb_rearm_presentation(true,false,true,true,false));
    assert(tb_rearm_presentation(true,true,true,true,true));
    assert(tb_rediscover_route(false,false,true));
    assert(!tb_rediscover_route(true,false,true));
    assert(tb_rediscover_route(true,true,false));
    assert(!tb_rediscover_route(false,false,false));
    puts("PASS: fullscreen/tab rearm and read-only route recovery");return 0;
}
