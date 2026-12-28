#import "app_controller.h"
#import "update_task.h"
#import "update_policy.h"
#import <QuartzCore/QuartzCore.h>
#import <unistd.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <string.h>
static NSString *const CBAutoTarget=@"autoUpdateAttemptTargetV1";
static NSString *const CBAutoRetry=@"autoUpdateRetryAfterV1";
static NSString *CBUpdateScript(void){return [NSBundle.mainBundle pathForResource:@"update" ofType:@"sh"];}
static NSString *CBUpdateVersion(void){return [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];}
static NSString *CBUpdatePID(void){return [NSString stringWithFormat:@"%d",getpid()];}
static BOOL CBValidVersion(NSString *value){
    if(!value.length||value.length>20)return NO;
    NSRegularExpression *re=[NSRegularExpression regularExpressionWithPattern:@"^(0|[1-9][0-9]{0,5})\\.(0|[1-9][0-9]{0,5})\\.(0|[1-9][0-9]{0,5})$" options:0 error:nil];
    return [re numberOfMatchesInString:value options:0 range:NSMakeRange(0,value.length)]==1;
}
static BOOL CBValidStage(NSString *stage,NSString *app){
    if(!stage.length||![stage isEqualToString:stage.stringByStandardizingPath]||![stage.stringByDeletingLastPathComponent isEqualToString:app.stringByDeletingLastPathComponent])return NO;
    NSString *name=stage.lastPathComponent;
    if(![name hasPrefix:@".chapterbar-update."]||name.length!=@".chapterbar-update.".length+8)return NO;
    return [NSFileManager.defaultManager isExecutableFileAtPath:[stage stringByAppendingPathComponent:@"ChapterBarSwap"]]&&
           [NSFileManager.defaultManager fileExistsAtPath:[stage stringByAppendingPathComponent:@"update.sh"]];
}
// A parent exit is not consent. Give the helper a durable, exclusive receipt
// only after the final main-thread safety check.
static BOOL CBApproveUpdate(NSString *stage,NSString *receipt){
    NSString *path=[stage stringByAppendingPathComponent:@"apply-go"];
    int fd=open(path.fileSystemRepresentation,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW,0600);
    if(fd<0)return NO;
    const char *value=receipt.UTF8String;size_t n=value?strlen(value):0;
    BOOL ok=n&&write(fd,value,n)==(ssize_t)n&&fsync(fd)==0;close(fd);
    if(!ok)unlink(path.fileSystemRepresentation);
    return ok;
}
@implementation Delegate (Update)
- (NSString *)versionLabel {
    NSString *version=CBUpdateVersion();
    return version.length?[NSString stringWithFormat:@"ChapterBar v%@",version]:@"ChapterBar";
}
- (NSAlert *)updateAlert:(NSString *)title detail:(NSString *)detail diagnostic:(NSString *)diagnostic {
    NSAlert *alert=[NSAlert new];alert.messageText=title;alert.informativeText=detail?:@"";
    [alert addButtonWithTitle:NSLocalizedString(@"OK", nil)];
    if(diagnostic.length){
        // Keep technical output selectable without letting a long path or
        // a multiline download error determine the alert's dimensions.
        NSScrollView *scroll=[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,320,76)];
        scroll.borderType=NSBezelBorder;scroll.hasVerticalScroller=YES;scroll.autohidesScrollers=YES;
        NSTextView *text=[[NSTextView alloc] initWithFrame:(NSRect){NSZeroPoint,scroll.contentSize}];
        text.editable=NO;text.selectable=YES;text.richText=NO;text.verticallyResizable=YES;
        text.autoresizingMask=NSViewWidthSizable;text.textContainer.widthTracksTextView=YES;
        text.font=[NSFont monospacedSystemFontOfSize:11 weight:NSFontWeightRegular];
        text.textContainerInset=NSMakeSize(4,5);
        text.accessibilityLabel=NSLocalizedString(@"Update details",nil);
        text.string=diagnostic;
        scroll.documentView=text;alert.accessoryView=scroll;
    }
    return alert;
}
- (void)updateNotice:(NSString *)title detail:(NSString *)detail {
    [NSApp activateIgnoringOtherApps:YES];
    [[self updateAlert:title detail:detail diagnostic:nil] runModal];
}
- (void)scheduleAutoUpdate {
    [self.autoUpdateTimer invalidate];self.autoUpdateTimer=nil;
    if(!self.autoUpdateEnabled||self.updating)return;
    // Only a prepared installation needs the two-second idle/safety checks.
    double delay=fmax(.01,self.autoUpdateNextCheck-CACurrentMediaTime());
    if(self.autoUpdateStage)delay=fmin(delay,2);
    self.autoUpdateTimer=[NSTimer timerWithTimeInterval:delay target:self selector:@selector(autoUpdateTick:) userInfo:nil repeats:NO];
    [[NSRunLoop mainRunLoop] addTimer:self.autoUpdateTimer forMode:NSRunLoopCommonModes];
}
- (void)setUpdateBusy:(BOOL)busy title:(NSString *)title {
    self.updating=busy;
    self.updateMenuItem.title=title?:NSLocalizedString(@"Check for Updates…", nil);
    self.updateMenuItem.action=busy?NULL:@selector(checkUpdate:);
    self.updateMenuItem.enabled=!busy;
    self.updateMenuItem.view.needsDisplay=YES;
    [self scheduleAutoUpdate];
}
- (void)updateFailed:(NSString *)title detail:(NSString *)detail diagnostic:(NSString *)diagnostic automatic:(BOOL)automatic {
    self.autoUpdateNextCheck=CACurrentMediaTime()+CB_AUTO_UPDATE_CHECK_SECONDS;
    [self setUpdateBusy:NO title:nil];self.autoUpdateIdleSince=-1;
    if(automatic)NSLog(@"Automatic update: %@ — %@",title,diagnostic?:detail?:@"");
    else {
        [NSApp activateIgnoringOtherApps:YES];
        [[self updateAlert:title detail:detail diagnostic:diagnostic] runModal];
    }
}
- (void)updateFailed:(NSString *)title detail:(NSString *)detail automatic:(BOOL)automatic {
    [self updateFailed:title detail:detail diagnostic:nil automatic:automatic];
}
- (void)discardUpdateStage:(NSString *)stage {
    NSString *script=CBUpdateScript(),*app=NSBundle.mainBundle.bundlePath;
    if(!script.length||!CBValidStage(stage,app))return;
    runUpdateTask(script,@[@"discard",app,stage,CBUpdatePID()],^(int status,NSString *output){
        if(status!=0)NSLog(@"Prepared update retained for recovery: %@",output);
    });
}
- (void)clearPreparedUpdate {
    NSString *stage=self.autoUpdateStage;self.autoUpdateStage=nil;self.autoUpdateTarget=nil;self.autoUpdatePreparedAt=0;self.autoUpdateIdleSince=-1;
    if(stage)[self discardUpdateStage:stage];
    if(!self.updating)[self setUpdateBusy:NO title:nil];
}
- (BOOL)automaticUpdateSafe {
    [self expireDeferredInput];
    BOOL pendingPresentation=self.enabled&&self.timeline.state!=nil;
    BOOL command=self.busy||self.pendingCommand!=nil||self.deferredOp!=nil||self.playbackRequest!=nil||
        self.timeline.pendingSeek||self.timeline.dragging||self.timeline.carouselTracking||self.timeline.carouselScrubbing;
    BOOL ui=self.updateMenuTracking||self.setupWizard.isRunning||NSApp.modalWindow!=nil;
    // A Safari window, a background YouTube tab or passive polling is not
    // Touch Bar use. Never make background discovery reset the idle dwell.
    return cb_auto_update_safe(self.autoUpdateEnabled,self.presented,self.panelAttached,pendingPresentation,command,ui);
}
- (void)startAutoUpdater {
    self.autoUpdateIdleSince=-1;
    self.autoUpdateNextCheck=CACurrentMediaTime()+CB_AUTO_UPDATE_INITIAL_SECONDS;
    [self scheduleAutoUpdate];
}
- (void)stopAutoUpdater {
    [self.autoUpdateTimer invalidate];self.autoUpdateTimer=nil;
    // Dead-owner stages are reclaimed under the mutation lock on next launch.
}
- (void)toggleAutoUpdate:(id)sender {
    if(!self.autoUpdateEnabled){
        NSAlert *alert=[NSAlert new];alert.messageText=NSLocalizedString(@"Enable Automatic Updates?", nil);
        alert.informativeText=NSLocalizedString(@"ChapterBar will download official releases from GitHub and install them when ChapterBar is not using the Touch Bar. The app uses an ad hoc signature, which does not independently verify the developer’s identity.", nil);
        [alert addButtonWithTitle:NSLocalizedString(@"Enable", nil)];[alert addButtonWithTitle:NSLocalizedString(@"Cancel", nil)];
        if([alert runModal]!=NSAlertFirstButtonReturn)return;
    }
    self.autoUpdateEnabled=!self.autoUpdateEnabled;
    [NSUserDefaults.standardUserDefaults setBool:self.autoUpdateEnabled forKey:@"autoUpdateEnabledV1"];
    self.autoUpdateMenuItem.state=self.autoUpdateEnabled?NSControlStateValueOn:NSControlStateValueOff;
    self.autoUpdateIdleSince=-1;self.autoUpdateNextCheck=CACurrentMediaTime();
    if(!self.autoUpdateEnabled)[self clearPreparedUpdate];
    [self scheduleAutoUpdate];
}
- (BOOL)confirmUpdate:(NSString *)target current:(NSString *)current {
    [NSApp activateIgnoringOtherApps:YES];
    NSAlert *alert=[NSAlert new];alert.messageText=[NSString stringWithFormat:NSLocalizedString(@"Update to ChapterBar v%@?", nil),target];
    alert.informativeText=[NSString stringWithFormat:NSLocalizedString(@"v%@ → v%@\nChapterBar will restart automatically.", nil),current,target];
    [alert addButtonWithTitle:NSLocalizedString(@"Update", nil)];[alert addButtonWithTitle:NSLocalizedString(@"Cancel", nil)];
    return [alert runModal]==NSAlertFirstButtonReturn;
}
- (void)applyPreparedStage:(NSString *)stage target:(NSString *)target automatic:(BOOL)automatic {
    NSString *current=CBUpdateVersion(),*app=NSBundle.mainBundle.bundlePath;
    if(!CBValidStage(stage,app)||!CBValidVersion(target)||[target compare:current options:NSNumericSearch]!=NSOrderedDescending){
        [self discardUpdateStage:stage];[self updateFailed:NSLocalizedString(@"Couldn’t Prepare Update", nil) detail:NSLocalizedString(@"The staged update is invalid.", nil) automatic:automatic];return;
    }
    if(automatic){
        NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
        [defaults setObject:target forKey:CBAutoTarget];
        [defaults setDouble:NSDate.date.timeIntervalSince1970+CB_AUTO_UPDATE_RETRY_SECONDS forKey:CBAutoRetry];
        [defaults synchronize];
    }
    NSString *helper=[stage stringByAppendingPathComponent:@"update.sh"];
    NSTask *task=[NSTask new];task.launchPath=@"/bin/bash";
    task.arguments=@[helper,@"apply",app,current,target,CBUpdatePID(),automatic?@"quiet":@"interactive"];
    NSString *log=[stage stringByAppendingPathComponent:@"update.log"];
    [NSFileManager.defaultManager createFileAtPath:log contents:nil attributes:@{NSFilePosixPermissions:@0600}];
    NSFileHandle *handle=[NSFileHandle fileHandleForWritingAtPath:log];
    if(handle){task.standardOutput=handle;task.standardError=handle;}
    NSError *error=nil;
    if(![task launchAndReturnError:&error]){
        [handle closeFile];[self discardUpdateStage:stage];
        [self updateFailed:NSLocalizedString(@"Couldn’t Start Update", nil) detail:error.localizedDescription automatic:automatic];return;
    }
    [handle closeFile];[self setUpdateBusy:YES title:NSLocalizedString(@"Preparing to Install…", nil)];
    NSString *receipt=[stage stringByAppendingPathComponent:@"apply-ready"];
    NSString *expected=[NSString stringWithFormat:@"%d\n%@\n",getpid(),target];
    double deadline=CACurrentMediaTime()+15;
    double preparedAt=self.autoUpdatePreparedAt;
    __block BOOL cancelled=NO,finished=NO,verificationStarted=NO;
    NSTimer *timer=[NSTimer timerWithTimeInterval:.1 repeats:YES block:^(NSTimer *timer){
        BOOL safe=!automatic||[self automaticUpdateSafe];
        if(automatic&&!cancelled&&!safe){
            cancelled=YES;self.autoUpdateDrainingPoll=NO;
            if(task.running)[task terminate];
        }
        NSString *value=[NSString stringWithContentsOfFile:receipt encoding:NSUTF8StringEncoding error:nil];
        if(!cancelled&&task.running&&[value isEqualToString:expected]){
            // No approval on a cached absence. Stop scheduling regular reads,
            // drain the current read, then obtain a fresh independent proof.
            if(automatic)self.autoUpdateDrainingPoll=YES;
            if(!verificationStarted&&(!automatic||cb_auto_update_can_approve(safe,self.polling))){
                verificationStarted=YES;
                NSUInteger activity=self.activityEpoch,presentation=self.presentationEpoch,command=self.commandEpoch;
                void (^approve)(BOOL)=^(BOOL idle){
                    if(finished||cancelled)return;
                    BOOL same=activity==self.activityEpoch&&presentation==self.presentationEpoch&&command==self.commandEpoch;
                    BOOL timely=task.running&&CACurrentMediaTime()<deadline&&
                        [[NSString stringWithContentsOfFile:receipt encoding:NSUTF8StringEncoding error:nil] isEqualToString:expected];
                    if(automatic&&!cb_auto_update_proof_valid([self automaticUpdateSafe],self.polling,idle,same,timely)){
                        cancelled=YES;self.autoUpdateDrainingPoll=NO;if(task.running)[task terminate];return;
                    }
                    if(!timely||!CBApproveUpdate(stage,expected)){
                        finished=YES;self.autoUpdateDrainingPoll=NO;
                        [timer invalidate];if(task.running)[task terminate];
                        [self updateFailed:NSLocalizedString(@"Couldn’t Hand Off Update", nil) detail:NSLocalizedString(@"ChapterBar couldn’t save the authorization to replace the app.", nil) automatic:automatic];return;
                    }
                    finished=YES;self.autoUpdateDrainingPoll=NO;
                    [timer invalidate];[NSApp terminate:nil];
                };
                if(automatic)[self verifyIdleForUpdate:approve];else approve(YES);
                if(finished)return;
            }
        }
        if(!task.running||CACurrentMediaTime()>=deadline){
            finished=YES;self.autoUpdateDrainingPoll=NO;
            [timer invalidate];BOOL stopped=!task.running;
            if(!stopped)[task terminate];
            if(cancelled){
                NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
                [defaults removeObjectForKey:CBAutoTarget];[defaults removeObjectForKey:CBAutoRetry];
                // The helper clears its unapproved handoff markers under
                // the mutation lock. Retain the verified download on cancel.
                BOOL reusable=stopped&&self.autoUpdateEnabled&&CBValidStage(stage,app)&&
                    cb_auto_update_stage_fresh(preparedAt,CACurrentMediaTime());
                for(NSString *marker in @[@"lock-ready",@"apply-ready",@"apply-go",@"transaction",@"ready",@"committed",@".apply-ready.tmp"]){
                    if([NSFileManager.defaultManager fileExistsAtPath:[stage stringByAppendingPathComponent:marker]])reusable=NO;
                }
                if(reusable){
                    self.autoUpdateStage=stage;self.autoUpdateTarget=target;self.autoUpdatePreparedAt=preparedAt;
                    NSLog(@"Automatic update postponed: verified download retained");
                }else{
                    if(stopped)[self discardUpdateStage:stage];
                    self.autoUpdateNextCheck=CACurrentMediaTime()+60;
                    NSLog(@"Automatic update postponed: will recheck release");
                }
                [self setUpdateBusy:NO title:nil];self.autoUpdateIdleSince=-1;
            }else{
                if(stopped)[self discardUpdateStage:stage];
                [self updateFailed:NSLocalizedString(@"Couldn’t Prepare Installation", nil)
                            detail:NSLocalizedString(@"The installer didn’t start. Check for updates again.",nil)
                        diagnostic:automatic?log:nil automatic:automatic];
            }
        }
    }];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
}
- (void)prepareUpdate:(NSString *)target current:(NSString *)current automatic:(BOOL)automatic {
    NSString *script=CBUpdateScript(),*app=NSBundle.mainBundle.bundlePath;
    [self setUpdateBusy:YES title:NSLocalizedString(@"Downloading and Verifying…", nil)];
    runUpdateTask(script,@[@"prepare",app,current,target,CBUpdatePID()],^(int result,NSString *stage){
        if(result!=0||!CBValidStage(stage,app)){
            NSString *summary=[stage containsString:@"Install to /Applications"]?
                NSLocalizedString(@"Make sure ChapterBar is in Applications and you can write to that folder.",nil):
                NSLocalizedString(@"The update couldn’t be prepared or verified. Your installed app hasn’t changed.",nil);
            [self updateFailed:NSLocalizedString(@"Couldn’t Prepare Update", nil) detail:summary
                    diagnostic:stage automatic:automatic];
            return;
        }
        if(automatic){
            if(!self.autoUpdateEnabled){[self discardUpdateStage:stage];[self setUpdateBusy:NO title:nil];return;}
            self.autoUpdateStage=stage;self.autoUpdateTarget=target;self.autoUpdatePreparedAt=CACurrentMediaTime();self.autoUpdateIdleSince=-1;
            [self setUpdateBusy:NO title:nil];NSLog(@"Automatic update %@ verified; awaiting idle",target);
        }else [self applyPreparedStage:stage target:target automatic:NO];
    });
}
- (void)performUpdateCheck:(BOOL)automatic {
    if(self.updating)return;
    NSString *script=CBUpdateScript(),*current=CBUpdateVersion();
    if(!script.length||!CBValidVersion(current)){[self updateFailed:NSLocalizedString(@"Couldn’t Check for Updates", nil) detail:NSLocalizedString(@"Please check your ChapterBar installation.", nil) automatic:automatic];return;}
    [self setUpdateBusy:YES title:NSLocalizedString(@"Checking for Updates…", nil)];
    self.autoUpdateNextCheck=CACurrentMediaTime()+CB_AUTO_UPDATE_CHECK_SECONDS;
    runUpdateTask(script,@[@"check",current],^(int status,NSString *output){
        if(status!=0||!CBValidVersion(output)){
            // Retain the verified download, but never approve it while
            // release metadata is unconfirmed. Retry independently of dwell.
            self.autoUpdateMetadataUnconfirmed=YES;
            [self updateFailed:NSLocalizedString(@"Couldn’t Check for Updates", nil)
                        detail:NSLocalizedString(@"ChapterBar couldn’t verify the latest release on GitHub. Try again later.",nil)
                    diagnostic:output automatic:automatic];
            self.autoUpdateNextCheck=CACurrentMediaTime()+CB_AUTO_UPDATE_METADATA_RETRY_SECONDS;
            [self scheduleAutoUpdate];
            return;
        }
        self.autoUpdateMetadataUnconfirmed=NO;
        NSComparisonResult comparison=[output compare:current options:NSNumericSearch];
        if(comparison==NSOrderedAscending){
            [self clearPreparedUpdate];[self updateFailed:NSLocalizedString(@"Couldn’t Verify Latest Version", nil) detail:[NSString stringWithFormat:NSLocalizedString(@"Installed: v%@. Server: v%@. The server returned an older version.", nil),current,output] automatic:automatic];return;
        }
        if(comparison==NSOrderedSame){
            [self clearPreparedUpdate];[self setUpdateBusy:NO title:nil];
            if(!automatic)[self updateNotice:NSLocalizedString(@"ChapterBar Is Up to Date", nil) detail:[NSString stringWithFormat:NSLocalizedString(@"Installed: v%@\nGitHub release: v%@", nil),current,output]];
            return;
        }
        if(self.autoUpdateStage&&(![self.autoUpdateTarget isEqualToString:output]||
            !cb_auto_update_stage_fresh(self.autoUpdatePreparedAt,CACurrentMediaTime())))[self clearPreparedUpdate];
        if(automatic){
            NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
            BOOL same=[[defaults stringForKey:CBAutoTarget] isEqualToString:output];
            if(!self.autoUpdateEnabled||!cb_auto_update_retry_allowed(same,[defaults doubleForKey:CBAutoRetry],NSDate.date.timeIntervalSince1970)){
                [self clearPreparedUpdate];[self setUpdateBusy:NO title:nil];return;
            }
            if(self.autoUpdateStage){[self setUpdateBusy:NO title:nil];return;}
        }else {
            if(![self confirmUpdate:output current:current]){[self setUpdateBusy:NO title:nil];return;}
            if(self.autoUpdateStage&&[self.autoUpdateTarget isEqualToString:output]){
                NSString *stage=self.autoUpdateStage;self.autoUpdateStage=nil;self.autoUpdateTarget=nil;
                [self applyPreparedStage:stage target:output automatic:NO];return;
            }
        }
        [self prepareUpdate:output current:current automatic:automatic];
    });
}
- (void)checkUpdate:(id)sender {
    if(self.updating)return;
    // Manual check always asks GitHub even if an earlier version is staged.
    [self performUpdateCheck:NO];
}
- (void)evaluateAutoUpdate {
    if(!self.autoUpdateEnabled||self.updating)return;
    double now=CACurrentMediaTime();
    if(self.autoUpdateStage){
        if(!cb_auto_update_stage_fresh(self.autoUpdatePreparedAt,now)){[self clearPreparedUpdate];self.autoUpdateNextCheck=now;return;}
        // Continue checking while waiting for a safe restart so the staged
        // version cannot indefinitely hide a newer release.
        if(now>=self.autoUpdateNextCheck){[self performUpdateCheck:YES];return;}
        if(self.autoUpdateMetadataUnconfirmed)return;
        double since=self.autoUpdateIdleSince;BOOL ready=cb_auto_update_idle(&since,now,[self automaticUpdateSafe]);self.autoUpdateIdleSince=since;
        if(ready){
            NSString *stage=self.autoUpdateStage,*target=self.autoUpdateTarget;
            self.autoUpdateStage=nil;self.autoUpdateTarget=nil;
            [self applyPreparedStage:stage target:target automatic:YES];
        }
    }else if(now>=self.autoUpdateNextCheck){[self performUpdateCheck:YES];}
}
- (void)autoUpdateTick:(id)sender {
    [self evaluateAutoUpdate];
    [self scheduleAutoUpdate];
}
@end
