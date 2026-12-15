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
- (void)updateNotice:(NSString *)title detail:(NSString *)detail {
    [NSApp activateIgnoringOtherApps:YES];
    NSAlert *alert=[NSAlert new];alert.messageText=title;alert.informativeText=detail?:@"";
    [alert addButtonWithTitle:@"확인"];[alert runModal];
}
- (void)setUpdateBusy:(BOOL)busy title:(NSString *)title {
    self.updating=busy;
    self.updateMenuItem.title=title?:@"업데이트 확인…";
    self.updateMenuItem.action=busy?NULL:@selector(checkUpdate:);
    self.updateMenuItem.enabled=!busy;
}
- (void)updateFailed:(NSString *)title detail:(NSString *)detail automatic:(BOOL)automatic {
    [self setUpdateBusy:NO title:nil];self.autoUpdateIdleSince=-1;
    self.autoUpdateNextCheck=CACurrentMediaTime()+CB_AUTO_UPDATE_CHECK_SECONDS;
    if(automatic)NSLog(@"Automatic update: %@ — %@",title,detail?:@"");
    else [self updateNotice:title detail:detail];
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
    [self.autoUpdateTimer invalidate];self.autoUpdateIdleSince=-1;
    self.autoUpdateNextCheck=CACurrentMediaTime()+CB_AUTO_UPDATE_INITIAL_SECONDS;
    self.autoUpdateTimer=[NSTimer timerWithTimeInterval:2 target:self selector:@selector(autoUpdateTick:) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:self.autoUpdateTimer forMode:NSRunLoopCommonModes];
}
- (void)stopAutoUpdater {
    [self.autoUpdateTimer invalidate];self.autoUpdateTimer=nil;
    // Dead-owner stages are reclaimed under the mutation lock on next launch.
}
- (void)toggleAutoUpdate:(id)sender {
    if(!self.autoUpdateEnabled){
        NSAlert *alert=[NSAlert new];alert.messageText=@"자동 업데이트 활성화";
        alert.informativeText=@"공식 GitHub 릴리스를 자동 다운로드하고 ChapterBar가 Touch Bar를 사용하지 않을 때 설치합니다. 현재 ad-hoc 배포는 독립적인 개발자 신원 인증을 제공하지 않습니다.";
        [alert addButtonWithTitle:@"활성화"];[alert addButtonWithTitle:@"취소"];
        if([alert runModal]!=NSAlertFirstButtonReturn)return;
    }
    self.autoUpdateEnabled=!self.autoUpdateEnabled;
    [NSUserDefaults.standardUserDefaults setBool:self.autoUpdateEnabled forKey:@"autoUpdateEnabledV1"];
    self.autoUpdateMenuItem.state=self.autoUpdateEnabled?NSControlStateValueOn:NSControlStateValueOff;
    self.autoUpdateIdleSince=-1;self.autoUpdateNextCheck=CACurrentMediaTime();
    if(!self.autoUpdateEnabled)[self clearPreparedUpdate];
}
- (BOOL)confirmUpdate:(NSString *)target current:(NSString *)current {
    [NSApp activateIgnoringOtherApps:YES];
    NSAlert *alert=[NSAlert new];alert.messageText=[NSString stringWithFormat:@"ChapterBar v%@ 업데이트",target];
    alert.informativeText=[NSString stringWithFormat:@"v%@ → v%@\n앱을 자동으로 재시작합니다.",current,target];
    [alert addButtonWithTitle:@"업데이트"];[alert addButtonWithTitle:@"취소"];
    return [alert runModal]==NSAlertFirstButtonReturn;
}
- (void)applyPreparedStage:(NSString *)stage target:(NSString *)target automatic:(BOOL)automatic {
    NSString *current=CBUpdateVersion(),*app=NSBundle.mainBundle.bundlePath;
    if(!CBValidStage(stage,app)||!CBValidVersion(target)||[target compare:current options:NSNumericSearch]!=NSOrderedDescending){
        [self discardUpdateStage:stage];[self updateFailed:@"업데이트 준비 실패" detail:@"유효하지 않은 설치 준비 상태" automatic:automatic];return;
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
        [self updateFailed:@"업데이트 시작 실패" detail:error.localizedDescription automatic:automatic];return;
    }
    [handle closeFile];[self setUpdateBusy:YES title:@"업데이트 적용 준비 중…"];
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
                        [self updateFailed:@"업데이트 인계 실패" detail:@"교체 승인 기록을 생성하지 못했습니다." automatic:automatic];return;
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
                [self updateFailed:@"업데이트 적용 준비 실패" detail:log automatic:automatic];
            }
        }
    }];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
}
- (void)prepareUpdate:(NSString *)target current:(NSString *)current automatic:(BOOL)automatic {
    NSString *script=CBUpdateScript(),*app=NSBundle.mainBundle.bundlePath;
    [self setUpdateBusy:YES title:@"다운로드 및 검증 중…"];
    runUpdateTask(script,@[@"prepare",app,current,target,CBUpdatePID()],^(int result,NSString *stage){
        if(result!=0||!CBValidStage(stage,app)){[self updateFailed:@"업데이트 준비 실패" detail:stage automatic:automatic];return;}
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
    if(!script.length||!CBValidVersion(current)){[self updateFailed:@"업데이트 확인 실패" detail:@"설치 파일을 다시 확인해 주세요." automatic:automatic];return;}
    [self setUpdateBusy:YES title:@"업데이트 확인 중…"];
    self.autoUpdateNextCheck=CACurrentMediaTime()+CB_AUTO_UPDATE_CHECK_SECONDS;
    runUpdateTask(script,@[@"check",current],^(int status,NSString *output){
        if(status!=0||!CBValidVersion(output)){
            // Retain the verified download, but never approve it while
            // release metadata is unconfirmed. Retry independently of dwell.
            self.autoUpdateMetadataUnconfirmed=YES;
            [self updateFailed:@"업데이트 확인 실패" detail:output automatic:automatic];
            self.autoUpdateNextCheck=CACurrentMediaTime()+CB_AUTO_UPDATE_METADATA_RETRY_SECONDS;
            return;
        }
        self.autoUpdateMetadataUnconfirmed=NO;
        NSComparisonResult comparison=[output compare:current options:NSNumericSearch];
        if(comparison==NSOrderedAscending){
            [self clearPreparedUpdate];[self updateFailed:@"최신 버전 확인 실패" detail:[NSString stringWithFormat:@"설치: v%@ / 서버: v%@. 서버 응답이 이전 버전입니다.",current,output] automatic:automatic];return;
        }
        if(comparison==NSOrderedSame){
            [self clearPreparedUpdate];[self setUpdateBusy:NO title:nil];
            if(!automatic)[self updateNotice:@"현재 최신 버전입니다" detail:[NSString stringWithFormat:@"설치: v%@\nGitHub 릴리스: v%@",current,output]];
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
- (void)autoUpdateTick:(id)sender {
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
@end
