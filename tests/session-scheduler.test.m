// Run the real main-queue source and controller with a gated bridge. Never
// instantiate the app delegate as NSApp's delegate, open Safari or show a bar.
#define main CBApplicationMain
#import "../src/main.m"
#undef main
#import <assert.h>
#import <stdatomic.h>

static _Atomic int reads,previews,ends;
static _Atomic BOOL holdRead,holdCommand,absent,failed;
static TBSafariContext context=TB_SAFARI_FOREGROUND;
static dispatch_semaphore_t gate;
NSString *const fullscreenPredicate=@"false", *const cbRouteMiss=@"miss";
TBSafariContext CBCurrentSafariContext(void){return context;}
void CBResetSafariDiscoveryThrottle(void){}
BOOL CBVerifySafariIdle(TBSafariContext before){abort();}
static NSString *state(void){
    return @"{\"active\":true,\"id\":\"v\",\"documentToken\":\"d\",\"duration\":100,\"time\":50,"
            "\"fullscreenTarget\":false,\"presentationRevision\":1,\"rate\":1,\"paused\":true,"
            "\"seeking\":false,\"chapters\":[{\"start\":0,\"title\":\"Start\"}],\"diagnostics\":{}}";
}
static void waitForGate(void){
    assert(dispatch_semaphore_wait(gate,dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC))==0);
}
NSString *evalJSWithDiscoveryPriority(CBBootstrap bootstrap,BOOL *error,NSString *expected,NSString *doc,BOOL fs,NSString *js,BOOL transition){
    BOOL wait=atomic_exchange(&holdRead,NO);
    reads++;
    if(wait)waitForGate();
    *error=failed;
    return failed?nil:absent?@"":state();
}
NSString *CBRunSafariCommand(CBBootstrap bootstrap,BOOL *error,NSString *doc,BOOL fs,NSString *js,NSString *gesture){
    BOOL wait=atomic_exchange(&holdCommand,NO);
    if([js containsString:@"scrubPreview"])previews++;
    else if([js containsString:@"scrubEnd"])ends++;
    else abort();
    if(wait)waitForGate();
    return [NSString stringWithFormat:@"{\"result\":\"ok\",\"state\":%@,\"evidence\":{\"observed\":true}}",state()];
}
@interface Delegate (AlertTest)
- (NSAlert *)updateAlert:(NSString *)title detail:(NSString *)detail diagnostic:(NSString *)diagnostic;
@end
@interface SchedulerProbe:Delegate
@property NSUInteger ticks,accepted;
@end
@implementation SchedulerProbe
- (void)show {}
- (void)dismissModal {}
- (void)tick:(id)sender {self.ticks++;[super tick:sender];}
- (void)acceptSafariState:(NSDictionary *)obj {self.accepted++;[super acceptSafariState:obj];}
@end

