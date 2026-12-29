#ifndef CB_TIME_FORMAT_H
#define CB_TIME_FORMAT_H
#include <math.h>
#include <stdint.h>
#include <inttypes.h>
#include <stdio.h>
#include <stddef.h>
#include "animation.h"
#define CB_CLOCK_MAX_SECONDS UINT64_C(1000000000000)
#define CB_CLOCK_BUFFER 32
// Negative is elapsed, positive is remaining. Swap only at zero opacity.
static inline double cb_clock_phase(double from,int remaining,double elapsed){
    double sign=remaining?1:-1;
    return sign*cb_swap_step(sign*from,elapsed,CB_SWAP_FADE_SECONDS);
}
// Same finite bound as the validated bridge duration. Avoid undefined
// floating-point conversions and preserve the existing floor semantics.
static inline uint64_t cb_clock_seconds(double value){
    if(!isfinite(value)||value<=0)return 0;
    if(value>=(double)CB_CLOCK_MAX_SECONDS)return CB_CLOCK_MAX_SECONDS;
    return (uint64_t)floor(value);
}
static inline uint64_t cb_clock_reading(double time,uint64_t total,int remaining){
    uint64_t elapsed=cb_clock_seconds(time);
    if(elapsed>total)elapsed=total;
    return remaining?total-elapsed:elapsed;
}
static inline unsigned cb_clock_digits(uint64_t n){
    unsigned width=1;while(n>=10){n/=10;width++;}return width;
}
// Both elapsed and total labels use the duration's format, including leading
// zeroes. The colon and slash positions cannot shift during normal playback.
static inline int cb_clock_format(char *out,size_t capacity,uint64_t seconds,uint64_t total){
    if(total>CB_CLOCK_MAX_SECONDS)total=CB_CLOCK_MAX_SECONDS;
    if(seconds>total)seconds=total;
    if(total>=3600){
        int width=(int)cb_clock_digits(total/3600);
        return snprintf(out,capacity,"%0*" PRIu64 ":%02" PRIu64 ":%02" PRIu64,width,seconds/3600,(seconds/60)%60,seconds%60);
    }
    int width=(int)cb_clock_digits(total/60);
    return snprintf(out,capacity,"%0*" PRIu64 ":%02" PRIu64,width,seconds/60,seconds%60);
}
#endif
