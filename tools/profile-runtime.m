// Deterministic Safari boundary. The production run loop, command queue, decoding,
// validation, timers, Timeline and SwiftUI still run. No user documents or settings.
#import "app_controller.h"
#import "safari_transport.h"
#import <QuartzCore/QuartzCore.h>
#import <libproc.h>
#import <mach/mach.h>
#import <sys/resource.h>
#import <unistd.h>

static BOOL foreground, empty, paused, browser;
static double origin, duration, delay;
static NSInteger chapterCount;
static NSString *chapterJSON;
static _Atomic(NSUInteger) polls, commands, bytes;
#define LIMIT 16384
static double pollTimes[LIMIT],commandTimes[LIMIT],drawTimes[LIMIT],drawCosts[LIMIT],acceptCosts[LIMIT];
// Main thread only. Age of the newest input selected for a preview or draw,
// excluding bridge latency and the display's own presentation delay.
static double inputAt,previewAge[LIMIT],drawAge[LIMIT];
static NSUInteger inputCount,previewSamples,drawSamples;
static NSUInteger draws,statics,accepts,ticks,buttons,layouts,readings,updaterTicks;
static double layoutMS,drawMS,acceptMS;
NSString *const cbRouteMiss=@"miss", *const fullscreenPredicate=@"false";
TBSafariContext CBCurrentSafariContext(void){return foreground?TB_SAFARI_FOREGROUND:TB_SAFARI_NONE;}
BOOL CBVerifySafariIdle(TBSafariContext c){abort();}
void CBResetSafariDiscoveryThrottle(void){}
static NSString *heatJSON=@"\"heatToken\":\"\"",*firstHeat;
static void prepareRaster(void) {
    const NSInteger width=2400,height=100;
    NSBitmapImageRep *r=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:width pixelsHigh:height
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:width*4 bitsPerPixel:32];
    if(!r)abort();
    // Deterministic transparent PNG at the reader's maximum supported size.
    for(NSInteger x=0;x<width;x++){
        int amplitude=(int)(48+23*sin(x*.021)+17*cos(x*.076)+8*sin(x*.333));
        for(NSInteger y=0;y<height;y++){
            unsigned char *p=r.bitmapData+4*(y*width+x);
            p[0]=p[1]=p[2]=p[3]=(y>=height-amplitude)?158:0;
        }
    }
    NSData *data=[r representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    heatJSON=@"\"heatToken\":\"raster\",\"heatSource\":\"player-svg-raster\"";
    firstHeat=[NSString stringWithFormat:@"%@,\"heatImage\":\"%@\"",heatJSON,[data base64EncodedStringWithOptions:0]];
}

