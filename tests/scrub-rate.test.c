#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    assert(fabs(tb_scrub_poll_interval(0)-1.0/30.0)<1e-9);
    assert(fabs(tb_scrub_poll_interval(.001)-1.0/60.0)<1e-9);
    assert(fabs(tb_scrub_poll_interval(.04)-.046)<1e-9);
    assert(fabs(tb_scrub_poll_interval(.5)-.10)<1e-9);
    puts("PASS: adaptive scrub polling bounds");return 0;
}
