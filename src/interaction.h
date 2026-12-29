#ifndef TB_INTERACTION_H
#define TB_INTERACTION_H
#include <math.h>
#include <stdbool.h>
#include <stddef.h>
#include "animation.h"
static inline double tb_clamp(double x,double low,double high){return fmax(low,fmin(high,x));}
// Follow a moving preview at display cadence. A fast WebKit reply is not
// itself a reason to issue another read.
static inline double tb_poll_interval(bool hasVideo,bool uncertain,bool interactive,bool paused){
    if(uncertain)return .05;
    if(!hasVideo)return .20;
    if(interactive)return CB_ANIMATION_FRAME_INTERVAL;
    return paused?.10:.05;
}
// Allow a little timer jitter. A tick arriving just before the deadline
// should not turn a 60 Hz stream into a sequence of 33 ms frames.
static inline bool tb_frame_due(double elapsed,double interval){
    return elapsed>=interval-.0015;
}
static inline double tb_scrub_follow_interval(bool held,double stationary){
    return held&&stationary<.20?CB_ANIMATION_FRAME_INTERVAL:2*CB_ANIMATION_FRAME_INTERVAL;
}
#define TB_PREVIEW_LEASE_SECONDS .40
static inline bool tb_preview_due(bool sameGesture,double elapsed,bool moved){
    return !sameGesture||(moved?tb_frame_due(elapsed,CB_ANIMATION_FRAME_INTERVAL):elapsed>=TB_PREVIEW_LEASE_SECONDS-1e-9);
}
// Give the next touch sample a chance to arrive before the fallback fires.
// Input still sends directly when due. Never defer a late bridge reply or
// move the deadline forward as additional coordinates arrive.
static inline double tb_preview_wake_at(double last,double now,bool moved){
    if(!moved)return last+TB_PREVIEW_LEASE_SECONDS;
    double due=last+CB_ANIMATION_FRAME_INTERVAL;
    return due>now?due+.00075:due;
}
// Bound reuse of an ordinary route during reads and focused drag previews.
// Space changes reset the timestamp. A clock discontinuity also expires it.
static inline bool tb_route_audit_due(double last,double now){
    return !(last>0&&now>=last&&now-last<.8);
}
// Only read-only requests may rediscover after an ambiguous transport error.
static inline bool tb_rediscover_route(bool command,bool explicitMiss,bool failed){
    return failed?!command:explicitMiss;
}
// A successful sample from a changed presentation context must re-arm the
// modal even if the private API's last request was marked as presented.
static inline bool tb_rearm_presentation(bool hadState,bool sameDocument,bool sameMode,bool sameRevision,bool uncertain){
    return hadState&&(uncertain||!sameDocument||!sameMode||!sameRevision);
}
// Explicit scheduling policy: the session can be blocked, discovering,
// uncertain, idle, or actively following a gesture. The queue owns in-flight
// transactions; transitions do not cancel an already-dispatched side effect.
// Finder can own keyboard focus while WebKit fullscreen owns the display.
typedef enum { TB_SAFARI_NONE,TB_SAFARI_FOREGROUND,TB_SAFARI_FULLSCREEN_ONLY } TBSafariContext;
static inline TBSafariContext tb_safari_context(bool safariFront,bool finderFront,bool surface){
    return safariFront?TB_SAFARI_FOREGROUND:(finderFront&&surface?TB_SAFARI_FULLSCREEN_ONLY:TB_SAFARI_NONE);
}
static inline bool tb_safari_target_allowed(TBSafariContext context,bool fullscreen){
    return context==TB_SAFARI_FOREGROUND||(context==TB_SAFARI_FULLSCREEN_ONLY&&fullscreen);
}
typedef enum { TB_SESSION_DISABLED,TB_SESSION_BACKGROUND,TB_SESSION_SETUP,TB_SESSION_BACKOFF,TB_SESSION_UNCERTAIN,TB_SESSION_DISCOVERY,TB_SESSION_IDLE,TB_SESSION_INTERACTIVE } TBSessionPhase;
static inline TBSessionPhase tb_session_phase(bool enabled,bool foreground,bool setup,bool backoff,bool uncertain,bool target,bool interactive){
    if(!enabled)return TB_SESSION_DISABLED;
    // The setup wizard owns its probes and wakes the session on close.
    // Even Finder's fullscreen fallback is unnecessary while it is open.
    if(setup)return TB_SESSION_SETUP;
    if(!foreground)return TB_SESSION_BACKGROUND;
    if(backoff)return TB_SESSION_BACKOFF;
    if(uncertain)return TB_SESSION_UNCERTAIN;
    if(!target)return TB_SESSION_DISCOVERY;
    return interactive?TB_SESSION_INTERACTIVE:TB_SESSION_IDLE;
}
// A bounded wake-up window, not a permanent increase in polling rate.
// Even in a background phase, sample the native context briefly after a
// Space change: Finder may become eligible only after the Space settles.
static inline bool tb_transition_active(double now,double until){
    return isfinite(now)&&isfinite(until)&&now<until;
}
static inline double tb_transition_poll_interval(bool hasVideo,bool uncertain,bool interactive,bool paused,bool transitioning){
    double normal=tb_poll_interval(hasVideo,uncertain,interactive,paused);
    return transitioning?fmin(normal,CB_TRANSITION_POLL_SECONDS):normal;
}
// Absolute monotonic deadlines. An outstanding request resumes the session
// through its completion, so it needs no periodic bridge or preview tick.
typedef struct {
    TBSessionPhase phase;
    bool finder, transitioning, outstanding, draining, hasVideo, paused, browserHeld;
    double now, lastPoll, readyAt, stationary;
    double previewAt, timeoutAt; // INFINITY when absent
} TBSessionSchedule;
static inline double tb_session_poll_at(TBSessionSchedule s){
    if(s.outstanding||s.draining||s.phase==TB_SESSION_SETUP||s.phase==TB_SESSION_DISABLED||s.phase==TB_SESSION_BACKGROUND)return INFINITY;
    bool interactive=s.phase==TB_SESSION_INTERACTIVE;
    double interval=tb_transition_poll_interval(s.hasVideo,s.phase==TB_SESSION_UNCERTAIN,interactive,s.paused,s.transitioning);
    if(interactive&&!s.transitioning)interval=tb_scrub_follow_interval(s.browserHeld,s.stationary);
    // A verified local drag gets state in the command response. The lease
    // refresh replaces both foreground polling and a stationary frame loop.
    if(interactive&&isfinite(s.previewAt))return INFINITY;
    return fmax(s.readyAt,s.lastPoll+interval);
}
static inline double tb_session_wake_at(TBSessionSchedule s){
    if(s.phase==TB_SESSION_DISABLED||s.phase==TB_SESSION_SETUP)return INFINITY;
    if(s.phase==TB_SESSION_BACKGROUND){
        if(s.transitioning)return s.now+CB_TRANSITION_POLL_SECONDS;
        return s.finder?s.now+.25:INFINITY;
    }
    double wake=fmin(s.timeoutAt,tb_session_poll_at(s));
    if(!s.outstanding&&s.phase==TB_SESSION_INTERACTIVE)wake=fmin(wake,s.previewAt);
    return wake;
}
static inline double tb_fullscreen_scan_interval(bool fullscreenOnly,bool nativeFullscreen,bool transitioning){
    if(transitioning)return nativeFullscreen?.10:.20;
    return fullscreenOnly?.20:.80;
}
static inline bool tb_session_can_send(TBSessionPhase phase){return phase==TB_SESSION_IDLE||phase==TB_SESSION_INTERACTIVE;}
// Retry slowly after the initial activation window, without permanently
// suppressing recovery after two missed requests or spinning the modal API.
#define TB_PRESENTATION_RETRY_LIMIT 6u
static inline double tb_presentation_retry_delay(unsigned attempts){
    if(attempts==0)return CB_PRESENTATION_FIRST_RETRY_SECONDS;
    return CB_PRESENTATION_RETRY_SECONDS*(1u<<(attempts>4?3:attempts>1?attempts-1:0));
}
static inline bool tb_presentation_retry(bool requested,bool attached,bool busy,double elapsed,unsigned attempts){
    return requested&&!attached&&!busy&&elapsed>=tb_presentation_retry_delay(attempts);
}
// Bound Apple Event retries to 0.5, 1, 2, 4 and 8 seconds.
static inline double tb_bridge_backoff(unsigned int failures){
    return failures?0.5*(1u<<((failures>5?5:failures)-1)):0;
}
static inline bool tb_command_allowed(size_t epoch,size_t currentEpoch,size_t presentation,size_t currentPresentation,bool enabled,bool foreground,bool sameVideo,bool ready){
    return epoch==currentEpoch&&presentation==currentPresentation&&enabled&&foreground&&sameVideo&&ready;
}
// Tested screenshot: compact application region starts at x=16 px and
// clips near x=1370 px at 2x. Budget 676pt leaves a small safety margin.
static inline double tb_panel_budget(bool emptyEscape,bool tray,bool legacy){
    return emptyEscape&&!tray&&!legacy?676.0:600.0;
}
// Expand only after the verified 8pt local Escape inset has been removed.
static inline double tb_panel_expanded_budget(double base,bool compactVerified){
    return compactVerified&&base==676.0?684.0:base;
}
// Gutter between adjacent Touch Bar controls, in points.
#define CB_CONTROL_GAP 8.0
typedef struct { double buttonWidth,timelineX,timelineWidth; } TBPanelLayout;
static inline TBPanelLayout tb_panel_layout(double width){
    width=fmax(0,width);
    double button=fmin(72,fmax(0,width-12)),left=fmin(width,button+CB_CONTROL_GAP);
    return (TBPanelLayout){button,left,fmax(0,width-left)};
}
static inline double tb_axis_left(void){return 3.0;}
// Preserve the button-side inset, but let the timeline reach its trailing edge.
static inline double tb_axis_span(double width){return fmax(1,width-tb_axis_left());}
// Keep the 7pt playhead entirely visible even at the new flush right endpoint.
static inline double tb_playhead_left(double center,double width){return tb_clamp(center-3.5,0,fmax(0,width-7));}
// Each internal gap is centered on the exact time boundary. Both adjacent
// chapters use the same half-gap, reduced if either is very short.
static inline double tb_boundary_half_gap(double before,double after){
    return fmin(1,fmax(0,(fmin(before,after)-0.5)/2));
}
// Shared geometry for heatmap, progress fill and inactive chapter labels.
// prev is the previous chapter's start (a at the first chapter); next is
// the following chapter's end (b at the last chapter).
typedef struct { double left,width; } TBSegment;
static inline TBSegment tb_segment(double x,double span,double duration,double a,double b,double prev,double next){
    if(duration<=0||span<=0)return (TBSegment){x,0};
    double lo=tb_clamp(a/duration,0,1),hi=tb_clamp(b/duration,lo,1);
    double raw=span*(hi-lo);
    double leftGap=a>0?tb_boundary_half_gap(span*(a-prev)/duration,span*(b-a)/duration):0;
    double rightGap=b<duration?tb_boundary_half_gap(span*(b-a)/duration,span*(next-b)/duration):0;
    return (TBSegment){x+span*lo+leftGap,fmax(0,raw-leftGap-rightGap)};
}
static inline double tb_segment_fill(TBSegment seg,double playhead){
    return tb_clamp(playhead-seg.left,0,seg.width);
}
static inline double tb_time(double x,double width,double duration){return tb_clamp((x-tb_axis_left())/tb_axis_span(width),0,1)*duration;}
static inline bool tb_dragged(double origin,double x,bool already){return already||fabs(x-origin)>=5;}
// A stationary long press selects an exact time, just like a drag.
#define TB_LONG_PRESS_SECONDS 0.1765
static inline bool tb_precise_seek(bool dragged,double heldSeconds){return dragged||(isfinite(heldSeconds)&&heldSeconds>=TB_LONG_PRESS_SECONDS);}
static inline double tb_target(double t,bool precise,const double *starts,unsigned long count){if(precise||!count)return t;for(unsigned long i=count;i>0;i--)if(t>=starts[i-1])return starts[i-1];return starts[0];}
// A bounded, continuous display-only resampler for trusted browser input.
// Native direct touch and all media commands bypass this state entirely.
typedef struct {double from,to,at,duration,lastSample;bool valid;} TBScrubBlend;
static inline double tb_scrub_blend_value(TBScrubBlend b,double now){
    if(!b.valid)return 0;
    double u=b.duration>0?tb_clamp((now-b.at)/b.duration,0,1):1;
    if(u<=0)return b.from;
    if(u>=1)return b.to;
    return b.from+(b.to-b.from)*u;
}
static inline bool tb_scrub_blend_active(TBScrubBlend b,double now){
    return b.valid&&b.from!=b.to&&now<b.at+b.duration;
}
static inline void tb_scrub_blend_sample(TBScrubBlend *b,double target,double now){
    if(!isfinite(target)||!isfinite(now)){*b=(TBScrubBlend){0};return;}
    if(!b->valid||now<b->lastSample){
        *b=(TBScrubBlend){.from=target,.to=target,.at=now,.lastSample=now,.valid=true};return;
    }
    double poll=now-b->lastSample;b->lastSample=now;
    if(target==b->to)return; // identical samples must not prolong the movement
    // Repeated polls of one position aren't new motion samples. After a
    // stationary hold, restart promptly instead of blending across the pause.
    double changed=now-b->at;
    double interval=changed>CB_SCRUB_BLEND_MAX_SECONDS&&poll<changed?poll:changed;
    double direction=(target-b->to)*(b->to-b->from);
    // Leave one frame of headroom for an uneven bridge during sustained
    // movement. A first move, reversal or restart should respond immediately.
    if(direction>0&&changed<=CB_SCRUB_BLEND_MAX_SECONDS)
        interval=fmax(interval,2*CB_ANIMATION_FRAME_INTERVAL);
    if(direction<0&&tb_scrub_blend_active(*b,now))interval=CB_SCRUB_BLEND_MIN_SECONDS;
    double rendered=tb_scrub_blend_value(*b,now);
    *b=(TBScrubBlend){.from=rendered,.to=target,.at=now,
        .duration=tb_clamp(interval,CB_SCRUB_BLEND_MIN_SECONDS,CB_SCRUB_BLEND_MAX_SECONDS),
        .lastSample=now,.valid=true};
}
// External seeking must freeze extrapolation until Safari reports the new position.
static inline double tb_display_time(double actual,double duration,double rate,double elapsed,bool paused,bool seeking){
    if(!isfinite(actual)||!isfinite(duration)||duration<=0)return 0;
    double delta=(!paused&&!seeking&&isfinite(rate)&&isfinite(elapsed))?tb_clamp(elapsed,0,1.5)*rate:0;
    return tb_clamp(actual+delta,0,duration);
}
static inline bool tb_seek_confirmed(double actual,double target,double elapsed,double rate,bool paused){double predicted=target+(paused?0:fmax(0,elapsed)*rate);return fabs(actual-target)<=CB_SEEK_CONFIRM_SECONDS||fabs(actual-predicted)<=CB_SEEK_CONFIRM_SECONDS;}
// A deferred intent is never a replay of a possibly executed Apple Event.
static inline bool tb_deferred_intent_valid(double now,double deadline,bool sameContext,bool verified){return isfinite(now)&&now<=deadline&&sameContext&&verified;}
// Place the chapter first, without reserving space for the time label.
typedef enum { TB_TIME_HIDDEN=0, TB_TIME_RIGHT, TB_TIME_LEFT } TBTimeSide;
typedef struct { double titleX,titleWidth,timeX,timeWidth; TBTimeSide side; } TBOverlayLayout;
static inline TBOverlayLayout tb_overlay_layout(double x,double span,double center,double titleWidth,double timeWidth,double gap){
    TBOverlayLayout o={0};
    span=fmax(0,span); gap=fmax(0,gap);
    o.titleWidth=tb_clamp(titleWidth,0,span);
    o.titleX=tb_clamp(center-o.titleWidth/2,x,x+span-o.titleWidth);
    if(timeWidth<=0||timeWidth>span)return o;
    double right=x+span-timeWidth;
    if(o.titleWidth==0||right>=o.titleX+o.titleWidth+gap){o.side=TB_TIME_RIGHT;o.timeX=right;}
    else if(x+timeWidth+gap<=o.titleX){o.side=TB_TIME_LEFT;o.timeX=x;}
    if(o.side!=TB_TIME_HIDDEN)o.timeWidth=timeWidth;
    return o;
}
// Sequential fade: a side change is only committed at zero opacity.
typedef struct { TBTimeSide side,desired; double alpha,last; bool initialized; } TBTimeFade;
static inline void tb_time_fade_reset(TBTimeFade *f){*f=(TBTimeFade){0};}
static inline bool tb_time_fade_step(TBTimeFade *f,TBTimeSide desired,double now){
    if(!f->initialized){*f=(TBTimeFade){desired,desired,desired==TB_TIME_HIDDEN?0:1,now,true};return false;}
    double dt=fmax(0,now-f->last);f->last=now;
    // Time before a new request is not part of its animation.
    if(desired!=f->desired){f->desired=desired;dt=0;}
    if(f->side!=desired){
        f->alpha=cb_fade_alpha_step(f->alpha,dt,false);
        if(f->alpha<=1e-9){f->alpha=0;f->side=desired;}
    }else if(desired!=TB_TIME_HIDDEN){f->alpha=cb_fade_alpha_step(f->alpha,dt,true);}
    else f->alpha=0;
    return f->side!=desired||(f->side!=TB_TIME_HIDDEN&&f->alpha<1);
}
static inline bool tb_time_side_fits(TBOverlayLayout o,TBTimeSide side,double x,double span,double timeWidth,double gap){
    if(side==TB_TIME_HIDDEN||timeWidth<=0||timeWidth>span)return false;
    if(o.titleWidth<=0)return true;
    return side==TB_TIME_RIGHT?x+span-timeWidth>=o.titleX+o.titleWidth+gap:x+timeWidth+gap<=o.titleX;
}
// Rendering follows the fade state, not the preferred (future) placement.
// In particular a collision must never gate an in-progress fade to zero.
static inline bool tb_time_should_draw(TBTimeFade f){
    return f.initialized&&f.side!=TB_TIME_HIDDEN&&f.alpha>0;
}
static inline bool tb_title_can_share_clock(double span,double titleWidth,double timeWidth,double gap){
    return titleWidth<=0||titleWidth+timeWidth+gap<=span;
}
// Keep the full title and place it as close to the playhead as possible while
// the old clock fades. If the two cannot fit, the full title retains priority;
// incoming titles are held at alpha zero by the caller until the clock clears.
static inline TBOverlayLayout tb_overlay_during_fade(TBOverlayLayout o,TBTimeFade f,double x,double span,double timeWidth,double gap){
    if(!tb_time_should_draw(f)||o.titleWidth<=0||!tb_title_can_share_clock(span,o.titleWidth,timeWidth,gap))return o;
    if(f.side==TB_TIME_RIGHT)o.titleX=fmin(o.titleX,x+span-timeWidth-gap-o.titleWidth);
    else if(f.side==TB_TIME_LEFT)o.titleX=fmax(o.titleX,x+timeWidth+gap);
    return o;
}
// Chapter title exchange: two labels share one opacity and switch roles at zero.
typedef struct { long index; unsigned long titleKey; } TBChapterKey;
typedef enum { TB_CHAPTER_STABLE=0, TB_CHAPTER_OUT, TB_CHAPTER_IN } TBChapterPhase;
typedef struct { TBChapterKey shown, other; TBChapterPhase phase; double alpha,last; bool initialized; } TBChapterFade;
static inline bool tb_chapter_equal(TBChapterKey a,TBChapterKey b){return a.index==b.index&&a.titleKey==b.titleKey;}
static inline void tb_chapter_reset(TBChapterFade *f){*f=(TBChapterFade){0};}
static inline bool tb_chapter_step(TBChapterFade *f,TBChapterKey desired,double now){
    if(!f->initialized){*f=(TBChapterFade){desired,desired,TB_CHAPTER_STABLE,1,now,true};return false;}
    double dt=fmax(0,now-f->last);f->last=now;
    // Don't play a queue of old titles after a fast seek. Reverse from the
    // current opacity if we came back, or switch to the latest title at zero.
    if(f->phase==TB_CHAPTER_OUT){
        f->alpha=cb_fade_alpha_step(f->alpha,dt,false);
        if(tb_chapter_equal(f->shown,desired))f->phase=TB_CHAPTER_IN;
        else{
            f->other=desired;
            if(f->alpha<=1e-9){f->other=f->shown;f->shown=desired;f->alpha=0;f->phase=TB_CHAPTER_IN;}
        }
    }else if(f->phase==TB_CHAPTER_IN){
        // No incoming frame has been painted yet. Do not flash a stale
        // title if a second seek arrives while both labels are hidden.
        if(f->alpha==0&&!tb_chapter_equal(f->shown,desired)){
            f->other=f->shown;f->shown=desired;
            return true;
        }
        f->alpha=cb_fade_alpha_step(f->alpha,dt,true);
        if(f->alpha>=1-1e-9){f->alpha=1;f->phase=TB_CHAPTER_STABLE;}
    }
    if(f->phase!=TB_CHAPTER_OUT&&!tb_chapter_equal(f->shown,desired)){
        f->other=desired;f->phase=TB_CHAPTER_OUT;
    }
    return f->phase!=TB_CHAPTER_STABLE;
}
static inline double tb_chapter_bottom_alpha(TBChapterFade f,long index){
    if(!f.initialized)return 1;
    if(index==f.shown.index)return 0;
    if(f.phase!=TB_CHAPTER_STABLE&&index==f.other.index)return f.alpha;
    return 1;
}
#endif