static NSString *reply(BOOL full){
    if(delay>0)usleep((useconds_t)(delay*1e6));
    if(empty)return @"";
    // The bridge queue serializes replies. Send the PNG once, then only
    // its token, as for a successfully acknowledged image.
    NSString *raster=firstHeat?:heatJSON;
    if(firstHeat)firstHeat=nil;
    double t=CACurrentMediaTime()-origin;
    double media=duration*.55+(paused?0:fmod(t,20));
    return [NSString stringWithFormat:@"{\"active\":true,\"id\":\"video\",\"documentToken\":\"doc\",\"duration\":%.0f,\"time\":%.6f,\"paused\":%d,\"seeking\":false,\"rate\":1,\"advancing\":%d,\"fullscreenTarget\":false,\"presentationRevision\":1,\"metadataToken\":\"m\",\"source\":\"fixture\",\"scrubbing\":%d,\"scrubTime\":%.6f,\"scrubSettling\":false,%@,\"diagnostics\":{\"activeIndex\":%ld%@}%@}",
        duration,media,paused,!paused,browser,browser?duration*(.5+.45*sin(t*2)):0,raster,(long)(media*chapterCount/duration),full?@",\"chapterCandidates\":1,\"heatCount\":0":@"",full?chapterJSON:@""];
}
NSString *evalJSWithDiscoveryPriority(CBBootstrap b,BOOL *failed,NSString *expected,NSString *route,BOOL fullscreen,NSString *js,BOOL transitioning){
    if(polls<LIMIT)pollTimes[polls]=CACurrentMediaTime();
    polls++;
    // Both versions receive the same replies, including a periodic full chapter list.
    NSString *s=reply(!route||[js containsString:@",false,p[1]"]);
    bytes+=s.length;
    return s;
}
NSString *CBRunSafariCommand(CBBootstrap b,BOOL *failed,NSString *doc,BOOL fullscreen,NSString *js,NSString *continuing){
    if(commands<LIMIT)commandTimes[commands]=CACurrentMediaTime();
    commands++;
    NSString *s=[NSString stringWithFormat:@"{\"result\":\"ok\",\"state\":%@}",reply(NO)];
    bytes+=s.length;
    return s;
}
@interface ProfileController : Delegate
@end
@implementation ProfileController
- (void)show {}
- (void)autoUpdateTick:(id)sender {updaterTicks++;[super autoUpdateTick:sender];}
- (void)dismissModal {}
- (void)tick:(id)sender {ticks++;[super tick:sender];}
- (void)updatePlaybackButton {buttons++;[super updatePlaybackButton];}
- (void)send:(NSString *)op time:(double)t gesture:(NSString *)g {
    NSUInteger previous=self.commandEpoch;
    [super send:op time:t gesture:g];
    if(inputAt&&previous!=self.commandEpoch&&[op isEqual:@"scrubPreview"]&&previewSamples<LIMIT)
        previewAge[previewSamples++]=(self.lastPreviewAt-inputAt)*1000;
}
@end
@interface ProfileView : Timeline
@property(copy) NSString *reading;
@end
@implementation ProfileView
- (void)persistTouchModel {}
- (void)drawStatic {statics++;[super drawStatic];}
- (void)drawDynamic {
    double start=CACurrentMediaTime();
    [super drawDynamic];
    double ms=(CACurrentMediaTime()-start)*1000;
    if(inputAt&&drawSamples<LIMIT)drawAge[drawSamples++]=(start-inputAt)*1000;
    if(draws<LIMIT){drawTimes[draws]=start;drawCosts[draws]=ms;}
    draws++;drawMS+=ms;
}
- (void)acceptState:(NSDictionary *)state {
    double start=CACurrentMediaTime();
    [super acceptState:state];
    double ms=(CACurrentMediaTime()-start)*1000;
    if(accepts<LIMIT)acceptCosts[accepts]=ms;
    accepts++;acceptMS+=ms;
}
- (void)drawClockLabel:(NSString *)text rect:(NSRect)rect attributes:(NSDictionary *)attr alpha:(CGFloat)alpha upper:(BOOL)upper {
    if(![_reading isEqual:text]){self.reading=text;readings++;}
    [super drawClockLabel:text rect:rect attributes:attr alpha:alpha upper:upper];
}
- (void)updateAlternateLayoutAt:(double)now time:(double)time {
    double start=CACurrentMediaTime();
    [super updateAlternateLayoutAt:now time:time];
    layouts++;layoutMS+=(CACurrentMediaTime()-start)*1000;
}
@end

typedef struct {
    double cpu,when,footprint,energy,interrupts,idle,instructions,peak;
    double cycles,pInstructions,pCycles,pEnergy,allTime,pTime;
} Sample;
static Sample sample(void){
    struct rusage u={0};
    getrusage(RUSAGE_SELF,&u);
    struct rusage_info_v6 r={0};
    if(proc_pid_rusage(getpid(),RUSAGE_INFO_V6,(rusage_info_t *)&r))abort();
    return (Sample){u.ru_utime.tv_sec+u.ru_stime.tv_sec+(u.ru_utime.tv_usec+u.ru_stime.tv_usec)*1e-6,
        CACurrentMediaTime(),r.ri_phys_footprint/1048576.,r.ri_energy_nj/1e6,r.ri_interrupt_wkups,r.ri_pkg_idle_wkups,r.ri_instructions/1e6,r.ri_lifetime_max_phys_footprint/1048576.,
        r.ri_cycles/1e6,r.ri_pinstructions/1e6,r.ri_pcycles/1e6,r.ri_penergy_nj/1e6,
        (double)(r.ri_user_time+r.ri_system_time),(double)(r.ri_user_ptime+r.ri_system_ptime)};
}
static int compare(const void *a,const void *b){
    double x=*(const double *)a,y=*(const double *)b;return (x>y)-(x<y);
}
static double p95(double *values,NSUInteger begin,NSUInteger end,BOOL intervals){
    if(end>LIMIT||end<=begin+(intervals?1:0))return 0;
    double data[LIMIT];
    NSUInteger n=0;
    for(NSUInteger i=begin+(intervals?1:0);i<end;i++)data[n++]=intervals?(values[i]-values[i-1])*1000:values[i];
    qsort(data,n,sizeof(double),compare);
    return data[(NSUInteger)ceil(n*.95)-1];
}

