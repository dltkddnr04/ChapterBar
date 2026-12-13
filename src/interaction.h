#ifndef TB_INTERACTION_H
#define TB_INTERACTION_H
#include <math.h>
#include <stdbool.h>
static inline double tb_clamp(double x,double low,double high){return fmax(low,fmin(high,x));}
static inline double tb_axis_left(void){return 3.0;}
static inline double tb_axis_span(double width){return fmax(1,width-7.0);}
static inline double tb_time(double x,double width,double duration){return tb_clamp((x-tb_axis_left())/tb_axis_span(width),0,1)*duration;}
static inline bool tb_dragged(double origin,double x,bool already){return already||fabs(x-origin)>=5;}
static inline double tb_target(double t,bool dragged,const double *starts,unsigned long count){if(dragged||!count)return t;for(unsigned long i=count;i>0;i--)if(t>=starts[i-1])return starts[i-1];return starts[0];}
static inline bool tb_seek_confirmed(double actual,double target,double elapsed,double rate,bool paused){double predicted=target+(paused?0:fmax(0,elapsed)*rate);return fabs(actual-target)<=0.8||fabs(actual-predicted)<=0.8;}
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
#define TB_TIME_FADE_OUT 0.150
#define TB_TIME_FADE_IN 0.180
#define TB_TIME_PREFLIGHT 0.180
#define TB_TIME_WARMUP 0.45
typedef struct { TBTimeSide side,desired; double alpha,last; bool initialized; } TBTimeFade;
static inline void tb_time_fade_reset(TBTimeFade *f){*f=(TBTimeFade){0};}
static inline bool tb_time_fade_step(TBTimeFade *f,TBTimeSide desired,double now){
    if(!f->initialized){*f=(TBTimeFade){desired,desired,desired==TB_TIME_HIDDEN?0:1,now,true};return false;}
    double dt=fmax(0,now-f->last);f->last=now;
    // Time before a new request is not part of its animation.
    if(desired!=f->desired){f->desired=desired;dt=0;}
    if(f->side!=desired){
        f->alpha=fmax(0,f->alpha-dt/TB_TIME_FADE_OUT);
        if(f->alpha<=1e-9){f->alpha=0;f->side=desired;}
    }else if(desired!=TB_TIME_HIDDEN){f->alpha=fmin(1,f->alpha+dt/TB_TIME_FADE_IN);}
    else f->alpha=0;
    return f->side!=desired||(f->side!=TB_TIME_HIDDEN&&f->alpha<1);
}
static inline bool tb_time_side_fits(TBOverlayLayout o,TBTimeSide side,double x,double span,double timeWidth,double gap){
    if(side==TB_TIME_HIDDEN||timeWidth<=0||timeWidth>span)return false;
    if(o.titleWidth<=0)return true;
    return side==TB_TIME_RIGHT?x+span-timeWidth>=o.titleX+o.titleWidth+gap:x+timeWidth+gap<=o.titleX;
}
#endif
