#ifndef CB_DISPLAY_MODES_H
#define CB_DISPLAY_MODES_H
#include <stdbool.h>
#include <math.h>
#include <stddef.h>
#include "animation.h"
typedef enum { CB_MODE_TIMELINE=0, CB_MODE_WIDE=1, CB_MODE_CAROUSEL=2 } CBDisplayMode;
static inline CBDisplayMode cb_display_mode(long value){return value>=0&&value<=2?(CBDisplayMode)value:CB_MODE_TIMELINE;}
static inline double cb_mode_clamp(double v,double lo,double hi){return fmax(lo,fmin(hi,v));}
typedef struct { double left, opacity, dotsX, dotsAlpha, fadeStart; } CBBottomLabel;
static inline double cb_label_ease(double x){
    x=cb_mode_clamp(x,0,1);
    return x*x*(3-2*x);
}
// Derive the mask from the current segment, so reversing a resize needs no timer.
// Keep the fade inside the actual range, even if only a fraction of a point is missing.
static inline double cb_dots_alpha(double width,double natural,double a,double b){
    double lo=fmin(a,b),hi=fmax(a,b);
    if(natural<=lo)return 0;
    if(natural>hi)return 1;
    double range=hi-lo,fade=fmin(range,fmax(6,range*.3));
    double end=cb_mode_clamp(natural,lo+fade,hi);
    return cb_label_ease((end-width)/fade);
}
static inline CBBottomLabel cb_bottom_label(double width,double natural,double dots){
    double end=fmax(0,width-dots);
    return (CBBottomLabel){fmax(0,(width-natural)*.5),cb_label_ease((width-8)/6),
        end,cb_label_ease((natural-width)/6),fmax(0,end-6)};
}
typedef struct { double titleX,titleWidth,trackX,trackWidth,clockX,clockWidth; } CBWideLayout;
static inline double cb_wide_available(double width,double clockWidth){
    return fmax(0,width-fmin(width,fmax(0,clockWidth))-6);
}
static inline double cb_wide_title_target(double width,double clockWidth,double natural){
    double available=cb_wide_available(width,clockWidth);
    double cap=fmax(0,fmin(available*.55,available-56));
    return cb_mode_clamp(natural,0,cap);
}
static inline CBWideLayout cb_wide_layout(double width,double clockWidth,double titleWidth){
    width=fmax(0,width);clockWidth=cb_mode_clamp(clockWidth,0,width);
    double available=cb_wide_available(width,clockWidth);
    titleWidth=cb_mode_clamp(titleWidth,0,cb_wide_title_target(width,clockWidth,available));
    double gap=titleWidth>0?fmin(6,titleWidth):0;
    return (CBWideLayout){0,titleWidth,titleWidth+gap,fmax(0,available-titleWidth-gap),width-clockWidth,clockWidth};
}
static inline double cb_carousel_offset(double viewport,double length,double ideal){
    viewport=fmax(0,viewport);length=fmax(0,length);
    return length<=viewport?(viewport-length)*.5:cb_mode_clamp(ideal,viewport-length,0);
}
static inline double cb_carousel_center(double viewport,double length,double cardCenter){
    return cb_carousel_offset(viewport,length,viewport*.5-cardCenter);
}
// Touch Bar pans use points and monotonic seconds. Evaluate closed forms from
// release time so skipped frames cannot accumulate error or skip a collision.
typedef struct {
    double sampleTime,sampleX,speed,origin,released;
    bool running,interrupted;
} CBCarouselPan;
static inline double cb_pan_drag(double view,double length,double start,double dx){
    if(length<=view||view<=0)return cb_carousel_offset(view,length,start);
    double bound=cb_carousel_offset(view,length,start),over=start-bound;
    double limit=fmin(84,view*.36);
    // Invert resistance when a finger catches a spring in flight.
    double raw=bound+over*limit/(.55*fmax(.001,limit-fabs(over)))+dx;
    bound=cb_carousel_offset(view,length,raw);
    double pull=raw-bound;
    return bound+.55*pull*limit/(limit+.55*fabs(pull));
}
static inline void cb_pan_sample(CBCarouselPan *p,double x,double now){
    double dt=now-p->sampleTime,dx=x-p->sampleX;
    if(dt<.001||fabs(dx)<.01)return;
    double v=cb_mode_clamp(dx/dt,-3600,3600);
    if(dt>.12||p->speed*v<0)p->speed=0;
    p->speed+=(v-p->speed)*(p->speed==0?1:-expm1(-dt/.028));
    p->sampleTime=now;p->sampleX=x;
}
static inline void cb_pan_release(CBCarouselPan *p,double view,double length,double x,double now){
    double age=fmax(0,now-p->sampleTime);
    p->speed*=cb_mode_clamp((.09-age)/.06,0,1);
    if(fabs(p->speed)<45)p->speed=0;
    p->released=now;p->origin=x;
    p->running=length>view&&view>0&&(p->speed!=0||x!=cb_carousel_offset(view,length,x));
}
static inline double cb_pan_value(CBCarouselPan *p,double view,double length,double now){
    double x=p->origin,v=p->speed,t=fmax(0,now-p->released);
    double edge=cb_carousel_offset(view,length,x);
    if(!p->running||length<=view||view<=0){p->running=false;return edge;}
    const double drag=4.6,omega=21;
    if(x==edge){
        edge=v>0?0:view-length;
        double ratio=(edge-x)*drag/v;
        double hit=ratio<1?-log1p(-ratio)/drag:INFINITY;
        double stop=log(fabs(v)/3)/drag;
        if(t<hit||stop<hit){
            if(t>=stop){p->running=false;t=stop;}
            return x-v*expm1(-drag*t)/drag;
        }
        t-=hit;x=edge;v*=1-ratio;
    }
    // Critical damping returns to the edge once, without oscillating.
    double d=x-edge;
    if(d*v<0)v=copysign(fmin(fabs(v),omega*fabs(d)),v);
    double cap=fmin(84,view*.36);
    v=cb_mode_clamp(v,-omega*fmax(0,cap-fabs(d)),omega*fmax(0,cap-fabs(d)));
    double delta=(d+(v+omega*d)*t)*exp(-omega*t);
    if(t>.06&&fabs(delta)<.08){p->running=false;return edge;}
    return edge+delta;
}
// The rendered offset determines only the binary target. Opacity is
// integrated in time using the same global fade policy as other UI modes.
typedef struct {double alpha,last;bool target,valid;} CBEdgeFade;
typedef struct {CBEdgeFade left,right;} CBCarouselEdgeState;
typedef struct {double width,leftAlpha,rightAlpha;} CBCarouselEdges;
static inline double cb_edge_fade_step(CBEdgeFade *f,bool target,double now){
    if(!f->valid||!isfinite(now)||now<f->last){
        *f=(CBEdgeFade){.alpha=target?1:0,.last=now,.target=target,.valid=isfinite(now)};
        return f->alpha;
    }
    // Integrate the previous target until this observed boundary crossing.
    // Retarget at the current alpha, without jumps or restarting at 0/1.
    f->alpha=cb_fade_alpha_step(f->alpha,now-f->last,f->target);
    if(f->alpha<=1e-9)f->alpha=0;
    if(f->alpha>=1-1e-9)f->alpha=1;
    f->last=now;f->target=target;
    return f->alpha;
}
static inline bool cb_edge_fade_active(CBEdgeFade f){
    return f.valid&&f.alpha!=(f.target?1.0:0.0);
}
static inline bool cb_carousel_edges_active(CBCarouselEdgeState s){
    return cb_edge_fade_active(s.left)||cb_edge_fade_active(s.right);
}
static inline CBCarouselEdges cb_carousel_edges(CBCarouselEdgeState *s,double viewport,double length,double offset,double now){
    if(viewport<=0||length<=viewport){
        // All cards fit: neither edge hides content.
        *s=(CBCarouselEdgeState){0};
        return (CBCarouselEdges){0,0,0};
    }
    double width=fmin(18,viewport*.25);
    double left=cb_edge_fade_step(&s->left,offset<0,now);
    double right=cb_edge_fade_step(&s->right,offset>viewport-length,now);
    return (CBCarouselEdges){width,left,right};
}
typedef struct { double from,to,start,duration; bool valid; } CBModeMotion;
static inline double cb_motion_value(CBModeMotion m,double now){
    if(!m.valid)return 0;
    double u=m.duration>0?cb_mode_clamp((now-m.start)/m.duration,0,1):1;
    // Land exactly at the endpoints, including fractional-point geometry.
    if(u<=0)return m.from;
    if(u>=1)return m.to;
    double ease=u*u*(3-2*u);
    return m.from+(m.to-m.from)*ease;
}
static inline bool cb_motion_active(CBModeMotion m,double now){
    return m.valid&&fabs(m.to-m.from)>.01&&now<m.start+m.duration;
}
// Label fades at the endpoints do not move the track.
static inline bool cb_track_moving(bool resizing,double fraction,bool dragging,CBModeMotion title,double now){
    if(dragging)return false;
    if(resizing&&fraction<1)return fraction>0;
    return cb_motion_active(title,now);
}
static inline void cb_motion_target(CBModeMotion *m,double target,double now,double duration,bool instant){
    if(!m->valid||instant){*m=(CBModeMotion){target,target,now,0,true};return;}
    if(fabs(m->to-target)<=.01)return;
    double value=cb_motion_value(*m,now);
    *m=(CBModeMotion){value,target,now,duration,true};
}
// Reserve a small glimpse of each adjacent card, including the 5pt gap.
// The expanded scrub card deliberately still uses the full viewport.
#define CB_CAROUSEL_PEEK 28.0
static inline double cb_carousel_card_width(double viewport,double natural){
    viewport=fmax(0,viewport);
    double reserve=fmin(CB_CAROUSEL_PEEK,viewport*.12);
    return fmin(viewport-2*reserve,fmax(42,natural+16));
}
// Reveal the title in reading order at a constant point velocity.
// Hold the first and last positions, then jump directly back to the start.

