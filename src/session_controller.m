#import <os/log.h>
#import "app_controller.h"
#import "safari_transport.h"
#import "state_validation.h"
#import <QuartzCore/QuartzCore.h>
static id CBDecodeReply(NSString *text){
    if(!text.length||text.length>4*1024*1024)return nil;
    NSData *data=[text dataUsingEncoding:NSUTF8StringEncoding];
    if(!data||data.length>4*1024*1024)return nil;
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}
@implementation Delegate (Session)
- (void)invalidatePresentation {
    BOOL hadTarget=self.timeline.state!=nil||self.presented||self.targetUncertain;
    self.invalidatingPresentation=YES;
    self.presentationRetries=0;self.presentationEpoch++;self.pendingCommand=nil;self.deferredOp=nil;self.lastPollAt=0;self.lastFullPollAt=0;self.playbackRequest=nil;
    // Cancel input without dispatching a command to a departing document.
    self.targetState=cb_target_transition(self.targetState,CB_TARGET_LOST);[self.timeline clearState];self.lastStateKey=nil;
    if(hadTarget)[self dismissModal];
    self.targetState=cb_target_transition(self.targetState,CB_TARGET_INVALIDATE);self.targetUncertainSince=0;
    self.deferredOp=nil;self.pendingCommand=nil;self.invalidatingPresentation=NO;
    [self updatePlaybackButton];
}
- (void)expireDeferredInput {
    if(self.deferredOp&&(CACurrentMediaTime()>self.deferredDeadline||
       self.deferredPresentation!=self.presentationEpoch||
       ![self.deferredDocument isEqual:self.timeline.state[@"documentToken"]]||
       ![self.deferredVideo isEqual:self.timeline.state[@"id"]]))self.deferredOp=nil;
}
- (void)verifyIdleForUpdate:(void (^)(BOOL))completion {
    if(!self.enabled){completion(YES);return;}
    NSUInteger activity=self.activityEpoch,presentation=self.presentationEpoch,command=self.commandEpoch;
    TBSafariContext before=CBCurrentSafariContext();
    if(tb_transition_active(CACurrentMediaTime(),self.transitionUntil)){completion(NO);return;}
    dispatch_async(self.queue,^{@autoreleasepool{
        BOOL idle=CBVerifySafariIdle(before);
        dispatch_async(dispatch_get_main_queue(),^{
            completion(idle&&activity==self.activityEpoch&&presentation==self.presentationEpoch&&
                command==self.commandEpoch&&before==CBCurrentSafariContext()&&
                !tb_transition_active(CACurrentMediaTime(),self.transitionUntil));
        });
    }});
}
- (void)beginPresentationTransition:(NSString *)reason settle:(double)settle {
    double now=CACurrentMediaTime();
    self.transitionStartedAt=now;self.transitionUntil=now+CB_TRANSITION_BURST_SECONDS;
    self.transitionSequence++;self.discoveryResetPending=YES;
    self.lastPollAt=0;self.lastFullPollAt=0;
    self.reopenNotBefore=fmax(self.reopenNotBefore,now+settle);
    NSLog(@"transition %lu %@ start; settle=%.0fms",(unsigned long)self.transitionSequence,reason,settle*1000);
    // Re-arm the repeating scheduler now, not on the previous slow tick.
    // A one-shot wake at the exact settle deadline avoids timer quantization.
    NSUInteger sequence=self.transitionSequence;
    double delay=fmax(0,self.reopenNotBefore-now);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if(sequence==self.transitionSequence&&self.enabled)[self tick:nil];
    });
}
- (void)activeSpaceChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(),^{
        self.activityEpoch++;
        if(!self.enabled||self.setupWizard.isRunning)return;
        NSLog(@"Safari Space changed: invalidate presentation and target");
        BOOL hadTarget=self.timeline.state!=nil||self.presented||self.targetUncertain;
        [self invalidatePresentation];
        if(!hadTarget)[self dismissModal];
        [self resetBridgeBackoff];
        [self beginPresentationTransition:@"space" settle:CB_SPACE_SETTLE_SECONDS];
        [self tick:nil];
    });
}
- (void)acceptSafariState:(NSDictionary *)obj {
    // Even a video visited briefly between update timer ticks is use.
    self.autoUpdateIdleSince=-1;
    NSDictionary *old=self.timeline.state;
    // The private modal API reports a request, not actual visibility.
    // Fullscreen changes and tab reactivation can dismiss the modal without
    // changing our cached flag. Re-arm once per observed context transition.
    BOOL sameDocument=[old[@"documentToken"] isEqual:obj[@"documentToken"]];
    BOOL sameMode=[old[@"fullscreenTarget"] isEqual:obj[@"fullscreenTarget"]];
    BOOL sameRevision=[old[@"presentationRevision"] isEqual:obj[@"presentationRevision"]];
    if(tb_rearm_presentation(old!=nil,sameDocument,sameMode,sameRevision,self.targetUncertain)){
        NSLog(@"Safari presentation context changed: doc=%d mode=%d revision=%d",sameDocument,sameMode,sameRevision);
        // An uncertain target may recover in the same document and revision.
        // Preserve only an unsent intent in that exact context, never a command
        // already handed to Safari or a gesture from a departed context.
        BOOL preserveDeferred=self.deferredOp&&self.deferredPresentation==self.presentationEpoch&&sameDocument&&sameMode&&sameRevision&&self.targetUncertain;
        self.presentationRetries=0;self.presentationEpoch++;self.pendingCommand=nil;self.playbackRequest=nil;self.targetState=cb_target_transition(self.targetState,CB_TARGET_LOST);
        if(preserveDeferred)self.deferredPresentation=self.presentationEpoch;else self.deferredOp=nil;
        [self dismissModal];[self.timeline clearPending];
        [self beginPresentationTransition:@"document/mode" settle:CB_PRESENTATION_REOPEN_SECONDS];
    }
    self.targetUncertainSince=0;
    if(self.playbackRequest&&self.playbackDelivered){
        id info=obj[@"playback"];
        if([info isKindOfClass:NSDictionary.class]&&[info[@"request"] isEqual:self.playbackRequest]){
            if([info[@"status"] isEqual:@"rejected"]){NSLog(@"playback command rejected");self.playbackRequest=nil;}
            else if([info[@"status"] isEqual:@"delivered"]&&[obj[@"paused"] boolValue]==self.playbackDesiredPaused)self.playbackRequest=nil;
        }
    }
    [self.timeline acceptState:obj];self.targetState=cb_target_transition(self.targetState,CB_TARGET_ACCEPT);[self updatePlaybackButton];[self show];
    // A not-yet-dispatched intent may survive a short backoff, but only if
    // a fresh read verifies the exact original context. Never replay an AE.
    if(self.deferredOp&&!self.busy){
        NSString *op=self.deferredOp,*gesture=self.deferredGesture;double time=self.deferredTime;
        BOOL same=self.deferredPresentation==self.presentationEpoch&&[self.deferredDocument isEqual:obj[@"documentToken"]]&&[self.deferredVideo isEqual:obj[@"id"]]&&[self.deferredRevision isEqual:obj[@"presentationRevision"]];
        self.deferredOp=nil;
        if(tb_deferred_intent_valid(CACurrentMediaTime(),self.deferredDeadline,same,YES)&&tb_session_can_send([self sessionPhase]))[self send:op time:time gesture:gesture];
        else NSLog(@"Deferred input expired or target changed");
    }
}
- (void)frontApplicationChanged:(NSNotification *)note {
    NSRunningApplication *activated=note.userInfo[NSWorkspaceApplicationKey];
    BOOL safariActivated=[activated.bundleIdentifier isEqualToString:@"com.apple.Safari"];
    dispatch_async(dispatch_get_main_queue(),^{
        self.activityEpoch++;
        if(![self safariFront]){
            [self invalidatePresentation];
            if(self.enabled&&!self.setupWizard.isRunning&&
               [NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier isEqualToString:@"com.apple.finder"]){
                [self beginPresentationTransition:@"finder" settle:CB_SPACE_SETTLE_SECONDS];
                [self tick:nil];
            }else{self.transitionUntil=0;self.discoveryResetPending=NO;}
            return;
        }
        if(!self.enabled||self.setupWizard.isRunning)return;
        if(safariActivated){
            // Even if activation notifications are delivered after a rapid
            // switch back, discard the old modal and stale in-flight sample.
            BOOL hadTarget=self.timeline.state!=nil||self.presented||self.targetUncertain;
            [self invalidatePresentation];
            if(!hadTarget)[self dismissModal];
            [self beginPresentationTransition:@"safari activated" settle:CB_PRESENTATION_REOPEN_SECONDS];
        }else if(!self.timeline.state){
            [self beginPresentationTransition:@"fullscreen activation" settle:CB_SPACE_SETTLE_SECONDS];
        }
        [self resetBridgeBackoff];[self tick:nil];
    });
}
- (void)resetBridgeBackoff {self.bridgeFailures=0;self.bridgeRetryAt=0;}
- (void)recordBridgeResult:(BOOL)failed {
    if(!failed){[self resetBridgeBackoff];return;}
    if(self.bridgeFailures<5)self.bridgeFailures++;
    self.bridgeRetryAt=CACurrentMediaTime()+tb_bridge_backoff(self.bridgeFailures);
}
- (TBSessionPhase)sessionPhase {
    // A network-bound media seek can outlive the gesture by many seconds.
    // Once settling and local confirmation have ended, use the idle cadence.
    BOOL interactive=self.timeline.dragging||self.timeline.pendingSeek||[self.timeline.state[@"scrubbing"] boolValue]||[self.timeline.state[@"scrubSettling"] boolValue];
    return tb_session_phase(self.enabled,[self safariFront],self.setupWizard.isRunning,CACurrentMediaTime()<self.bridgeRetryAt,self.targetUncertain,self.targetState==CB_TARGET_VERIFIED&&self.timeline.state!=nil,interactive);
}
- (void)tick:(id)sender {
    [self expireDeferredInput];
    TBSessionPhase phase=[self sessionPhase];
    BOOL transitioning=tb_transition_active(CACurrentMediaTime(),self.transitionUntil);
    double interval=tb_transition_scheduler_interval(phase,[self.timeline.state[@"paused"] boolValue],self.playbackRequest!=nil||self.busy||self.polling,transitioning);
    if(self.timer&&fabs(self.timer.timeInterval-interval)>1e-6){
        [self.timer invalidate];self.timer=[NSTimer timerWithTimeInterval:interval target:self selector:@selector(tick:) userInfo:nil repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
    }
    if(phase==TB_SESSION_SETUP)return;
    if(phase==TB_SESSION_DISABLED||phase==TB_SESSION_BACKGROUND){
        if(self.timeline.state||self.presented)[self invalidatePresentation];
        return;
    }
    // Only the Timeline animation scheduler requests continuous drawing.
    if(self.playbackRequest&&CACurrentMediaTime()>self.playbackDeadline){NSLog(@"playback confirmation timeout");self.playbackRequest=nil;}
    [self updatePlaybackButton];
    // A stationary drag still renews the page-side recovery lease.
    [self.timeline sendScrubPreview];
    if(self.timeline.pendingSeek&&CACurrentMediaTime()>self.timeline.pendingDeadline&&!self.busy){
        os_log(OS_LOG_DEFAULT,"seek timeout target=%.3f actual=%.3f seeking=%d phase=%d",self.timeline.pendingTime,[self.timeline.state[@"time"] doubleValue],[self.timeline.state[@"seeking"] boolValue],(int)self.timeline.seekState);
        [self.timeline finishSeek:CB_SEEK_TIMEOUT];NSLog(@"seek confirmation timeout: actual media position restored");
    }
    if(self.autoUpdateDrainingPoll||self.polling||self.busy||!self.stateJS||CACurrentMediaTime()<fmax(self.reopenNotBefore,self.bridgeRetryAt))return;
    double pollNow=CACurrentMediaTime();
    BOOL held=[self.timeline.state[@"scrubbing"] boolValue];
    BOOL interactive=phase==TB_SESSION_INTERACTIVE;
    if(self.timeline.dragging&&self.timeline.moved&&pollNow-self.lastPreviewAt<.45)return;
    double pollInterval=tb_transition_poll_interval(self.timeline.state!=nil,self.targetUncertain,interactive,[self.timeline.state[@"paused"] boolValue],transitioning);
    if(phase==TB_SESSION_INTERACTIVE&&!transitioning)
        pollInterval=tb_scrub_follow_interval(held,pollNow-self.timeline.browserScrubBlend.at);
    if(!tb_frame_due(pollNow-self.lastPollAt,pollInterval))return;
    BOOL fast=self.timeline.state&&!self.targetUncertain&&(interactive||pollNow-self.lastFullPollAt<1.0);
    NSString *routeDocument=self.timeline.state&&!self.targetUncertain?self.timeline.state[@"documentToken"]:nil;
    BOOL routeFullscreen=[self.timeline.state[@"fullscreenTarget"] boolValue];
    self.lastPollAt=pollNow;if(!fast)self.lastFullPollAt=pollNow;
    NSString *known=self.timeline.heatImage?self.timeline.heatImageKey?:@"":@"";
    NSData *tokenData=[NSJSONSerialization dataWithJSONObject:@[known,self.timeline.state[@"metadataToken"]?:@""] options:0 error:nil];
    NSString *tokenJSON=[[NSString alloc] initWithData:tokenData encoding:NSUTF8StringEncoding];
    CBBootstrap bootstrap=^NSString *{
        NSString *js=[self.stateJS stringByReplacingOccurrencesOfString:@"/*CHAPTERBAR_HEAT_TOKEN*/ \"\"" withString:[tokenJSON?:@"[\"\"]" stringByAppendingString:@"[0]"]];
    // Install the command function once, in the same document as the reader.
        return [NSString stringWithFormat:@"(()=>{if(!(%@)('%@'))return JSON.stringify({active:false});window.__chapterBarLiveEnabled=false;window.__chapterBarProtocol=11;window.__chapterBarCommandV3=(%@);window.__chapterBarCombinedV3=(%@);return (%@);})()",self.sessionJS,self.bridgeOwner,self.scrubJS,self.combinedJS,js];
    };
    // Full metadata refresh uses the cached raw route too. A missing reader
    // falls back to full discovery without executing a side effect.
    NSString *fastJS=routeDocument.length?[NSString stringWithFormat:@"(()=>{if(window.__chapterBarOwner!=='%@')return '%@';const p=%@;return window.__chapterBarStateReaderV5(p[0],%@,p[1]);})()",self.bridgeOwner,cbRouteMiss,tokenJSON?:@"[\"\",\"\"]",fast?@"true":@"false"]:nil;
    self.requestState=cb_request_transition(self.requestState,CB_BEGIN_POLL);NSUInteger epoch=self.commandEpoch, presentation=self.presentationEpoch;
    BOOL resetDiscovery=self.discoveryResetPending;self.discoveryResetPending=NO;
    NSUInteger sequence=self.transitionSequence;double transitionStart=self.transitionStartedAt;
    dispatch_async(self.queue,^{@autoreleasepool{
        double bridgeStart=CACurrentMediaTime();
        // Skip reads queued before a newer presentation/command generation.
        __block BOOL current=NO;
        dispatch_sync(dispatch_get_main_queue(),^{current=self.enabled&&epoch==self.commandEpoch&&presentation==self.presentationEpoch;});
        if(current&&resetDiscovery)CBResetSafariDiscoveryThrottle();
        BOOL failed=NO;NSString *result=current?evalJSWithDiscoveryPriority(bootstrap,&failed,nil,routeDocument,routeFullscreen,fastJS,transitioning):nil;
        id rawState=CBDecodeReply(result);
        double bridgeEnd=CACurrentMediaTime();
        dispatch_async(dispatch_get_main_queue(),^{
            self.requestState=cb_request_transition(self.requestState,CB_END_POLL);
            if(self.busy||epoch!=self.commandEpoch||presentation!=self.presentationEpoch){
                // The old read is fenced by epoch. Start the new discovery
                // promptly when the serial queue becomes free.
                if(!self.busy&&tb_transition_active(CACurrentMediaTime(),self.transitionUntil))[self tick:nil];
                return;
            }
            [self recordBridgeResult:failed];
            TBSafariContext context=CBCurrentSafariContext();
            if(!self.enabled||context==TB_SAFARI_NONE){[self invalidatePresentation];return;}
            // During fullscreen Space changes Safari may briefly return no
            // focused document. Retain the last display for a bounded grace
            // period, but block all commands until identity is verified again.
            if(!failed&&!result.length&&self.timeline.state){
                if(!self.targetUncertain){
                    self.targetState=cb_target_transition(self.targetState,CB_TARGET_LOST);self.targetUncertainSince=CACurrentMediaTime();
                    self.presentationEpoch++;self.pendingCommand=nil;self.playbackRequest=nil;
                    [self.timeline cancelInput];[self.timeline clearPending];
                    [self updatePlaybackButton];
                }
                if(CACurrentMediaTime()-self.targetUncertainSince<.65)return;
            }
            NSDictionary *obj=tb_expand_state(rawState,self.timeline.state);
            if(!tb_valid_state_reusing(obj,self.timeline.state)||!tb_safari_target_allowed(context,[obj[@"fullscreenTarget"] boolValue])){
                // Repeated absence is not a new presentation transition.
                if(self.timeline.state||self.presented||self.panelAttached||self.targetUncertain||self.deferredOp||self.pendingCommand)
                    [self invalidatePresentation];
                self.lastPollAt=CACurrentMediaTime();return;
            }
            BOOL modeChanged=![self.timeline.state[@"fullscreenTarget"] isEqual:obj[@"fullscreenTarget"]];
            if(self.targetUncertain||modeChanged){self.lastPollAt=0;self.lastFullPollAt=0;}
            if([NSProcessInfo.processInfo.arguments containsObject:@"--verbose"]){
            NSString *key=[NSString stringWithFormat:@"%@|%@|%lu|%@|names=%@|heat=%@|reason=%@|calibration=%@",obj[@"id"],obj[@"source"],(unsigned long)[obj[@"chapters"] count],obj[@"diagnostics"][@"activeIndex"],obj[@"diagnostics"][@"namedCount"],obj[@"heatSource"],obj[@"diagnostics"][@"heatReason"],obj[@"diagnostics"][@"heatCalibration"]?:obj[@"diagnostics"][@"heatGeometry"]];
            if(![key isEqualToString:self.lastStateKey]){if([NSProcessInfo.processInfo.arguments containsObject:@"--verbose"])NSLog(@"state %@ diagnostics=%@",key,obj[@"diagnostics"]);self.lastStateKey=key;}
            }
            if([NSProcessInfo.processInfo.arguments containsObject:@"--verbose"]&&(![self.timeline.state[@"documentToken"] isEqualToString:obj[@"documentToken"]]||![self.timeline.state[@"fullscreenTarget"] isEqual:obj[@"fullscreenTarget"]]))NSLog(@"FULLSCREEN target mode=%@ video=%@",[obj[@"fullscreenTarget"] boolValue]?@"focused-fullscreen":@"selected-tab",obj[@"id"]);
            if(transitioning&&sequence==self.transitionSequence&&transitionStart>0){
                NSLog(@"transition %lu verified: queue=%.1fms bridge+decode=%.1fms elapsed=%.1fms",(unsigned long)sequence,(bridgeStart-pollNow)*1000,(bridgeEnd-bridgeStart)*1000,(CACurrentMediaTime()-transitionStart)*1000);
            }
            [self acceptSafariState:obj];
            // A touch may have moved several times while Safari was reading.
            // Send the current coordinate only after the reply verified identity.
            if(self.timeline.dragging&&self.timeline.moved)[self.timeline sendScrubPreview];
            // Wake immediately on discovery or if Safari took a whole frame.
            // Otherwise the regular timer is already the next sampling point.
            if((!interactive||tb_frame_due(bridgeEnd-pollNow,pollInterval))&&
               ([obj[@"scrubbing"] boolValue]||[obj[@"scrubSettling"] boolValue]||self.timeline.pendingSeek))
                dispatch_async(dispatch_get_main_queue(),^{if(presentation==self.presentationEpoch)[self tick:nil];});
        });
    }});
}
- (void)togglePlayback:(id)sender {[self send:@"toggle" time:0 gesture:nil];}
- (void)updatePlaybackButton {
    BOOL active=[self.timeline.state[@"active"] boolValue], paused=[self.timeline.state[@"paused"] boolValue];
    BOOL enabled=active&&self.targetState==CB_TARGET_VERIFIED&&!self.busy&&!self.playbackRequest&&!self.timeline.dragging&&![self.timeline.state[@"scrubbing"] boolValue];
    if(self.playButton.enabled!=enabled)self.playButton.enabled=enabled;
    if(!active)return;
    NSImage *image=paused?self.playIcon:self.pauseIcon;
    // Both normal and alternate images agree; the native button's internal
    // highlighted/on state cannot substitute a stale icon.
    if(image){
        if(self.playButton.image!=image)self.playButton.image=image;
        if(self.playButton.alternateImage!=image)self.playButton.alternateImage=image;
        if(self.playButton.state!=NSControlStateValueOff)self.playButton.state=NSControlStateValueOff;
    }
    if(self.lastPlaybackIcon!=(NSInteger)paused){
        self.playButton.accessibilityLabel=paused?NSLocalizedString(@"Play", nil):NSLocalizedString(@"Pause", nil);
        self.lastPlaybackIcon=(NSInteger)paused;self.playButton.needsDisplay=YES;
        if([NSProcessInfo.processInfo.arguments containsObject:@"--verbose"])NSLog(@"playback icon: %@ (Safari paused=%d, asset=%@)",paused?@"play":@"pause",paused,image?@"available":@"missing");
    }
}
- (void)send:(NSString *)op time:(double)t gesture:(NSString *)gesture {
    if(self.invalidatingPresentation)return;
    // A busy preview is superseded by the latest local coordinate, not
    // queued. Avoid repeated native context checks on every touch event.
    if([op isEqual:@"scrubPreview"]){
        if(self.busy||self.polling||[self.timeline.state[@"scrubbing"] boolValue])return;
        if(!tb_preview_due([self.lastPreviewGesture isEqualToString:gesture],CACurrentMediaTime()-self.lastPreviewAt,
                           fabs(t-self.lastPreviewTarget)>=1e-6))return;
    }
    [self expireDeferredInput];
    TBSessionPhase phase=[self sessionPhase];
    if(!tb_session_can_send(phase)){
        BOOL terminal=[op isEqual:@"seek"]||[op isEqual:@"scrubEnd"]||[op isEqual:@"scrubCancel"];
        NSDictionary *state=self.timeline.state;
        // Only a verified, still-current target may retain an unsent intent.
        // Chapter-local scrub bounds must remain live, so do not defer those.
        if(terminal&&(phase==TB_SESSION_BACKOFF||phase==TB_SESSION_UNCERTAIN)&&state[@"documentToken"]&&self.timeline.displayMode!=CB_MODE_CAROUSEL){
            self.deferredOp=op;self.deferredGesture=gesture;self.deferredTime=t;
            self.deferredDocument=state[@"documentToken"];self.deferredVideo=state[@"id"];self.deferredRevision=state[@"presentationRevision"];
            self.deferredPresentation=self.presentationEpoch;self.deferredDeadline=CACurrentMediaTime()+5;
            NSLog(@"Input deferred until target revalidation: %@",op);
        }else if(terminal)NSLog(@"Input rejected while target unavailable: %@",op);
        return;
    }
    if(![op isEqual:@"scrubPreview"])self.deferredOp=nil;
    NSString *videoID=self.timeline.state[@"id"],*documentToken=self.timeline.state[@"documentToken"];if(!videoID||!documentToken.length||!self.enabled||![self safariFront]||!isfinite(t))return;
    BOOL preview=[op isEqualToString:@"scrubPreview"], ending=[op isEqualToString:@"scrubEnd"], cancel=[op isEqualToString:@"scrubCancel"];
    BOOL seek=[op isEqualToString:@"seek"]||ending,toggle=[op isEqualToString:@"toggle"];
    if(toggle&&self.playbackRequest)return;
    if(toggle)gesture=NSUUID.UUID.UUIDString;
    if(self.busy&&!seek&&!preview&&!cancel)return;
    if(preview&&([self.timeline.state[@"scrubbing"] boolValue]||self.busy))return;
    if(seek||preview)t=tb_clamp(t,0,[self.timeline.state[@"duration"] doubleValue]);
    BOOL routeFullscreen=[self.timeline.state[@"fullscreenTarget"] boolValue];
    if(!tb_safari_target_allowed(CBCurrentSafariContext(),routeFullscreen))return;
    NSString *continuingGesture=preview&&[gesture isEqual:self.lastPreviewGesture]?gesture:nil;
    if(preview){
        self.lastPreviewAt=CACurrentMediaTime();self.lastPreviewTarget=t;self.lastPreviewGesture=gesture;
    }
    // A cancel from an older gesture must not invalidate a queued final seek.
    if(cancel&&self.busy&&self.pendingCommand&&self.timeline.pendingSeek)return;
    NSUInteger epoch=++self.commandEpoch, presentation=self.presentationEpoch;
    if(seek){self.timeline.seekState=CB_SEEK_QUEUED;self.timeline.pendingVideoID=videoID;self.timeline.pendingTime=t;self.timeline.pendingSince=CACurrentMediaTime();self.timeline.pendingDeadline=self.timeline.pendingSince+5;self.timeline.needsDisplay=YES;}

    NSMutableArray *commandArgs=[NSMutableArray arrayWithArray:@[op,videoID,@(t),gesture?:@""]];
    // A carousel-local gesture has a narrower range than the media timeline.
    // Retain its bounds through scrubEnd, including the collapse animation.
    if((preview||ending)&&self.timeline.displayMode==CB_MODE_CAROUSEL&&self.timeline.carouselExpandedIndex>=0){
        double a=self.timeline.carouselScrubStart,b=self.timeline.carouselScrubEnd;
        BOOL hasNext=self.timeline.carouselExpandedIndex+1<(NSInteger)self.timeline.carouselChapters.count;
        double upper=cb_chapter_seek_limit(a,b,hasNext);
        if(isfinite(a)&&isfinite(upper)&&a>=0&&upper>=a&&b>a){
            [commandArgs addObject:@[@(a),@(upper)]];
        }
    }
    NSData *data=[NSJSONSerialization dataWithJSONObject:commandArgs options:0 error:nil];NSString *json=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if(!json||!self.scrubJS.length)return;
    NSString *known=self.timeline.heatImage?self.timeline.heatImageKey?:@"":@"";
    NSData *meta=[NSJSONSerialization dataWithJSONObject:@[known,documentToken,self.timeline.state[@"presentationRevision"]?:@0,self.timeline.state[@"metadataToken"]?:@"",@(routeFullscreen)] options:0 error:nil];
    NSString *params=[[NSString alloc] initWithData:meta encoding:NSUTF8StringEncoding];if(!params)return;
    if(toggle){self.playbackRequest=gesture;self.playbackDelivered=NO;self.playbackDeadline=CACurrentMediaTime()+5;}
    // Preview and release prioritize the gesture; the next ordinary poll
    // refreshes overdue metadata once the gesture has finished.
    BOOL full=!(preview||ending||cancel)&&CACurrentMediaTime()-self.lastFullPollAt>=2.0;
    // Keep steady-state messages short, just as in the measured F4 path.
    NSString *invoke=[NSString stringWithFormat:@"((p)=>window.__chapterBarCombinedV3(window.__chapterBarCommandV3,window.__chapterBarStateReaderV5,%@,p[0],%@,p[1],%@,p[2],p[3],p[4]))(%@)",json,fullscreenPredicate,full?@"false":@"true",params];
    NSString *direct=[NSString stringWithFormat:@"(()=>{if(window.__chapterBarOwner!=='%@'||window.__chapterBarProtocol!==11||typeof window.__chapterBarCommandV3!=='function'||typeof window.__chapterBarCombinedV3!=='function')return '%@';return (%@);})()",self.bridgeOwner,cbRouteMiss,invoke];
    // Only a proven pre-execution route miss reaches this bootstrapping path.
    CBBootstrap bootstrap=^NSString *{
        // Only a read may claim a new generation. A command built from an
        // obsolete session must not execute after taking ownership.
        return [NSString stringWithFormat:@"(()=>{if(window.__chapterBarOwner!=='%@')return JSON.stringify({result:'stale',state:null});window.__chapterBarLiveEnabled=false;window.__chapterBarProtocol=11;window.__chapterBarCommandV3=(%@);window.__chapterBarCombinedV3=(%@);(%@);return (%@);})()",self.bridgeOwner,self.scrubJS,self.combinedJS,self.stateJS,invoke];
    };
    // Keep at most one running Apple Event and one replaceable latest seek.
    // Check the epoch immediately before dispatching the event, not merely on reply.
    dispatch_block_t start=^{
        self.requestState=cb_request_transition(self.requestState,CB_BEGIN_COMMAND);[self updatePlaybackButton];
        dispatch_async(self.queue,^{@autoreleasepool{
            __block BOOL allowed=NO;
            dispatch_sync(dispatch_get_main_queue(),^{
                allowed=tb_command_allowed(epoch,self.commandEpoch,presentation,self.presentationEpoch,
                    self.enabled&&self.targetState==CB_TARGET_VERIFIED,[self safariFront],([videoID isEqualToString:self.timeline.state[@"id"]]&&[documentToken isEqualToString:self.timeline.state[@"documentToken"]]),
                    CACurrentMediaTime()>=self.bridgeRetryAt);
            });
            double commandStarted=CACurrentMediaTime();
            BOOL failed=NO;NSString *result=allowed?CBRunSafariCommand(bootstrap,&failed,documentToken,routeFullscreen,direct,continuingGesture):nil;
            double elapsedMS=(CACurrentMediaTime()-commandStarted)*1000;
            id decoded=CBDecodeReply(result);
            NSDictionary *reply=[decoded isKindOfClass:NSDictionary.class]?decoded:nil;
            NSString *commandResult=[reply[@"result"] isKindOfClass:NSString.class]?reply[@"result"]:nil;
            id evidence=reply[@"evidence"];BOOL observed=[evidence isKindOfClass:NSDictionary.class]&&[evidence[@"observed"] isEqual:@YES];
            if([NSProcessInfo.processInfo.arguments containsObject:@"--verbose"]){
                NSDictionary *e=[evidence isKindOfClass:NSDictionary.class]?evidence:@{};
                NSDictionary *s=[reply[@"state"] isKindOfClass:NSDictionary.class]?reply[@"state"]:@{};
                os_log(OS_LOG_DEFAULT,"scrub trace op=%{public}@ gesture=%{public}@ epoch=%lu allowed=%d transportFailed=%d result=%{public}@ ms=%.1f requested=%.3f reportedTarget=%.3f actual=%.3f seeking=%d browser=%d settling=%d queued=%d delivered=%d observed=%d confirmed=%d fallback=%d state=%d fullscreen=%d",op,gesture?:@"-",(unsigned long)epoch,allowed,failed,commandResult?:@"nil",elapsedMS,t,[e[@"target"] doubleValue],[s[@"time"] doubleValue],[s[@"seeking"] boolValue],[s[@"scrubbing"] boolValue],[s[@"scrubSettling"] boolValue],[e[@"queued"] boolValue],[e[@"delivered"] boolValue],observed,[e[@"confirmed"] boolValue],[e[@"fallback"] boolValue],s.count>0,routeFullscreen);
            }
            dispatch_async(dispatch_get_main_queue(),^{
                if(allowed&&presentation==self.presentationEpoch)[self recordBridgeResult:failed||!reply];
                if(toggle&&[self.playbackRequest isEqual:gesture]){
                    if(!allowed||epoch!=self.commandEpoch||presentation!=self.presentationEpoch||![commandResult isEqual:@"ok"]||![evidence isKindOfClass:NSDictionary.class]||![evidence[@"request"] isEqual:gesture]||![evidence[@"desiredPaused"] isKindOfClass:NSNumber.class]){
                        self.playbackRequest=nil;
                    }else {self.playbackDesiredPaused=[evidence[@"desiredPaused"] boolValue];self.playbackDelivered=YES;self.playbackDeadline=CACurrentMediaTime()+3;}
                }
                if(epoch==self.commandEpoch&&presentation==self.presentationEpoch&&seek){
                    if(![commandResult isEqualToString:@"ok"]){[self.timeline finishSeek:CB_SEEK_REJECTED];NSLog(@"seek command skipped or rejected");}
                    else {self.timeline.seekState=CB_SEEK_DELIVERED;self.timeline.pendingSince=CACurrentMediaTime();self.timeline.pendingDeadline=self.timeline.pendingSince+3;if(ending&&!observed)NSLog(@"scrub release delivered; waiting for media confirmation");}
                }
                if(allowed&&epoch==self.commandEpoch&&presentation==self.presentationEpoch&&self.enabled&&[self safariFront]){
                    NSDictionary *state=tb_expand_state(reply[@"state"],self.timeline.state);
                    if(tb_valid_state_reusing(state,self.timeline.state)&&[state[@"id"] isEqual:videoID]&&[state[@"documentToken"] isEqual:documentToken]){
                        self.lastPollAt=CACurrentMediaTime();if(full)self.lastFullPollAt=self.lastPollAt;
                        [self acceptSafariState:state];
                    }else {self.lastPollAt=0;self.lastFullPollAt=0;self.targetState=cb_target_transition(self.targetState,CB_TARGET_LOST);self.targetUncertainSince=CACurrentMediaTime();self.playbackRequest=nil;[self.timeline cancelInput];}
                }
                dispatch_block_t next=self.pendingCommand;self.pendingCommand=nil;self.requestState=cb_request_transition(self.requestState,CB_END_COMMAND);
                // The browser progress UI may be transiently unavailable.
                // Keep the local drag alive so the verified release can use
                // the media-clock fallback. Identity/ownership errors still cancel.
                if(preview&&epoch==self.commandEpoch&&presentation==self.presentationEpoch&&![commandResult isEqualToString:@"ok"]&&![commandResult isEqualToString:@"scrub-ui-unavailable"]){NSLog(@"input cancel: preview result=%@",commandResult);[self.timeline cancelInput];}
                if(next&&!self.targetUncertain&&CACurrentMediaTime()>=self.bridgeRetryAt&&CACurrentMediaTime()<=self.pendingCommandDeadline)next();
                else {if(next){NSLog(@"Unsent queued command cancelled: target changed, bridge unavailable or deadline expired");[self.timeline clearPending];}[self tick:nil];}
            });
        }});
    };
    if(self.busy){self.pendingCommand=start;self.pendingCommandDeadline=CACurrentMediaTime()+5;}else start();
}
@end
