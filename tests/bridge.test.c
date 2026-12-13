#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    const double delays[]={0,.5,1,2,4,8,8};
    for(unsigned int i=0;i<7;i++)assert(tb_bridge_backoff(i)==delays[i]);
    assert(tb_bridge_backoff(1000)==8);
    assert(tb_command_allowed(2,2,3,3,true,true,true,true));
    assert(!tb_command_allowed(1,2,3,3,true,true,true,true));
    assert(!tb_command_allowed(2,2,2,3,true,true,true,true));
    for(int enabled=0;enabled<2;enabled++)for(int foreground=0;foreground<2;foreground++)
    for(int same=0;same<2;same++)for(int ready=0;ready<2;ready++)
        assert(tb_command_allowed(2,2,3,3,enabled,foreground,same,ready)==(enabled&&foreground&&same&&ready));
    puts("PASS: command cancellation guards and bounded bridge backoff");
}