typedef struct {double offset,last,holdUntil;bool atEnd,valid;} CBMarquee;
static inline double cb_marquee_step(CBMarquee *m,double natural,double width,double now){
    double overflow=fmax(0,natural-width);
    if(width<=0||overflow<=.5||!isfinite(now)){*m=(CBMarquee){0};return 0;}
    if(!m->valid||now<m->last||(now-m->last>.5&&m->last>=m->holdUntil&&!m->atEnd)){
        *m=(CBMarquee){.last=now,.holdUntil=now+CB_MARQUEE_DWELL,.valid=true};return 0;
    }
    double dt=fmax(0,now-fmax(m->last,m->holdUntil));
    m->last=now;m->offset=cb_mode_clamp(m->offset,0,overflow);
    if(m->atEnd){
        // A changing viewport can uncover more text during the end dwell.
        if(m->offset<overflow-1e-8){m->atEnd=false;m->holdUntil=now;return m->offset;}
        if(now+1e-8<m->holdUntil)return m->offset;
        m->offset=0;m->atEnd=false;m->holdUntil=now+CB_MARQUEE_DWELL;
        return 0;
    }
    if(dt<=0)return m->offset;
    m->offset=cb_mode_clamp(m->offset+CB_MARQUEE_SPEED*dt,0,overflow);
    if(m->offset>=overflow-1e-8){
        m->offset=overflow;m->atEnd=true;m->holdUntil=now+CB_MARQUEE_DWELL;
    }
    return m->offset;
}
// x is the signed origin of the text, the inverse of the marquee offset.
typedef struct {
    CBCarouselPan pan;
    CBMarquee saved;
    double anchor,pausedAt;
    double x,origin,finger,view,length,returnAt;
    bool manual,tracking,reduced;
} CBTitleScroll;
static inline bool cb_title_begin(CBTitleScroll *s,double view,double length,double finger,double now,bool reduced){
    if(s->tracking||view<=0||length<=view+.5||finger<0||finger>=view||!isfinite(finger))return false;
    double x=s->x;
    double anchor=cb_carousel_offset(view,length,x);
    CBMarquee saved=s->saved;
    if(s->manual||!saved.valid){
        saved=(CBMarquee){.valid=true,.offset=-anchor,.last=now,.holdUntil=now};
    }
    *s=(CBTitleScroll){.anchor=anchor,.saved=saved,.pausedAt=now,.x=x,.origin=x,.finger=finger,.view=view,.length=length,
        .manual=true,.tracking=true,.reduced=reduced,.pan={.sampleTime=now,.sampleX=x}};
    return true;
}
static inline void cb_title_move(CBTitleScroll *s,double finger,double now){
    if(!s->tracking||!isfinite(finger))return;
    double dx=finger-s->finger;
    s->x=s->reduced?cb_carousel_offset(s->view,s->length,s->origin+dx):
        cb_pan_drag(s->view,s->length,s->origin,dx);
    cb_pan_sample(&s->pan,s->x,now);
}
static inline void cb_title_end(CBTitleScroll *s,double now){
    if(!s->tracking)return;
    s->tracking=false;
    if(!s->reduced)cb_pan_release(&s->pan,s->view,s->length,s->x,now);
    if(!s->pan.running){s->origin=s->x;s->returnAt=now+CB_CAROUSEL_BROWSE_SECONDS;}
}
static inline void cb_title_step(CBTitleScroll *s,double now){
    if(!s->manual||s->tracking)return;
    if(s->pan.running){
        s->x=cb_pan_value(&s->pan,s->view,s->length,now);
        if(s->pan.running)return;
        s->origin=s->x;s->returnAt=now+CB_CAROUSEL_BROWSE_SECONDS;
    }
    if(now<s->returnAt)return;
    s->anchor=cb_carousel_offset(s->view,s->length,s->anchor);
    CBModeMotion home={s->origin,s->anchor,s->returnAt,CB_CAROUSEL_SLIDE_SECONDS,true};
    if(s->reduced||!cb_motion_active(home,now)){
        CBMarquee resume=s->saved;
        resume.offset=-s->anchor;
        resume.last=now;
        resume.holdUntil=now+fmax(0,resume.holdUntil-s->pausedAt);
        *s=(CBTitleScroll){.x=s->anchor,.saved=resume};
        return;
    }
    s->x=cb_motion_value(home,now);
}
// Wide has a single title snapshot, unlike the timeline's paired labels.
// Return true only when the caller should replace the snapshot.
typedef enum {CB_WIDE_STABLE=0,CB_WIDE_OUT,CB_WIDE_IN} CBWideFadePhase;
typedef struct {double alpha,last;CBWideFadePhase phase;bool valid;} CBWideFade;
static inline bool cb_wide_fade_step(CBWideFade *f,bool same,double now){
    if(!f->valid){*f=(CBWideFade){.alpha=1,.last=now,.valid=true};return true;}
    double dt=fmax(0,now-f->last);f->last=now;
    if(f->phase==CB_WIDE_OUT){
        f->alpha=cb_fade_alpha_step(f->alpha,dt,false);
        if(same){f->phase=CB_WIDE_IN;return false;}
        if(f->alpha<=1e-9){f->alpha=0;f->phase=CB_WIDE_IN;return true;}
        return false;
    }
    if(f->phase==CB_WIDE_IN){
        f->alpha=cb_fade_alpha_step(f->alpha,dt,true);
        if(f->alpha>=1-1e-9){f->alpha=1;f->phase=CB_WIDE_STABLE;}
    }
    if(!same)f->phase=CB_WIDE_OUT;
    return false;
}
static inline bool cb_wide_fade_active(CBWideFade f){return f.valid&&f.phase!=CB_WIDE_STABLE;}
typedef struct {double left,width;} CBCardGeometry;
// Progress lives in strip coordinates, not media seconds. Chapters with
// different durations still have a continuous spatial fill boundary.
typedef struct {
    CBModeMotion correction;
    double rendered;
    long chapter;
    bool valid;
} CBCarouselFill;
static inline double cb_carousel_fill_progress(CBCardGeometry card,double edge){
    return card.width>0?cb_mode_clamp((edge-card.left)/card.width,0,1):0;
}
static inline double cb_carousel_fill_step(CBCarouselFill *f,double target,long chapter,double now,bool instant){
    if(!f->valid||instant){
        *f=(CBCarouselFill){.rendered=target,.chapter=chapter,.valid=true};
        return target;
    }
    if(f->chapter!=chapter){
        // Retarget from the last painted edge even when the previous slide
        // was interrupted. The correction decays on the same easing curve
        // as the carousel; live playback can advance the true target.
        f->correction=(CBModeMotion){f->rendered-target,0,now,CB_CAROUSEL_SLIDE_SECONDS,true};
        f->chapter=chapter;
    }
    f->rendered=target+cb_motion_value(f->correction,now);
    return f->rendered;
}
static inline bool cb_carousel_fill_active(CBCarouselFill f,double now){
    return f.valid&&cb_motion_active(f.correction,now);
}
static inline long cb_card_at(const CBCardGeometry *cards,size_t n,double position){
    for(size_t i=0;i<n;i++)if(position>=cards[i].left&&position<cards[i].left+cards[i].width)return (long)i;
    return -1;
}
// A held card maps the entire viewport to its chapter interval, independently
// of the animated rectangle. Keep the endpoints stable during the gesture.
// Non-final chapters are half-open [start,end). Leave a small media-clock
// margin rather than relying on one floating-point ULP surviving WebKit.
// Scale the margin down for very short chapters.
static inline double cb_chapter_seek_limit(double start,double end,bool hasNext){
    if(end<=start||!hasNext)return end;
    return fmax(start,fmin(nextafter(end,start),end-fmin(.05,(end-start)*.01)));
}
static inline double cb_chapter_seek(double x,double viewport,double start,double end,bool hasNext){
    if(!isfinite(x)||viewport<=0||end<=start)return start;
    double target=start+(end-start)*cb_mode_clamp(x/viewport,0,1);
    return fmin(target,cb_chapter_seek_limit(start,end,hasNext));
}
static inline double cb_card_progress(double time,double start,double end){
    return end>start?cb_mode_clamp((time-start)/(end-start),0,1):0;
}
#endif
