#ifndef CB_ANIMATION_H
#define CB_ANIMATION_H
#include <math.h>
#include <stdbool.h>
// Central UI motion policy. All durations are in seconds, speed in pt/s.
// Keep distinct movement roles, but share the opacity timing across modes.
#define CB_FADE_OUT_SECONDS 0.200
#define CB_FADE_IN_SECONDS 0.200
#define CB_WIDE_RESIZE_SECONDS 0.38
#define CB_CAROUSEL_SLIDE_SECONDS 0.42
#define CB_CAROUSEL_EXPAND_SECONDS 0.24
#define CB_CAROUSEL_BROWSE_SECONDS 1.6
#define CB_MARQUEE_SPEED 15.0
#define CB_MARQUEE_DWELL 3.0
#define CB_CLOCK_PREFLIGHT_SECONDS 0.300
#define CB_CLOCK_WARMUP_SECONDS 0.50
#define CB_ANIMATION_FRAME_INTERVAL (1.0/60.0)
#define CB_PRESENTATION_REOPEN_SECONDS .04
#define CB_SPACE_SETTLE_SECONDS .05
#define CB_PRESENTATION_FIRST_RETRY_SECONDS .15
#define CB_PRESENTATION_RETRY_SECONDS .65
#define CB_TRANSITION_BURST_SECONDS .60
#define CB_TRANSITION_POLL_SECONDS .025
#define CB_SEEK_CONFIRM_SECONDS .25
// Display-only scrub resampling: at most four 60 Hz frames of latency.
// Never extrapolate beyond an observed browser position.
#define CB_SCRUB_BLEND_MAX_SECONDS (4.0*CB_ANIMATION_FRAME_INTERVAL)
#define CB_SCRUB_BLEND_MIN_SECONDS CB_ANIMATION_FRAME_INTERVAL
// Shared opacity integrator; callers own their mode-specific label snapshots.
static inline double cb_fade_alpha_step(double alpha,double elapsed,bool fadeIn){
    double dt=fmax(0,elapsed);
    return fadeIn?fmin(1,alpha+dt/CB_FADE_IN_SECONDS):fmax(0,alpha-dt/CB_FADE_OUT_SECONDS);
}
#endif
