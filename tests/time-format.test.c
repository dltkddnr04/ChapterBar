#include "../src/time_format.h"
#include <assert.h>
#include <string.h>
static void check(uint64_t total,uint64_t elapsed,const char *expected){
    char value[CB_CLOCK_BUFFER],end[CB_CLOCK_BUFFER];
    int n=cb_clock_format(value,sizeof(value),elapsed,total);
    int m=cb_clock_format(end,sizeof(end),total,total);
    assert(n>0&&n<CB_CLOCK_BUFFER&&m==n);
    assert(!strcmp(value,expected));
    for(int i=0;i<n;i++)assert((value[i]==':')==(end[i]==':'));
}
int main(void){
    check(0,0,"0:00");
    check(599,0,"0:00");check(599,599,"9:59");
    check(600,9,"00:09");check(600,599,"09:59");check(600,600,"10:00");
    check(3599,0,"00:00");check(3599,3599,"59:59");
    check(3600,0,"0:00:00");check(3600,3599,"0:59:59");check(3600,3600,"1:00:00");
    check(5400,5025,"1:23:45");check(35999,35999,"9:59:59");
    check(36000,0,"00:00:00");check(36000,35999,"09:59:59");check(36000,36000,"10:00:00");
    check(360000,0,"000:00:00");check(360000,360000,"100:00:00");
    check(43200,99999,"12:00:00");
    check(CB_CLOCK_MAX_SECONDS,CB_CLOCK_MAX_SECONDS,"277777777:46:40");
    assert(cb_clock_seconds(-1)==0&&cb_clock_seconds(NAN)==0&&cb_clock_seconds(INFINITY)==0);
    assert(cb_clock_seconds(3599.999)==3599&&cb_clock_seconds(3600.001)==3600);
    assert(cb_clock_seconds(1e100)==CB_CLOCK_MAX_SECONDS);
    const uint64_t totals[]={599,600,3599,3600,5400,35999,36000,43200,360000};
    unsigned long count=0;
    for(size_t i=0;i<sizeof(totals)/sizeof(totals[0]);i++){
        char end[CB_CLOCK_BUFFER],value[CB_CLOCK_BUFFER];
        int n=cb_clock_format(end,sizeof(end),totals[i],totals[i]);
        for(uint64_t s=0;s<=totals[i];s++){
            assert(cb_clock_format(value,sizeof(value),s,totals[i])==n);
            for(int j=0;j<n;j++)assert((value[j]==':')==(end[j]==':'));
            count++;
        }
    }
    printf("PASS: %lu fixed-width elapsed samples, hour boundaries and invalid input\n",count);
    return 0;
}
