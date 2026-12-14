#ifndef CB_ANIMATION_H
#define CB_ANIMATION_H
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
#endif