int main(int argc,const char **argv){
  @autoreleasepool {
    NSArray *args=NSProcessInfo.processInfo.arguments;
    if(argc<3||argc>6||![@[@"off",@"background",@"discovery",@"paused",@"play",@"browser",@"drag",@"hold",@"pan",@"switch",@"clock"] containsObject:args[1]]){
        fprintf(stderr,"usage: profile-runtime.sh off|background|discovery|paused|play|browser|drag|hold|pan|switch|clock seconds [timeline|wide|carousel] [chapters] [bridge_ms]\n");return 2;
    }
    NSString *scene=args[1],*mode=argc>=4?args[3]:@"wide";
    double seconds=[args[2] doubleValue];
    NSInteger n=argc>=5?[args[4] integerValue]:14;
    delay=(argc>=6?[args[5] doubleValue]:5)*.001;
    if(!isfinite(seconds)||seconds<=0||seconds>120||n<0||n>2048||!isfinite(delay)||delay<0||delay>.25)return 2;
    if(![@[@"timeline",@"wide",@"carousel"] containsObject:mode])return 2;
    foreground=![scene isEqual:@"background"];
    empty=[scene isEqual:@"discovery"];
    paused=![scene isEqual:@"play"];
    browser=[scene isEqual:@"browser"];
    BOOL drag=[scene isEqual:@"drag"],hold=[scene isEqual:@"hold"],pan=[scene isEqual:@"pan"];
    if((pan&&(![mode isEqual:@"carousel"]||n<2))||((drag||hold)&&[mode isEqual:@"carousel"]))return 2;
    // Move the 120 Hz input stream relative to the initial timer and display
    // cycle. A single phase can make independent clocks look synchronized.
    double phaseMS=[NSProcessInfo.processInfo.environment[@"RUNTIME_PHASE_MS"] doubleValue];
    if(!isfinite(phaseMS)||phaseMS<0||phaseMS>=1000./60)return 2;
    chapterCount=n;duration=MAX(900,n*12);
    NSMutableArray *chapters=[NSMutableArray new];
    for(NSInteger i=0;i<n;i++)[chapters addObject:@{@"title":[NSString stringWithFormat:@"Chapter %03ld",(long)i],@"start":@(i*duration/n)}];
    NSData *json=[NSJSONSerialization dataWithJSONObject:chapters options:0 error:nil];
    chapterJSON=[@",\"chapters\":" stringByAppendingString:[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]];
    [NSApplication sharedApplication];
    BOOL includeHeat=[NSProcessInfo.processInfo.environment[@"RUNTIME_HEAT"] boolValue];
    if(includeHeat)prepareRaster();
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    ProfileController *d=[ProfileController new];
    d.queue=dispatch_queue_create("local.chapterbar.test",DISPATCH_QUEUE_SERIAL);
    d.enabled=![scene isEqual:@"off"];
    d.stateJS=d.scrubJS=d.combinedJS=d.sessionJS=d.bridgeOwner=@"fixture";
    d.playButton=[NSButton new];
    ProfileView *v=[[ProfileView alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    d.timeline=v;
    v.displayMode=[mode isEqual:@"carousel"]?CB_MODE_CAROUSEL:[mode isEqual:@"timeline"]?CB_MODE_TIMELINE:CB_MODE_WIDE;
    __weak Delegate *weak=d;
    v.command=^(NSString *op,double t,NSString *gesture){[weak send:op time:t gesture:gesture];};
    NSWindow *w=[[NSWindow alloc] initWithContentRect:NSMakeRect(20,60,555,30) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    w.ignoresMouseEvents=YES;w.backgroundColor=NSColor.blackColor;w.contentView=v;
    [w orderBack:nil];
    // Default preference is off, so the updater must never perform I/O.
    d.autoUpdateEnabled=NO;[d startAutoUpdater];
    origin=CACurrentMediaTime();
#ifdef CB_PROFILE_DEADLINES
    [d startSessionScheduler];
#else
    d.timer=[NSTimer timerWithTimeInterval:CB_ANIMATION_FRAME_INTERVAL target:d selector:@selector(tick:) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:d.timer forMode:NSRunLoopCommonModes];
#endif
    if([scene isEqual:@"clock"]){
        // Paused, alternating the format twice per second. Each transition
        // must finish and park before the following change.
        [NSTimer scheduledTimerWithTimeInterval:.5 repeats:YES block:^(NSTimer *timer){
            [v selectRemainingTime:!v.remainingTime];
        }];
    }
    if([scene isEqual:@"switch"]){
        __block NSUInteger step=0;
        [NSTimer scheduledTimerWithTimeInterval:.8 repeats:YES block:^(NSTimer *timer){
            const CBDisplayMode modes[]={CB_MODE_TIMELINE,CB_MODE_WIDE,CB_MODE_CAROUSEL,CB_MODE_WIDE};
            v.displayMode=modes[step++%4];
        }];
    }
    if(drag||hold||pan){
        [NSTimer scheduledTimerWithTimeInterval:.7+phaseMS*.001 repeats:NO block:^(NSTimer *timer){
            double t=CACurrentMediaTime();
            if(pan){
                [v beginCarouselAt:200 time:t];
            }else{
                double x=v.displayMode==CB_MODE_WIDE?NSMidX(v.modeTrackRect):220;
                [v beginX:x at:t];[v moveInputToX:x+20 at:t+.001];
                if(!v.dragging||!v.moved)exit(5);
            }
            if(hold)return;
            [NSTimer scheduledTimerWithTimeInterval:1./120 repeats:YES block:^(NSTimer *sender){
                double now=CACurrentMediaTime(),a=sin((now-t)*2.2);
                double x=pan?200+a*164:v.displayMode==CB_MODE_WIDE?NSMidX(v.modeInputRect)+a*NSWidth(v.modeInputRect)*.42:275+a*237;
                inputAt=now;inputCount++;
                [v moveInputToX:x at:now];
            }];
        }];
    }
    [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:NO block:^(NSTimer *timer){
        if(!v.window||!draws||(d.enabled&&foreground&&!empty&&(!v.state||(includeHeat&&!v.heatImage))))exit(4);
        draws=statics=layouts=readings=ticks=buttons=accepts=updaterTicks=0;
        inputCount=previewSamples=drawSamples=0;
        layoutMS=drawMS=acceptMS=0;
        NSUInteger p0=polls,c0=commands,b0=bytes;
        Sample a=sample();
        [NSTimer scheduledTimerWithTimeInterval:seconds repeats:NO block:^(NSTimer *stop){
            Sample b=sample();
            NSUInteger p1=polls,c1=commands,b1=bytes;
            double t=b.when-a.when;
            fprintf(stderr,"interval %.6f %.6f\n",a.when,b.when);
            printf("scene,mode,n,delay_ms,seconds,cpu_pct,footprint_mib,peak_mib,interrupt_s,idle_s,energy_mw,minstr_s,ticks_s,buttons_s,polls_s,commands_s,bytes_s,accepts_s,draws_s,static_s,clock_s,draw_ms_s,draw_p95_ms,layout_ms_s,accept_ms_s,accept_p95_ms,poll_p95_ms,command_p95_ms,updater_s,draw_gap_p95_ms,input_s,preview_age_p95_ms,draw_age_p95_ms,phase_ms,heat,mcycles_s,p_minstr_s,p_mcycles_s,p_energy_mw,p_time_pct\n");
            printf("%s,%s,%ld,%.2f,%.3f,%.4f,%.3f,%.3f,%.3f,%.3f,%.4f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.4f,%.4f,%.4f,%.4f,%.4f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%d,%.3f,%.3f,%.3f,%.4f,%.3f\n",
                scene.UTF8String,mode.UTF8String,(long)n,delay*1e3,t,(b.cpu-a.cpu)*100/t,b.footprint,b.peak,(b.interrupts-a.interrupts)/t,(b.idle-a.idle)/t,(b.energy-a.energy)/t,(b.instructions-a.instructions)/t,
                ticks/t,buttons/t,(p1-p0)/t,(c1-c0)/t,(b1-b0)/t,accepts/t,draws/t,statics/t,readings/t,drawMS/t,p95(drawCosts,0,draws,NO),layoutMS/t,acceptMS/t,p95(acceptCosts,0,accepts,NO),p95(pollTimes,p0,p1,YES),p95(commandTimes,c0,c1,YES),updaterTicks/t,p95(drawTimes,0,draws,YES),
                inputCount/t,p95(previewAge,0,previewSamples,NO),p95(drawAge,0,drawSamples,NO),phaseMS,(int)includeHeat,
                (b.cycles-a.cycles)/t,(b.pInstructions-a.pInstructions)/t,(b.pCycles-a.pCycles)/t,(b.pEnergy-a.pEnergy)/t,
                b.allTime>a.allTime?(b.pTime-a.pTime)*100/(b.allTime-a.allTime):0.);
            fflush(stdout);[w orderOut:nil];[NSApp terminate:nil];
        }];
    }];
    [NSApp run];
  }
  return 0;
}