static void runUntil(BOOL (^done)(void),double timeout,int line){
    double deadline=CACurrentMediaTime()+timeout;
    while(!done()){
        if(CACurrentMediaTime()>=deadline){fprintf(stderr,"Session condition timed out at line %d\n",line);abort();}
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.002]];
    }
}
#define WAIT_FOR(predicate) runUntil(^BOOL{return (predicate);},2.,__LINE__)
static void settle(double seconds){[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];}
int main(void){@autoreleasepool{
    [NSApplication sharedApplication];
    gate=dispatch_semaphore_create(0);
    SchedulerProbe *d=[SchedulerProbe new];
    NSString *log=[@"Launch failed" stringByPaddingToLength:4096 withString:@"\nDiagnostic output" startingAtIndex:0];
    NSAlert *alert=[d updateAlert:@"Update" detail:@"Try again." diagnostic:log];
    NSScrollView *scroll=(NSScrollView *)alert.accessoryView;
    assert([scroll isKindOfClass:NSScrollView.class]&&NSHeight(scroll.frame)<100);
    NSTextView *text=scroll.documentView;
    assert(!text.editable&&text.selectable&&[text.string isEqual:log]);
    assert([alert.informativeText isEqual:@"Try again."]);
    assert(![d updateAlert:@"Update" detail:@"OK" diagnostic:nil].accessoryView);
    d.queue=dispatch_queue_create("local.chapterbar.session-test",DISPATCH_QUEUE_SERIAL);
    d.stateJS=d.sessionJS=d.scrubJS=d.combinedJS=d.bridgeOwner=@"test";
    Timeline *v=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    d.timeline=v;d.playButton=[NSButton new];
    // Test the real state handoff, including late metadata on a paused video.
    SchedulerProbe *modes=[SchedulerProbe new];
    modes.timeline=[[Timeline alloc] initWithFrame:v.frame];
    modes.preferredMode=CB_MODE_CAROUSEL;
    NSDictionary *full=[NSJSONSerialization JSONObjectWithData:[state() dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    NSMutableDictionary *bare=full.mutableCopy;
    bare[@"chapters"]=@[];
    [modes acceptSafariState:bare.copy];
    assert(modes.timeline.displayMode==CB_MODE_WIDE&&modes.preferredMode==CB_MODE_CAROUSEL);
    [modes acceptSafariState:full];
    assert(modes.timeline.displayMode==CB_MODE_CAROUSEL);
    [modes acceptSafariState:bare.copy];
    assert(modes.timeline.displayMode==CB_MODE_WIDE);
    modes.preferredMode=CB_MODE_TIMELINE;
    [modes applyPreferredModeForChapters:@[]];
    [modes acceptSafariState:full];
    [modes acceptSafariState:bare.copy];
    assert(modes.timeline.displayMode==CB_MODE_TIMELINE);
    puts("PASS: Chapters falls back to Standard and recovers without overriding Timeline");
    __weak Delegate *weak=d;
    v.command=^(NSString *op,double t,NSString *gesture){[weak send:op time:t gesture:gesture];};
    [d startAutoUpdater];assert(!d.autoUpdateTimer);
    d.autoUpdateEnabled=YES;[d startAutoUpdater];
    assert(d.autoUpdateTimer.valid&&d.autoUpdateTimer.fireDate.timeIntervalSinceNow>10);
    [d setUpdateBusy:YES title:nil];assert(!d.autoUpdateTimer);
    [d setUpdateBusy:NO title:nil];assert(d.autoUpdateTimer.valid);
    // A prepared download is the sole reason to check idle state every two
    // seconds. No filesystem or network task should run in this probe.
    NSTimer *ordinary=d.autoUpdateTimer;
    d.autoUpdateStage=@"placeholder";d.autoUpdatePreparedAt=CACurrentMediaTime();
    d.autoUpdateMetadataUnconfirmed=YES;
    [d autoUpdateTick:nil];
    assert(!ordinary.valid&&d.autoUpdateTimer.valid);
    assert(d.autoUpdateTimer.fireDate.timeIntervalSinceNow<=2.01);
    d.autoUpdateStage=nil;d.autoUpdateMetadataUnconfirmed=NO;
    [d autoUpdateTick:nil];
    assert(d.autoUpdateTimer.fireDate.timeIntervalSinceNow>10);
    [d stopAutoUpdater];d.autoUpdateEnabled=NO;

    [d startSessionScheduler];
    WAIT_FOR(d.ticks&&isinf(d.sessionWakeAt));assert(reads==0);
    d.enabled=YES;holdRead=YES;[d wakeSession];
    WAIT_FOR(reads==1&&d.polling);
    NSUInteger ticks=d.ticks;
    settle(.12);assert(ticks==d.ticks&&isinf(d.sessionWakeAt));
    [d invalidatePresentation];
    [d beginPresentationTransition:@"test" settle:.04];
    double barrier=d.reopenNotBefore;
    dispatch_semaphore_signal(gate);
    WAIT_FOR(d.accepted);assert(reads>=2&&d.accepted==1&&CACurrentMediaTime()>=barrier);
    assert(d.playButton.enabled);d.transitionUntil=0;
    d.autoUpdateDrainingPoll=YES;
    WAIT_FOR(!d.polling&&isinf(d.sessionWakeAt));
    int n=reads;settle(.12);assert(reads==n);
    holdRead=YES;d.autoUpdateDrainingPoll=NO;
    WAIT_FOR(d.polling&&reads>n);

    // Hold the read, deliver two moves, then release it. Only the newest
    // coordinate can reach Safari. A stationary drag must renew its lease.
    [v beginX:90];[v moveInputToX:130 at:CACurrentMediaTime()];
    [v moveInputToX:150 at:CACurrentMediaTime()];
    assert(v.dragging&&v.moved&&!d.playButton.enabled&&previews==0);
    dispatch_semaphore_signal(gate);
    WAIT_FOR(previews==1&&!d.busy);assert(d.lastPreviewTarget==v.dragTime);
    [v moveInputToX:170 at:CACurrentMediaTime()];
    WAIT_FOR(previews==2&&!d.busy);assert(d.lastPreviewTarget==v.dragTime);
    n=reads;ticks=d.ticks;
    WAIT_FOR(previews==3&&!d.busy);assert(reads==n&&d.ticks-ticks<8);
    // End while a preview is in flight. The final seek must win exactly once.
    holdCommand=YES;
    [v moveInputToX:230 at:CACurrentMediaTime()];
    WAIT_FOR(previews==4&&d.busy);
    [v endX:279 at:CACurrentMediaTime()]; // exactly 50 seconds
    assert(d.pendingCommand&&v.pendingSeek);
    dispatch_semaphore_signal(gate);
    WAIT_FOR(ends==1&&!d.busy&&!v.pendingSeek);
    assert(previews==4&&d.playButton.enabled);

    // A timeout must still run while the Safari queue is blocked.
    holdRead=YES;d.lastPollAt=0;[d wakeSession];
    WAIT_FOR(d.polling&&!holdRead);
    d.playbackRequest=@"pending";d.playbackDeadline=CACurrentMediaTime()+.04;[d wakeSession];
    WAIT_FOR(!d.playbackRequest);assert(d.polling);
    dispatch_semaphore_signal(gate);WAIT_FOR(!d.polling);
    absent=YES;d.lastPollAt=0;[d wakeSession];
    WAIT_FOR(d.targetUncertain);assert(!d.playButton.enabled);
    absent=NO;WAIT_FOR(!d.targetUncertain&&v.state);assert(d.playButton.enabled);
    failed=YES;d.lastPollAt=0;[d wakeSession];
    WAIT_FOR(d.bridgeFailures>0);assert(d.sessionWakeAt>=d.bridgeRetryAt);
    assert(v.state&&d.targetUncertain&&!d.playButton.enabled);
    failed=NO;WAIT_FOR(d.bridgeFailures==0&&v.state);
    d.setupWizard=[[CBSetupWizard alloc] initWithQueue:d.queue];
    d.setupWizard.didStop=^{[weak wakeSession];};
    [d.setupWizard setValue:@YES forKey:@"running"];
    [d wakeSession];WAIT_FOR(isinf(d.sessionWakeAt)&&!d.polling);
    n=reads;settle(.12);assert(reads==n);
    context=TB_SAFARI_NONE;
    [d frontApplicationChanged:nil];
    WAIT_FOR(!v.state&&!d.polling&&isinf(d.sessionWakeAt));
    assert([d sessionPhase]==TB_SESSION_SETUP);
    context=TB_SAFARI_FOREGROUND;
    [d.setupWizard stop];WAIT_FOR(reads>n&&!d.polling);
    // A background/wake transition can run without the repeating timer.
    // A command delivered in the old presentation cannot restore its UI.
    holdCommand=YES;
    [v beginX:90];[v moveInputToX:180 at:CACurrentMediaTime()];
    WAIT_FOR(!holdCommand&&d.busy);
    context=TB_SAFARI_NONE;
    [d frontApplicationChanged:nil];WAIT_FOR(!v.state&&!v.dragging);
    dispatch_semaphore_signal(gate);
    WAIT_FOR(!d.busy);n=reads;settle(.08);
    assert(!v.state&&reads==n&&!d.playButton.enabled);
    context=TB_SAFARI_FOREGROUND;
    [d workspaceDidWake:nil];[d workspaceDidWake:nil];
    WAIT_FOR(reads>n&&v.state&&!d.polling);
    assert(d.playButton.enabled);
    // The old timer ran in common modes. A menu or a modal panel must not
    // prevent both the deadline and the bridge completion from running.
    for(NSRunLoopMode mode in @[NSEventTrackingRunLoopMode,NSModalPanelRunLoopMode]){
        NSUInteger count=d.accepted;
        double until=CACurrentMediaTime()+1;
        while(d.accepted<count+2&&CACurrentMediaTime()<until)
            [NSRunLoop.mainRunLoop runMode:mode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.02]];
        assert(d.accepted>=count+2);
    }
    d.enabled=NO;[d wakeSession];WAIT_FOR(isinf(d.sessionWakeAt)&&!v.state);
    dispatch_source_cancel(d.sessionTimer);
    puts("PASS: session parking, stale completion, settle barrier, drain, drag lease and release, timeout, recovery and setup exit");
}return 0;}
