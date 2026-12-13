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
#endif
