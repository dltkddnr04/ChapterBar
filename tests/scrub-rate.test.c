#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    assert(tb_poll_interval(true,false,true,false)==0);
    assert(tb_poll_interval(true,false,true,true)==0);
    assert(tb_poll_interval(true,false,false,false)==.05);
    assert(tb_poll_interval(true,false,false,true)==.10);
    assert(tb_poll_interval(false,false,false,false)==.20);
    assert(tb_poll_interval(true,true,true,false)==.05);
    puts("PASS: completion-driven scheduling and idle detection");return 0;
}
