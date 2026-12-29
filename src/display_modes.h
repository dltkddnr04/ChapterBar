#ifndef CB_DISPLAY_MODES_H
#define CB_DISPLAY_MODES_H
#include <stdbool.h>
#include <math.h>
#include <stddef.h>
#include "interaction.h"
typedef enum { CB_MODE_TIMELINE=0, CB_MODE_WIDE=1, CB_MODE_CAROUSEL=2 } CBDisplayMode;
static inline CBDisplayMode cb_display_mode(long value){return value>=0&&value<=2?(CBDisplayMode)value:CB_MODE_TIMELINE;}
static inline double cb_mode_clamp(double v,double lo,double hi){return fmax(lo,fmin(hi,v));}
typedef struct { double left, opacity, dotsX, dotsAlpha, fadeStart; } CBBottomLabel;
static inline double cb_label_ease(double x){
    x=cb_mode_clamp(x,0,1);
    return x*x*(3-2*x);
}
// The track keeps moving. Give the two label groups one clear frame
// between them, in either direction, without a stationary middle phase.
static inline double cb_mode_label_alpha(double phase){
    double side=.5*(1-CB_ANIMATION_FRAME_INTERVAL/CB_WIDE_RESIZE_SECONDS);
    return cb_label_ease((phase-(1-side))/side);
}
// In the original 30 pt layout, the 7 pt thumb spans y=10...17. Label ink
// starts at y=1 and the heatmap ends at y=29. Keep that one-point inset at
// both edges when a heatmap can use the space vacated by the labels.
enum { CB_TRACK_HEIGHT=30, CB_HEAT_HEIGHT=11, CB_HEAT_EXPANSION=9 };
static inline double cb_track_lift(bool labels,bool heat,double wideLabelAlpha){
    if(heat)return labels?0:-CB_HEAT_EXPANSION;
    if(!labels)return CB_TRACK_HEIGHT*.5-13.5;
    // Timeline keeps its upper text. Use the free space only as the Wide
    // labels fade in, after Timeline's header has fully disappeared.
    return (CB_TRACK_HEIGHT*.5-(1+17)*.5)*wideLabelAlpha;
}
typedef struct { double lift,heatHeight; } CBTrackLayout;
static inline CBTrackLayout cb_track_layout(double lift,double height,double scale){
    double inset=(height-CB_TRACK_HEIGHT)*.5;
    double y=lift+inset,top=CB_HEAT_HEIGHT+inset;
    if(scale>0){y=round(y*scale)/scale;top=round(top*scale)/scale;}
    return (CBTrackLayout){y,cb_mode_clamp(top-y,1,CB_HEAT_HEIGHT+CB_HEAT_EXPANSION)};
}
// Wide and Carousel share a clock. A third request can change the clock's
// destination in mid-fade. Bring both levels to zero together without
// dropping the clock or restarting the content at full opacity.
typedef struct { double body,clock; } CBModeFade;
static inline bool cb_mode_fade_step(CBModeFade *f,bool outgoing,bool shared,double elapsed){
    double step=fmax(0,elapsed)/CB_SWAP_FADE_SECONDS;
    if(!outgoing){
        f->body=fmin(1,f->body+step);
        f->clock=fmin(1,f->clock+step);
        if(f->body<1-1e-8)return false;
        f->body=f->clock=1;
        return true;
    }
    if(shared){
        f->body=f->body>step+1e-8?f->body-step:0;
        f->clock=fmin(1,f->clock+step);
    }else{
        double ratio=f->clock>step+1e-8?1-step/f->clock:0;
        f->body*=ratio;f->clock*=ratio;
    }
    return f->body==0&&(shared||f->clock==0);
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
// The clock host always accommodates the sign's transition. Only the
// occupied portion of that host takes space away from the adjacent control.
typedef struct { double host,elapsed,remaining; } CBClockWidths;
static inline double cb_content_width(double width,double clockWidth){
    return fmax(0,width-fmin(width,fmax(0,clockWidth))-CB_CONTROL_GAP);
}
static inline double cb_wide_title_gap(void){return CB_CONTROL_GAP-tb_axis_left();}
static inline double cb_wide_title_target(double width,double clockWidth,double natural){
    double available=cb_content_width(width,clockWidth);
    double cap=fmax(0,fmin(available*.55,available-50-cb_wide_title_gap()));
    return cb_mode_clamp(natural,0,cap);
}
static inline CBWideLayout cb_wide_layout(double width,double clockWidth,double titleWidth){
    width=fmax(0,width);clockWidth=cb_mode_clamp(clockWidth,0,width);
    double available=cb_content_width(width,clockWidth);
    titleWidth=cb_mode_clamp(titleWidth,0,cb_wide_title_target(width,clockWidth,available));
    double gap=fmin(cb_wide_title_gap(),titleWidth);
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
static inline double cb_pan_limit(double view){return fmin(64,view*.34);}
static inline double cb_pan_drag(double view,double length,double start,double dx){
    if(length<=view||view<=0)return cb_carousel_offset(view,length,start);
    double bound=cb_carousel_offset(view,length,start),over=start-bound;
    double limit=cb_pan_limit(view);
    // Invert resistance when a finger catches a spring in flight.
    double raw=bound+over*limit/fmax(.001,limit-fabs(over))+dx;
    bound=cb_carousel_offset(view,length,raw);
    double pull=raw-bound;
    // The slope is one at the boundary, then falls as the pull increases.
    return bound+pull*limit/(limit+fabs(pull));
}
static inline void cb_pan_sample(CBCarouselPan *p,double x,double now){
    double dt=now-p->sampleTime,dx=x-p->sampleX;
    if(!isfinite(dt)||!isfinite(dx)||dt<.001)return;
    if(fabs(dx)<.01){
        if(dt>=.09){p->speed=0;p->sampleTime=now;p->sampleX=x;}
        return;
    }
    // A sub-point wobble on lift must not turn a fast flick around. Leave
    // the sample in place so even a slow, deliberate reversal accumulates.
    if(p->speed*dx<0&&fabs(dx)<1&&dt<.04)return;
    double v=cb_mode_clamp(dx/dt,-3600,3600);
    if(dt>.12||p->speed*v<0)p->speed=0;
    p->speed+=(v-p->speed)*(p->speed==0?1:-expm1(-dt/.028));
    p->sampleTime=now;p->sampleX=x;
}
static inline void cb_pan_release(CBCarouselPan *p,double view,double length,double x,double now){
    double age=fmax(0,now-p->sampleTime);
    p->speed*=cb_label_ease((.09-age)/.06);
    if(fabs(p->speed)<18)p->speed=0;
    p->released=now;p->origin=x;
    p->running=length>view&&view>0&&(p->speed!=0||x!=cb_carousel_offset(view,length,x));
}
static inline double cb_pan_stop(CBCarouselPan *p,double x){
    p->running=false;p->origin=x;
    return x;
}
// Critically damped return. Compress only the outward excursion, not
// the impact velocity. This preserves the first derivative at contact.
static inline double cb_pan_spring(CBCarouselPan *p,double view,double edge,double d,double v,double t){
    const double omega=CB_PAN_SPRING_OMEGA;
    double decay=exp(-omega*t),extra=v*t*decay;
    if(v*d>=0){
        double room=cb_pan_limit(view)-fabs(d);
        extra=room>0?extra*room/hypot(room,extra):0;
    }
    double delta=d*(1+omega*t)*decay+extra;
    if(t>.06&&fabs(delta)<.08&&fabs((v+omega*d)*decay)<1)return cb_pan_stop(p,edge);
    return edge+delta;
}
static inline double cb_pan_value(CBCarouselPan *p,double view,double length,double now){
    double x=p->origin,v=p->speed,t=fmax(0,now-p->released);
    double edge=cb_carousel_offset(view,length,x);
    if(!p->running||length<=view||view<=0)return cb_pan_stop(p,edge);
    if(x!=edge){
        // A deliberate flick back into the strip can cross the spring's
        // equilibrium. Carry its residual speed into free scrolling.
        double d=x-edge,coefficient=v+CB_PAN_SPRING_OMEGA*d;
        double crossing=d*coefficient<0?-d/coefficient:INFINITY;
        if(t<crossing)return cb_pan_spring(p,view,edge,d,v,t);
        v=coefficient*exp(-CB_PAN_SPRING_OMEGA*crossing);
        t-=crossing;x=edge;
    }
    if(fabs(v)<1)return cb_pan_stop(p,x);
    // v(t) = v0 (1 - t/T)^3. Both velocity and acceleration reach zero
    // at a finite time. Short swipes settle sooner than long flings.
    double duration=CB_PAN_MAX_DURATION*fabs(v)/(fabs(v)+60);
    double distance=v*duration*.25;
    edge=v>0?0:view-length;
    double fraction=(edge-x)/distance;
    if(fraction<1){
        double u=sqrt(sqrt(1-fraction)),hit=duration*(1-u);
        if(t>=hit)return cb_pan_spring(p,view,edge,0,v*u*u*u,t-hit);
    }
    if(t>=duration)return cb_pan_stop(p,x+distance);
    double u=1-t/duration;
    return x+distance*(1-u*u*u*u);
}
// A trackpad supplies its own inertial deltas. Take ownership only once
// that stream hits an edge, and ignore its remaining outward momentum.
typedef enum {CB_WHEEL_UNDECIDED,CB_WHEEL_X,CB_WHEEL_Y} CBWheelAxis;
typedef struct {bool tracking,absorbed; double last; CBWheelAxis axis;} CBScrollWheel;
static inline double cb_wheel_delta(CBScrollWheel *wheel,double x,double y,bool begin){
    if(!isfinite(x)||!isfinite(y))return 0;
    // Keep the chosen axis through momentum. Near a diagonal, picking the
    // largest component on every event can alternate the sign of the delta.
    if(begin)wheel->axis=CB_WHEEL_UNDECIDED;
    if(wheel->axis==CB_WHEEL_UNDECIDED&&(x!=0||y!=0))
        wheel->axis=fabs(x)>fabs(y)?CB_WHEEL_X:CB_WHEEL_Y;
    return wheel->axis==CB_WHEEL_X?x:y;
}
static inline double cb_wheel_step(CBScrollWheel *wheel,CBCarouselPan *pan,double view,double length,
                                   double x,double delta,double now,bool contact,bool momentum,bool reduced){
    if(!isfinite(delta)||!isfinite(now)||(momentum&&wheel->absorbed))return x;
    double dt=now-wheel->last;
    wheel->tracking=contact;wheel->last=now;wheel->absorbed=false;
    *pan=(CBCarouselPan){0};
    if(reduced||view<=0||length<=view)return cb_carousel_offset(view,length,x+delta);
    double next=cb_pan_drag(view,length,x,delta);
    double edge=cb_carousel_offset(view,length,next);
    if(!contact&&next!=edge){
        // No second fling in the interior. At impact give only the spring
        // the velocity of the incoming system momentum, in points/second.
        if(momentum&&dt>0&&dt<.1&&(next-edge)*delta>0)
            pan->speed=cb_mode_clamp(delta/fmax(1./240,dt),-3600,3600);
        pan->sampleTime=now;
        cb_pan_release(pan,view,length,next,now);
        wheel->absorbed=true;
    }
    return next;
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
// Normalized initial tangent of a cubic Hermite curve. A fresh move uses
// smoothstep. An interrupted move can inherit speed without overshooting.
typedef struct { double from,to,start,duration; bool valid; double slope; } CBModeMotion;
static inline double cb_motion_value(CBModeMotion m,double now){
    if(!m.valid)return 0;
    double u=m.duration>0?cb_mode_clamp((now-m.start)/m.duration,0,1):1;
    // Land exactly at the endpoints, including fractional-point geometry.
    if(u<=0)return m.from;
    if(u>=1)return m.to;
    double ease=u*u*(3-2*u)+m.slope*u*(1-u)*(1-u);
    return m.from+(m.to-m.from)*ease;
}
static inline double cb_motion_velocity(CBModeMotion m,double now){
    if(!m.valid||m.duration<=0||now<m.start||now>=m.start+m.duration)return 0;
    double u=(now-m.start)/m.duration;
    return (m.to-m.from)*(1-u)*(6*u+m.slope*(1-3*u))/m.duration;
}
static inline CBModeMotion cb_motion_between(double a,double b,double now,double duration,double velocity){
    double slope=a==b?0:cb_mode_clamp(velocity*duration/(b-a),0,3);
    return (CBModeMotion){a,b,now,duration,true,slope};
}
static inline bool cb_motion_active(CBModeMotion m,double now){
    return m.valid&&fabs(m.to-m.from)>.01&&now<m.start+m.duration;
}
static inline bool cb_track_moving(bool resizing,double fraction,bool dragging,CBModeMotion title,double now){
    if(dragging)return false;
    if(resizing&&fraction<1)return fraction>0;
    return cb_motion_active(title,now);
}
static inline void cb_motion_target(CBModeMotion *m,double target,double now,double duration,bool instant){
    if(!m->valid||instant){*m=(CBModeMotion){target,target,now,0,true,0};return;}
    if(fabs(m->to-target)<=.01)return;
    double value=cb_motion_value(*m,now);
    *m=cb_motion_between(value,target,now,duration,cb_motion_velocity(*m,now));
}
// The leading title and trailing clock own independent edges. Retarget
// from the current presentation, or keep the last drawn edge under a finger.
static inline double cb_clock_width_step(CBModeMotion *m,double displayed,double goal,double now,
                                         bool hold,bool snap){
    if(hold&&m->valid){
        if(m->duration>0)cb_motion_target(m,displayed,now,0,true);
        return displayed;
    }
    // A touch can arrive within a fraction of a pixel of the endpoint.
    // Don't let the general motion tolerance leave the edge stranded.
    if(m->valid&&goal!=m->to&&fabs(goal-m->to)<=.01)snap=true;
    double duration=m->valid&&goal<m->to?CB_CLOCK_RELEASE_SECONDS:CB_CLOCK_RESIZE_SECONDS;
    cb_motion_target(m,goal,now,duration,snap);
    return cb_motion_value(*m,now);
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
// Hold both endpoints, then reset to the beginning only at zero opacity.
typedef struct {double offset,last,holdUntil,phase;bool atEnd,valid;} CBMarquee;
static inline double cb_marquee_alpha(CBMarquee m){
    return m.atEnd?cb_label_ease(fabs(m.phase)):1;
}
static inline double cb_marquee_step(CBMarquee *m,double natural,double width,double now){
    double overflow=fmax(0,natural-width);
    if(width<=0||overflow<=.5||!isfinite(now)){*m=(CBMarquee){0};return 0;}
    if(!m->valid||now<m->last){
        *m=(CBMarquee){.last=now,.holdUntil=now+CB_MARQUEE_DWELL,.valid=true};return 0;
    }
    double dt=fmax(0,now-fmax(m->last,m->holdUntil));
    m->last=now;m->offset=cb_mode_clamp(m->offset,0,overflow);
    if(m->atEnd){
        // A changing viewport can uncover more text during the end dwell.
        if(m->phase==-1&&m->offset<overflow-1e-8){m->atEnd=false;m->holdUntil=now;return m->offset;}
        m->phase=cb_swap_step(m->phase,dt,CB_SWAP_FADE_SECONDS);
        if(m->phase<0)return m->offset;
        m->offset=0;
        if(m->phase<1)return 0;
        m->atEnd=false;m->holdUntil=now+CB_MARQUEE_DWELL;
        return 0;
    }
    // A suspended display should resume where the reader left off.
    if(dt<=0||dt>.5)return m->offset;
    m->offset=cb_mode_clamp(m->offset+CB_MARQUEE_SPEED*dt,0,overflow);
    if(m->offset>=overflow-1e-8){
        m->offset=overflow;m->atEnd=true;m->phase=-1;m->holdUntil=now+CB_MARQUEE_DWELL;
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
static inline void cb_title_reduce_motion(CBTitleScroll *s,double now){
    if(!s->manual||s->reduced)return;
    s->reduced=true;
    s->x=cb_carousel_offset(s->view,s->length,s->x);
    if(s->pan.running){
        s->pan=(CBCarouselPan){0};s->origin=s->x;
        s->returnAt=now+CB_CAROUSEL_BROWSE_SECONDS;
    }
}
static inline bool cb_title_begin(CBTitleScroll *s,double view,double length,double finger,double now,bool reduced){
    if(s->tracking||view<=0||length<=view+.5||finger<0||finger>=view||!isfinite(finger))return false;
    double x=s->x;
    double anchor=cb_carousel_offset(view,length,x);
    CBMarquee saved=s->saved;
    if(s->manual||!saved.valid||cb_marquee_alpha(saved)<1){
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
    CBModeMotion home={s->origin,s->anchor,s->returnAt,CB_CAROUSEL_SLIDE_SECONDS,true,0};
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
        // A new seek at the clear frame supersedes a still-invisible title.
        if(!same&&f->alpha==0)return true;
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
        f->correction=cb_motion_between(f->rendered-target,0,now,CB_CAROUSEL_SLIDE_SECONDS,
                                        cb_motion_velocity(f->correction,now));
        f->chapter=chapter;
    }
    f->rendered=target+cb_motion_value(f->correction,now);
    return f->rendered;
}
static inline bool cb_carousel_fill_active(CBCarouselFill f,double now){
    return f.valid&&cb_motion_active(f.correction,now);
}
// Cards are ordered and non-overlapping. Skip the invisible prefix for
// drawing and use the same half-open edges when hit testing between cards.
static inline size_t cb_first_card_after(const CBCardGeometry *cards,size_t n,double position){
    size_t lo=0,hi=n;
    while(lo<hi){
        size_t mid=lo+(hi-lo)/2;
        if(cards[mid].left+cards[mid].width<=position)lo=mid+1;
        else hi=mid;
    }
    return lo;
}
// A changed clock can resize capped cards anywhere in the strip. Follow
// the same point in the same card (or gap), even after a long prefix.
static inline double cb_card_reflow(const CBCardGeometry *before,const CBCardGeometry *after,size_t n,double x){
    if(!n||before==after)return x;
    size_t i=cb_first_card_after(before,n,x);
    if(i==n)return after[n-1].left+after[n-1].width;
    double delta=x-before[i].left;
    if(delta>0&&before[i].width>0)delta*=after[i].width/before[i].width;
    return after[i].left+delta;
}
static inline long cb_card_at(const CBCardGeometry *cards,size_t n,double position){
    size_t i=cb_first_card_after(cards,n,position);
    return i<n&&position>=cards[i].left?(long)i:-1;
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
