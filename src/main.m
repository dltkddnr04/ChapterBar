#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <AVKit/AVKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>
#import "interaction.h"
#import "adaptive_touch.h"
#import "state_validation.h"
#import "setup_wizard.h"
#import "safari_transport.h"
#import "timeline.h"
#import "platform.h"
#import "request_state.h"
#import "update_task.h"
#import <ImageIO/ImageIO.h>
#import <sys/file.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>

static NSString *const itemID=@"local.touchbarchapters.timeline";
static NSString *const trayID=@"local.touchbarchapters.tray";
static id CBDecodeReply(NSString *text){
    if(!text.length||text.length>4*1024*1024)return nil;
    NSData *data=[text dataUsingEncoding:NSUTF8StringEncoding];
    if(!data||data.length>4*1024*1024)return nil;
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}


// Default on verified Apple-silicon architecture; opt out with --show-close-box.
// Restricted to Apple silicon, whose Touch Bar Macs have a physical Escape key.
// Monochrome area heatmap, two chapters and enlarged playhead.
// Compact menu-bar spacing; preserve a circular 5.25 pt playhead.
static NSImage *chapterBarStatusImage(BOOL enabled){
    NSImage *image=[NSImage imageWithSize:NSMakeSize(24,18) flipped:NO drawingHandler:^BOOL(NSRect rect){
        [NSGraphicsContext saveGraphicsState];
        NSAffineTransform *transform=[NSAffineTransform transform];
        NSAffineTransformStruct matrix={.m11=2.0/3.0,.m12=0,.m21=0,.m22=-.75,.tX=0,.tY=18};
        transform.transformStruct=matrix;[transform concat];
        CGFloat alpha=enabled?1:.35;
        [[NSColor colorWithWhite:0 alpha:alpha] setFill];
        NSBezierPath *heat=[NSBezierPath bezierPath];
        [heat moveToPoint:NSMakePoint(1,11)];
        [heat curveToPoint:NSMakePoint(8,5) controlPoint1:NSMakePoint(4,11) controlPoint2:NSMakePoint(4,5)];
        [heat curveToPoint:NSMakePoint(13,5) controlPoint1:NSMakePoint(12,5) controlPoint2:NSMakePoint(11,8)];
        [heat curveToPoint:NSMakePoint(18,2) controlPoint1:NSMakePoint(15,2) controlPoint2:NSMakePoint(16,0)];
        [heat curveToPoint:NSMakePoint(23.6667,8) controlPoint1:NSMakePoint(20,4) controlPoint2:NSMakePoint(21,8)];
        [heat curveToPoint:NSMakePoint(30,3) controlPoint1:NSMakePoint(26.3334,8) controlPoint2:NSMakePoint(28,2)];
        [heat curveToPoint:NSMakePoint(35,10) controlPoint1:NSMakePoint(32,4) controlPoint2:NSMakePoint(33,9)];
        [heat lineToPoint:NSMakePoint(35,12)];[heat lineToPoint:NSMakePoint(1,12)];[heat closePath];
        [NSGraphicsContext saveGraphicsState];
        NSBezierPath *mask=[NSBezierPath bezierPath];
        [mask appendBezierPathWithRect:NSMakeRect(1,0,21.1667,12)];
        [mask appendBezierPathWithRect:NSMakeRect(25.1667,0,9.8333,12)];
        [mask addClip];[heat fill];[NSGraphicsContext restoreGraphicsState];
        [[NSColor colorWithWhite:0 alpha:alpha*.45] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1,16,21.1667,2.5) xRadius:1.25 yRadius:1.25] fill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(25.1667,16,9.8333,2.5) xRadius:1.25 yRadius:1.25] fill];
        if(enabled){
            [[NSColor blackColor] setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1,16,11.3333,2.5) xRadius:1.25 yRadius:1.25] fill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(8.3958,13.75,7.875,7)] fill];
        }
        [NSGraphicsContext restoreGraphicsState];
        return YES;
    }];
    image.template=YES;
    return image;
}
// Run only the updater bundled in the current signed app, with separate argv
// (never a shell command assembled from a remote release response).
@interface Delegate : NSObject <NSApplicationDelegate, NSMenuDelegate>
@property(strong) Timeline *timeline;
@property(strong) NSTouchBar *bar;
@property(strong) NSButton *playButton;
@property(strong) NSView *nativeButtonOwner;
@property(strong) NSImage *playIcon,*pauseIcon;
@property NSInteger lastPlaybackIcon;
@property NSUInteger commandEpoch, presentationEpoch;
@property(strong) NSCustomTouchBarItem *tray;
@property(strong) NSStatusItem *status;
@property(strong) NSMenuItem *modeMenuItem,*reopenMenuItem,*updateMenuItem;
@property BOOL updating;
@property(strong) CBSetupWizard *setupWizard;
@property(strong) NSTimer *timer;
@property(strong) NSString *stateJS,*scrubJS,*combinedJS;
@property double lastPollAt,lastFullPollAt,targetUncertainSince;
@property double lastPreviewAt,lastPreviewTarget;
@property(copy) NSString *lastPreviewGesture;
@property CBTargetState targetState;
@property(readonly) BOOL targetUncertain;
@property BOOL presented, enabled;
@property CBRequestState requestState;
@property(readonly) BOOL polling,busy;
@property BOOL panelAttached;
@property double lastShowAt;
@property unsigned int presentationRetries;
@property int instanceFD;
@property BOOL emptyEscapeConfigured;
@property double reopenNotBefore, bridgeRetryAt;
@property unsigned int bridgeFailures;
@property(copy) dispatch_block_t pendingCommand;
@property(copy) NSString *lastStateKey;
@property(strong) dispatch_queue_t queue;
@end
@implementation Delegate
- (BOOL)polling{return cb_request_polling(self.requestState);}
- (BOOL)busy{return cb_request_busy(self.requestState);}
- (BOOL)targetUncertain{return self.targetState==CB_TARGET_UNCERTAIN;}
- (NSString *)versionLabel {
    NSString *version=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return version.length?[NSString stringWithFormat:@"ChapterBar v%@",version]:@"ChapterBar";
}
- (void)updateNotice:(NSString *)title detail:(NSString *)detail {
    [NSApp activateIgnoringOtherApps:YES];
    NSAlert *alert=[NSAlert new];alert.messageText=title;alert.informativeText=detail?:@"";
    [alert addButtonWithTitle:@"확인"];[alert runModal];
}
- (void)setUpdateBusy:(BOOL)busy title:(NSString *)title {
    self.updating=busy;self.updateMenuItem.title=title?:@"업데이트 확인…";
    self.updateMenuItem.action=busy?NULL:@selector(checkUpdate:);
    self.updateMenuItem.enabled=!busy;
}
- (void)checkUpdate:(id)sender {
    if(self.updating)return;
    NSString *script=[NSBundle.mainBundle pathForResource:@"update" ofType:@"sh"];
    NSString *current=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    NSString *app=NSBundle.mainBundle.bundlePath;
    if(!script.length||!current.length){[self updateNotice:@"업데이트 확인 실패" detail:@"설치 파일을 다시 확인해 주세요."];return;}
    [self setUpdateBusy:YES title:@"업데이트 확인 중…"];
    runUpdateTask(script,@[@"check"],^(int status,NSString *output){
        NSRegularExpression *version=[NSRegularExpression regularExpressionWithPattern:@"^[0-9]+\\.[0-9]+\\.[0-9]+$" options:0 error:nil];
        if(status!=0||![version numberOfMatchesInString:output options:0 range:NSMakeRange(0,output.length)]){
            [self setUpdateBusy:NO title:nil];[self updateNotice:@"업데이트 확인 실패" detail:output];return;
        }
        if([output compare:current options:NSNumericSearch]!=NSOrderedDescending){
            [self setUpdateBusy:NO title:nil];[self updateNotice:@"현재 최신 버전입니다" detail:[self versionLabel]];return;
        }
        [NSApp activateIgnoringOtherApps:YES];
        NSAlert *alert=[NSAlert new];alert.messageText=[NSString stringWithFormat:@"ChapterBar v%@ 업데이트",output];
        alert.informativeText=[NSString stringWithFormat:@"v%@ → v%@\n앱을 자동으로 재시작합니다.",current,output];
        [alert addButtonWithTitle:@"업데이트"];[alert addButtonWithTitle:@"취소"];
        if([alert runModal]!=NSAlertFirstButtonReturn){[self setUpdateBusy:NO title:nil];return;}
        [self setUpdateBusy:YES title:@"다운로드 및 검증 중…"];
        runUpdateTask(script,@[@"prepare",app,current,output],^(int result,NSString *stage){
            NSString *parent=app.stringByDeletingLastPathComponent;
            NSString *expected=[parent stringByAppendingPathComponent:@".chapterbar-update."];
            NSString *helper=[stage stringByAppendingPathComponent:@"update.sh"];
            if(result!=0||![stage hasPrefix:expected]||![NSFileManager.defaultManager fileExistsAtPath:helper]){
                [self setUpdateBusy:NO title:nil];[self updateNotice:@"업데이트 준비 실패" detail:stage];return;
            }
            // The copied helper is outside the app bundle and survives its replacement.
            NSTask *task=[NSTask new];task.launchPath=@"/bin/bash";
            task.arguments=@[helper,@"apply",app,current,output,[NSString stringWithFormat:@"%d",NSProcessInfo.processInfo.processIdentifier]];
            NSString *log=[stage stringByAppendingPathComponent:@"update.log"];
            [NSFileManager.defaultManager createFileAtPath:log contents:nil attributes:@{NSFilePosixPermissions:@0600}];
            NSFileHandle *handle=[NSFileHandle fileHandleForWritingAtPath:log];
            if(handle){task.standardOutput=handle;task.standardError=handle;}
            NSError *error=nil;
            if(![task launchAndReturnError:&error]){
                [handle closeFile];[self setUpdateBusy:NO title:nil];[self updateNotice:@"업데이트 시작 실패" detail:error.localizedDescription];return;
            }
            [handle closeFile];
            [NSApp terminate:nil];
        });
    });
}
- (void)resetTouchLearning:(id)sender {[self.timeline resetTouchLearning];}
- (void)showSetup:(id)sender {
    if(!self.setupWizard)self.setupWizard=[[CBSetupWizard alloc] initWithQueue:self.queue];
    [self invalidatePresentation];[self.setupWizard show];
}
- (void)updateStatusMenu {
    // enabled is the user's auto-display preference, not the unreliable cached
    // private modal visibility. Keep explicit recovery available while enabled.
    self.modeMenuItem.title=self.enabled?@"순정 Touch Bar로 돌아가기":@"ChapterBar 활성화";
    self.modeMenuItem.action=self.enabled?@selector(returnToSystem:):@selector(toggle:);
    self.reopenMenuItem.hidden=!self.enabled;
}
- (void)menuNeedsUpdate:(NSMenu *)menu {
    if(menu==self.status.menu){[self.timeline expireTouchLearning];[self updateStatusMenu];}
}
- (void)updateStatusIcon {
    NSStatusBarButton *button=self.status.button;
    NSString *label=[NSString stringWithFormat:@"%@ — %@",[self versionLabel],self.enabled?@"On":@"Off"];
    button.title=@"";button.imagePosition=NSImageOnly;
    button.image=chapterBarStatusImage(self.enabled);
    button.toolTip=label;button.accessibilityLabel=label;
    [self updateStatusMenu];
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    self.instanceFD=-1;
    NSString *dir=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/ChapterBar"];
    if(![NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil]){[NSApp terminate:nil];return;}
    self.instanceFD=open([[dir stringByAppendingPathComponent:@"instance.lock"] fileSystemRepresentation],O_CREAT|O_RDWR|O_NOFOLLOW|O_CLOEXEC,0600);
    if(self.instanceFD<0||flock(self.instanceFD,LOCK_EX|LOCK_NB)!=0){if(self.instanceFD>=0)close(self.instanceFD);self.instanceFD=-1;[NSApp terminate:nil];return;}
    self.queue=dispatch_queue_create("local.touchbarchapters.safari",DISPATCH_QUEUE_SERIAL);
    self.stateJS=[NSString stringWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"state" withExtension:@"js"] encoding:NSUTF8StringEncoding error:nil];
    self.scrubJS=[NSString stringWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"scrub" withExtension:@"js"] encoding:NSUTF8StringEncoding error:nil];
    self.combinedJS=[NSString stringWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"combined" withExtension:@"js"] encoding:NSUTF8StringEncoding error:nil];
    if(!self.stateJS.length||!self.scrubJS.length||!self.combinedJS.length){NSLog(@"Missing bridge JS; rebuild the application");[NSApp terminate:nil];return;}
    self.enabled=YES;self.timeline=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    self.timeline.allowedTouchTypes=NSTouchTypeMaskDirect;
    __weak Delegate *weakSelf=self;self.timeline.command=^(NSString *op,double t,NSString *gesture){[weakSelf send:op time:t gesture:gesture];};
    self.bar=[NSTouchBar new]; NSCustomTouchBarItem *item=[[NSCustomTouchBarItem alloc] initWithIdentifier:itemID];
    // Use AVKit's own private button factory, retaining the originating scrubber.
    if(![NSProcessInfo.processInfo.arguments containsObject:@"--appkit-button"]){ @try {
        dlopen("/System/Library/Frameworks/AVKit.framework/AVKit",RTLD_LAZY|RTLD_LOCAL);
        Class cls=NSClassFromString(@"AVTouchBarScrubber");SEL make=NSSelectorFromString(@"_makePlayButton");
        if(cls){self.nativeButtonOwner=[[cls alloc] initWithFrame:NSMakeRect(0,0,555,30)];
            if([self.nativeButtonOwner respondsToSelector:make]){
                id native=CBObjectCall(self.nativeButtonOwner,make);
                if([native isKindOfClass:NSButton.class]){
                    self.playButton=native;[self.playButton removeFromSuperview];
                    for(NSString *binding in @[@"value",@"enabled",@"target",@"argument",@"image",@"alternateImage",@"state",@"objectValue"]){if([self.playButton infoForBinding:binding])[self.playButton unbind:binding];}
                    self.playButton.target=self;self.playButton.action=@selector(togglePlayback:);
                    NSLog(@"play button: AVKit factory %@",NSStringFromClass(self.playButton.class));
                }
            }
        }
    }@catch(NSException *e){NSLog(@"AVKit button factory failed: %@",e);self.playButton=nil;self.nativeButtonOwner=nil;} }
    if(!self.playButton){self.playButton=[NSButton buttonWithImage:[NSImage imageNamed:NSImageNameTouchBarPlayTemplate] target:self action:@selector(togglePlayback:)];self.playButton.bordered=YES;NSLog(@"play button: AppKit fallback (not original AVKit)");}
    // Keep the AVKit-created button/bezel, but make Safari state the only
    // authority for the icon, independent of the NSButton cell toggle state.
    self.playIcon=[NSImage imageNamed:NSImageNameTouchBarPlayTemplate];
    self.pauseIcon=[NSImage imageNamed:NSImageNameTouchBarPauseTemplate];
    if(@available(macOS 11.0,*)){
        if(!self.playIcon)self.playIcon=[NSImage imageWithSystemSymbolName:@"play.fill" accessibilityDescription:@"Play"];
        if(!self.pauseIcon)self.pauseIcon=[NSImage imageWithSystemSymbolName:@"pause.fill" accessibilityDescription:@"Pause"];
    }
    [self.playButton setButtonType:NSButtonTypeMomentaryPushIn];
    self.playButton.imagePosition=NSImageOnly;
    self.playButton.state=NSControlStateValueOff;
    self.lastPlaybackIcon=-1;
    NSLog(@"play icon assets: play=%@ pause=%@",self.playIcon?@"available":@"missing",self.pauseIcon?@"available":@"missing");
    self.playButton.enabled=NO;
    self.playButton.accessibilityLabel=@"Play";
    PlaybackPanel *panel=[[PlaybackPanel alloc] initWithFrame:NSMakeRect(0,0,600,30)];
    panel.widthBudget=600;
    panel.attachmentChanged=^(BOOL attached){Delegate *d=weakSelf;if(d){d.panelAttached=attached;if(!attached){d.lastShowAt=CACurrentMediaTime();[d.timeline stopTimeFadeTimer];}}};
    panel.button=self.playButton;panel.timeline=self.timeline;
    // The panel owns frame layout. Never let the standalone button's fitting size
    // compete with the timeline at NSTouchBar's item level.
    self.playButton.translatesAutoresizingMaskIntoConstraints=YES;
    self.timeline.translatesAutoresizingMaskIntoConstraints=YES;
    [panel addSubview:self.playButton];[panel addSubview:self.timeline];
    [panel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [panel setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    panel.needsLayout=YES;[panel layoutSubtreeIfNeeded];
    item.view=panel;item.visibilityPriority=NSTouchBarItemPriorityHigh;
    self.bar.templateItems=[NSSet setWithObject:item];self.bar.defaultItemIdentifiers=@[itemID];
    if(closeExperimentRequested())self.emptyEscapeConfigured=configureEmptyEscape(self.bar);
    else if([NSProcessInfo.processInfo.arguments containsObject:@"--experimental-hide-close-box"])NSLog(@"close experiment: disabled (architecture or explicit show-close-box)");
    panel.baseWidthBudget=preferredPanelWidth(self.emptyEscapeConfigured);
    panel.widthBudget=panel.baseWidthBudget;
    panel.compactInsetsEnabled=self.emptyEscapeConfigured&&panel.baseWidthBudget==676.0&&![NSProcessInfo.processInfo.arguments containsObject:@"--legacy-outer-margins"];
    for(NSString *arg in NSProcessInfo.processInfo.arguments)if([arg hasPrefix:@"--panel-width="])panel.compactInsetsEnabled=NO;
    [panel invalidateIntrinsicContentSize];
    [panel setFrameSize:NSMakeSize(panel.widthBudget,30)];
    [panel layoutSubtreeIfNeeded];
    NSLog(@"panel budget: %.1f (empty escape=%d)",panel.widthBudget,self.emptyEscapeConfigured);
    self.status=[NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];[self updateStatusIcon];
    NSMenu *menu=[NSMenu new];menu.delegate=self;
    NSMenuItem *versionItem=[[NSMenuItem alloc] initWithTitle:[self versionLabel] action:NULL keyEquivalent:@""];
    versionItem.enabled=NO;[menu addItem:versionItem];
    self.updateMenuItem=[[NSMenuItem alloc] initWithTitle:@"업데이트 확인…" action:@selector(checkUpdate:) keyEquivalent:@""];
    self.updateMenuItem.target=self;[menu addItem:self.updateMenuItem];
    NSMenuItem *setupItem=[[NSMenuItem alloc] initWithTitle:@"Safari 연결 설정…" action:@selector(showSetup:) keyEquivalent:@""];setupItem.target=self;[menu addItem:setupItem];
    NSMenuItem *resetTouch=[[NSMenuItem alloc] initWithTitle:@"터치 학습 초기화" action:@selector(resetTouchLearning:) keyEquivalent:@""];resetTouch.target=self;[menu addItem:resetTouch];[menu addItem:NSMenuItem.separatorItem];
    self.modeMenuItem=[[NSMenuItem alloc] initWithTitle:@"" action:@selector(toggle:) keyEquivalent:@""];
    self.modeMenuItem.target=self;[menu addItem:self.modeMenuItem];
    self.reopenMenuItem=[[NSMenuItem alloc] initWithTitle:@"Touch Bar 다시 열기" action:@selector(manual:) keyEquivalent:@""];
    self.reopenMenuItem.target=self;[menu addItem:self.reopenMenuItem];
    NSMenuItem *quitItem=[[NSMenuItem alloc] initWithTitle:@"ChapterBar 종료" action:@selector(quit:) keyEquivalent:@""];
    quitItem.target=self;[menu addItem:quitItem];
    self.status.menu=menu;[self updateStatusMenu];
    CBCloseBox(!self.emptyEscapeConfigured||[NSProcessInfo.processInfo.arguments containsObject:@"--show-close-box"]);
    BOOL showTray=[NSProcessInfo.processInfo.arguments containsObject:@"--show-tray"]||[NSProcessInfo.processInfo.arguments containsObject:@"--keep-tray-link"];
    if(showTray){self.tray=[[NSCustomTouchBarItem alloc] initWithIdentifier:trayID];self.tray.view=[NSButton buttonWithTitle:@"CB" target:self action:@selector(manual:)];if(CBVoidCall(NSTouchBarItem.class,NSSelectorFromString(@"addSystemTrayItem:"),@[self.tray]))CBTrayPresence(trayID,YES);else self.tray=nil;}
    else CBTrayPresence(trayID,NO);
    self.timer=[NSTimer timerWithTimeInterval:(1.0/60.0) target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(frontApplicationChanged:) name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(activeSpaceChanged:) name:NSWorkspaceActiveSpaceDidChangeNotification object:nil];
    if([NSProcessInfo.processInfo.arguments containsObject:@"--setup"])[self showSetup:nil];
    NSString *recoveryScript=[NSBundle.mainBundle pathForResource:@"update" ofType:@"sh"];
    if(recoveryScript.length)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{runUpdateTask(recoveryScript,@[@"recover",NSBundle.mainBundle.bundlePath,[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"],[NSString stringWithFormat:@"%d",getpid()]],^(int status,NSString *output){if(status!=0&&output.length)NSLog(@"Update recovery: %@",output);});});
    NSArray *args=NSProcessInfo.processInfo.arguments;NSUInteger readyIndex=[args indexOfObject:@"--update-ready"];
    if(readyIndex!=NSNotFound&&readyIndex+1<args.count){
        NSString *stage=[args[readyIndex+1] stringByStandardizingPath],*parent=NSBundle.mainBundle.bundlePath.stringByDeletingLastPathComponent;
        struct stat st={0};
        if([stage.stringByDeletingLastPathComponent isEqualToString:parent]&&[stage.lastPathComponent hasPrefix:@".chapterbar-update."]&&lstat(stage.fileSystemRepresentation,&st)==0&&S_ISDIR(st.st_mode)&&st.st_uid==getuid()){
            NSString *marker=[stage stringByAppendingPathComponent:@"ready"];
            int fd=open(marker.fileSystemRepresentation,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW,0600);
            if(fd>=0){NSString *ready=[NSString stringWithFormat:@"%@\n%d",[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"],getpid()];const char *value=ready.UTF8String;if(value)write(fd,value,strlen(value));close(fd);}
        }
    }
}
- (BOOL)safariFront {return [NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier isEqualToString:@"com.apple.Safari"];}
- (void)restoreTray {if(self.tray)CBTrayPresence(trayID,YES);}
- (void)show {
    double now=CACurrentMediaTime();
    if(now<self.reopenNotBefore)return;
    if(tb_presentation_retry(self.presented,self.panelAttached,self.busy||self.timeline.dragging,now-self.lastShowAt,self.presentationRetries)){
        self.presentationRetries++;[self dismissModal];self.reopenNotBefore=now+.12;return;
    }
    if(self.presented)return;self.lastShowAt=now;
    NSArray *args=NSProcessInfo.processInfo.arguments;
    BOOL legacy=(![args containsObject:@"--experimental-placement"]&&!self.emptyEscapeConfigured)||[args containsObject:@"--legacy-modal"],showClose=!self.emptyEscapeConfigured||[args containsObject:@"--show-close-box"];
    if(!legacy&&!showClose){
        CBCloseBox(NO);
        NSString *link=[args containsObject:@"--keep-tray-link"]&&self.tray?trayID:nil;
        for(NSString *name in @[@"presentSystemModalTouchBar:placement:systemTrayItemIdentifier:",@"presentSystemModalFunctionBar:placement:systemTrayItemIdentifier:"])
            if(CBModalPlacement(NSTouchBar.class,NSSelectorFromString(name),self.bar,link)){self.presented=YES;return;}
    }
    CBCloseBox(showClose);
    for(NSString *name in @[@"presentSystemModalTouchBar:systemTrayItemIdentifier:",@"presentSystemModalFunctionBar:systemTrayItemIdentifier:"])
        if(CBVoidCall(NSTouchBar.class,NSSelectorFromString(name),@[self.bar,self.tray?trayID:NSNull.null])){self.presented=YES;return;}
    NSLog(@"System modal API unavailable");self.enabled=NO;[self updateStatusIcon];
}
- (void)hide {
    if(!self.presented)return;[self dismissModal];
}
- (void)dismissModal {
    [self.timeline cancelInput];for(NSString *name in @[@"dismissSystemModalTouchBar:",@"dismissSystemModalFunctionBar:"]){SEL s=NSSelectorFromString(name);if(CBVoidCall(NSTouchBar.class,s,@[self.bar]))break;}self.presented=NO;[self restoreTray];
}
// Focus/enable transitions invalidate any outstanding sample without losing the
// in-flight command's completion (which independently owns the busy flag).
- (void)invalidatePresentation {
    BOOL hadTarget=self.timeline.state!=nil||self.presented||self.targetUncertain;
    self.presentationRetries=0;self.presentationEpoch++;self.pendingCommand=nil;self.lastPollAt=0;self.lastFullPollAt=0;
    // Cancel input without dispatching a command to a departing document.
    self.targetState=cb_target_transition(self.targetState,CB_TARGET_LOST);[self.timeline clearState];self.lastStateKey=nil;
    if(hadTarget)[self dismissModal];
    self.targetState=cb_target_transition(self.targetState,CB_TARGET_INVALIDATE);self.targetUncertainSince=0;
    [self updatePlaybackButton];
}
- (void)activeSpaceChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(),^{
        if(!self.enabled||self.setupWizard.isRunning)return;
        NSLog(@"Safari Space changed: invalidate presentation and target");
        BOOL hadTarget=self.timeline.state!=nil||self.presented||self.targetUncertain;
        [self invalidatePresentation];
        if(!hadTarget)[self dismissModal];
        [self resetBridgeBackoff];
        self.reopenNotBefore=fmax(self.reopenNotBefore,CACurrentMediaTime()+.20);
    });
}
- (void)acceptSafariState:(NSDictionary *)obj {
    NSDictionary *old=self.timeline.state;
    // The private modal API reports a request, not actual visibility.
    // Fullscreen changes and tab reactivation can dismiss the modal without
    // changing our cached flag. Re-arm once per observed context transition.
    BOOL sameDocument=[old[@"documentToken"] isEqual:obj[@"documentToken"]];
    BOOL sameMode=[old[@"fullscreenTarget"] isEqual:obj[@"fullscreenTarget"]];
    BOOL sameRevision=[old[@"presentationRevision"] isEqual:obj[@"presentationRevision"]];
    if(tb_rearm_presentation(old!=nil,sameDocument,sameMode,sameRevision,self.targetUncertain)){
        NSLog(@"Safari presentation context changed: doc=%d mode=%d revision=%d",sameDocument,sameMode,sameRevision);
        self.presentationRetries=0;self.presentationEpoch++;self.pendingCommand=nil;self.targetState=cb_target_transition(self.targetState,CB_TARGET_LOST);
        [self dismissModal];[self.timeline clearPending];
        self.reopenNotBefore=fmax(self.reopenNotBefore,CACurrentMediaTime()+.12);
    }
    self.targetUncertainSince=0;
    [self.timeline acceptState:obj];self.targetState=cb_target_transition(self.targetState,CB_TARGET_ACCEPT);[self updatePlaybackButton];[self show];
}
- (void)frontApplicationChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(),^{
        if(![self safariFront])[self invalidatePresentation];
        else {[self resetBridgeBackoff];[self tick:nil];}
    });
}
- (void)resetBridgeBackoff {self.bridgeFailures=0;self.bridgeRetryAt=0;}
- (void)recordBridgeResult:(BOOL)failed {
    if(!failed){[self resetBridgeBackoff];return;}
    if(self.bridgeFailures<5)self.bridgeFailures++;
    self.bridgeRetryAt=CACurrentMediaTime()+tb_bridge_backoff(self.bridgeFailures);
}
- (TBSessionPhase)sessionPhase {
    BOOL interactive=self.timeline.dragging||self.timeline.pendingSeek||[self.timeline.state[@"scrubbing"] boolValue]||[self.timeline.state[@"scrubSettling"] boolValue]||[self.timeline.state[@"seeking"] boolValue];
    return tb_session_phase(self.enabled,[self safariFront],self.setupWizard.isRunning,CACurrentMediaTime()<self.bridgeRetryAt,self.targetUncertain,self.targetState==CB_TARGET_VERIFIED&&self.timeline.state!=nil,interactive);
}
- (void)tick:(id)sender {
    TBSessionPhase phase=[self sessionPhase];
    if(phase==TB_SESSION_SETUP)return;
    if(phase==TB_SESSION_DISABLED||phase==TB_SESSION_BACKGROUND){
        if(self.timeline.state||self.presented)[self invalidatePresentation];
        return;
    }
    // Only the Timeline animation scheduler requests continuous drawing.
    [self updatePlaybackButton];
    // A stationary drag still renews the page-side recovery lease.
    [self.timeline sendScrubPreview];
    if(self.timeline.pendingSeek&&CACurrentMediaTime()>self.timeline.pendingDeadline&&!self.busy){[self.timeline clearPending];NSLog(@"seek confirmation timeout: actual media position restored");}
    if(self.polling||self.busy||!self.stateJS||CACurrentMediaTime()<fmax(self.reopenNotBefore,self.bridgeRetryAt))return;
    double pollNow=CACurrentMediaTime();
    BOOL browserScrub=[self.timeline.state[@"scrubbing"] boolValue]||[self.timeline.state[@"scrubSettling"] boolValue];
    BOOL interactive=browserScrub||[self.timeline.state[@"seeking"] boolValue]||self.timeline.pendingSeek||self.timeline.dragging;
    if(self.timeline.dragging&&self.timeline.moved&&pollNow-self.lastPreviewAt<.45)return;
    if(pollNow-self.lastPollAt<tb_poll_interval(self.timeline.state!=nil,self.targetUncertain,interactive,[self.timeline.state[@"paused"] boolValue]))return;
    BOOL fast=self.timeline.state&&!self.targetUncertain&&pollNow-self.lastFullPollAt<(interactive?2.0:1.0);
    NSString *routeDocument=self.timeline.state&&!self.targetUncertain?self.timeline.state[@"documentToken"]:nil;
    BOOL routeFullscreen=[self.timeline.state[@"fullscreenTarget"] boolValue];
    self.lastPollAt=pollNow;if(!fast)self.lastFullPollAt=pollNow;
    NSString *known=self.timeline.heatImage?self.timeline.heatImageKey?:@"":@"";
    NSData *tokenData=[NSJSONSerialization dataWithJSONObject:@[known,self.timeline.state[@"metadataToken"]?:@""] options:0 error:nil];
    NSString *tokenJSON=[[NSString alloc] initWithData:tokenData encoding:NSUTF8StringEncoding];
    NSString *js=[self.stateJS stringByReplacingOccurrencesOfString:@"/*CHAPTERBAR_HEAT_TOKEN*/ \"\"" withString:[tokenJSON?:@"[\"\"]" stringByAppendingString:@"[0]"]];
    // Install the command function once, in the same document as the reader.
    js=[NSString stringWithFormat:@"(()=>{window.__chapterBarLiveEnabled=false;window.__chapterBarProtocol=5;window.__chapterBarCommandV3=(%@);window.__chapterBarCombinedV3=(%@);return (%@);})()",self.scrubJS,self.combinedJS,js];
    // Full metadata refresh uses the cached raw route too. A missing reader
    // falls back to full discovery without executing a side effect.
    NSString *fastJS=routeDocument.length?[NSString stringWithFormat:@"window.__chapterBarStateReaderV5(%@ [0],%@,%@ [1])",tokenJSON?:@"[\"\",\"\"]",fast?@"true":@"false",tokenJSON?:@"[\"\",\"\"]"]:nil;
    self.requestState=cb_request_transition(self.requestState,CB_BEGIN_POLL);NSUInteger epoch=self.commandEpoch, presentation=self.presentationEpoch;
    dispatch_async(self.queue,^{@autoreleasepool{
        BOOL failed=NO;NSString *result=evalJS(js,&failed,nil,routeDocument,routeFullscreen,fastJS);
        id rawState=CBDecodeReply(result);
        dispatch_async(dispatch_get_main_queue(),^{
            self.requestState=cb_request_transition(self.requestState,CB_END_POLL);
            if(self.busy||epoch!=self.commandEpoch||presentation!=self.presentationEpoch)return;
            [self recordBridgeResult:failed];
            if(!self.enabled||![self safariFront]){[self invalidatePresentation];return;}
            // During fullscreen Space changes Safari may briefly return no
            // focused document. Retain the last display for a bounded grace
            // period, but block all commands until identity is verified again.
            if(!failed&&!result.length&&self.timeline.state){
                if(!self.targetUncertain){
                    self.targetState=cb_target_transition(self.targetState,CB_TARGET_LOST);self.targetUncertainSince=CACurrentMediaTime();
                    self.presentationEpoch++;self.pendingCommand=nil;
                    [self.timeline cancelInput];[self.timeline clearPending];
                    [self updatePlaybackButton];
                }
                if(CACurrentMediaTime()-self.targetUncertainSince<.65)return;
            }
            NSDictionary *obj=tb_expand_state(rawState,self.timeline.state);
            if(!tb_valid_state(obj)){[self invalidatePresentation];self.lastPollAt=CACurrentMediaTime();return;}
            BOOL modeChanged=![self.timeline.state[@"fullscreenTarget"] isEqual:obj[@"fullscreenTarget"]];
            if(self.targetUncertain||modeChanged){self.lastPollAt=0;self.lastFullPollAt=0;}
            NSString *key=[NSString stringWithFormat:@"%@|%@|%lu|%@|names=%@|heat=%@|calibration=%@",obj[@"id"],obj[@"source"],(unsigned long)[obj[@"chapters"] count],obj[@"diagnostics"][@"activeIndex"],obj[@"diagnostics"][@"namedCount"],obj[@"heatSource"],obj[@"diagnostics"][@"heatGeometry"]?:obj[@"diagnostics"][@"heatCalibration"]];
            if(![key isEqualToString:self.lastStateKey]){if([NSProcessInfo.processInfo.arguments containsObject:@"--verbose"])NSLog(@"state %@ diagnostics=%@",key,obj[@"diagnostics"]);self.lastStateKey=key;}
            if(![self.timeline.state[@"documentToken"] isEqualToString:obj[@"documentToken"]]||![self.timeline.state[@"fullscreenTarget"] isEqual:obj[@"fullscreenTarget"]])NSLog(@"FULLSCREEN target mode=%@ video=%@",[obj[@"fullscreenTarget"] boolValue]?@"focused-fullscreen":@"selected-tab",obj[@"id"]);
            [self acceptSafariState:obj];
            if([obj[@"scrubbing"] boolValue]||[obj[@"scrubSettling"] boolValue]||[obj[@"seeking"] boolValue]||self.timeline.pendingSeek)
                dispatch_async(dispatch_get_main_queue(),^{if(presentation==self.presentationEpoch)[self tick:nil];});
        });
    }});
}
- (void)togglePlayback:(id)sender {[self send:@"toggle" time:0 gesture:nil];}
- (void)updatePlaybackButton {
    BOOL active=[self.timeline.state[@"active"] boolValue], paused=[self.timeline.state[@"paused"] boolValue];
    self.playButton.enabled=active&&self.targetState==CB_TARGET_VERIFIED&&!self.busy&&!self.timeline.dragging&&![self.timeline.state[@"scrubbing"] boolValue];
    if(!active)return;
    NSImage *image=paused?self.playIcon:self.pauseIcon;
    // Both normal and alternate images agree; the native button's internal
    // highlighted/on state cannot substitute a stale icon.
    if(image){
        if(self.playButton.image!=image)self.playButton.image=image;
        if(self.playButton.alternateImage!=image)self.playButton.alternateImage=image;
        if(self.playButton.state!=NSControlStateValueOff)self.playButton.state=NSControlStateValueOff;
    }
    self.playButton.accessibilityLabel=paused?@"Play":@"Pause";
    if(self.lastPlaybackIcon!=(NSInteger)paused){
        self.lastPlaybackIcon=(NSInteger)paused;self.playButton.needsDisplay=YES;
        NSLog(@"playback icon: %@ (Safari paused=%d, asset=%@)",paused?@"play":@"pause",paused,image?@"available":@"missing");
    }
}
- (void)send:(NSString *)op time:(double)t gesture:(NSString *)gesture {
    if(!tb_session_can_send([self sessionPhase]))return;
    NSString *videoID=self.timeline.state[@"id"],*documentToken=self.timeline.state[@"documentToken"];if(!videoID||!documentToken.length||!self.enabled||![self safariFront]||!isfinite(t))return;
    BOOL preview=[op isEqualToString:@"scrubPreview"], ending=[op isEqualToString:@"scrubEnd"], cancel=[op isEqualToString:@"scrubCancel"];
    BOOL seek=[op isEqualToString:@"seek"]||ending;
    if(self.busy&&!seek&&!preview&&!cancel)return;
    if(preview&&([self.timeline.state[@"scrubbing"] boolValue]||self.busy))return;
    if(seek||preview)t=tb_clamp(t,0,[self.timeline.state[@"duration"] doubleValue]);
    if(preview){
        double now=CACurrentMediaTime();
        if([self.lastPreviewGesture isEqualToString:gesture]){
            double interval=fabs(t-self.lastPreviewTarget)<1e-6?.40:0;
            if(now-self.lastPreviewAt<interval)return;
        }
        self.lastPreviewAt=now;self.lastPreviewTarget=t;self.lastPreviewGesture=gesture;
    }
    BOOL routeFullscreen=[self.timeline.state[@"fullscreenTarget"] boolValue];
    NSUInteger epoch=++self.commandEpoch, presentation=self.presentationEpoch;
    if(seek){self.timeline.pendingSeek=YES;self.timeline.pendingVideoID=videoID;self.timeline.pendingTime=t;self.timeline.pendingSince=CACurrentMediaTime();self.timeline.pendingDeadline=self.timeline.pendingSince+5;self.timeline.needsDisplay=YES;}
    NSData *data=[NSJSONSerialization dataWithJSONObject:@[op,videoID,@(t),gesture?:@""] options:0 error:nil];NSString *json=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if(!json||!self.scrubJS.length)return;
    NSString *known=self.timeline.heatImage?self.timeline.heatImageKey?:@"":@"";
    NSData *meta=[NSJSONSerialization dataWithJSONObject:@[known,documentToken,self.timeline.state[@"presentationRevision"]?:@0,self.timeline.state[@"metadataToken"]?:@"",@(routeFullscreen)] options:0 error:nil];
    NSString *params=[[NSString alloc] initWithData:meta encoding:NSUTF8StringEncoding];if(!params)return;
    BOOL full=CACurrentMediaTime()-self.lastFullPollAt>=2.0;
    // Keep steady-state messages short, just as in the measured F4 path.
    NSString *invoke=[NSString stringWithFormat:@"window.__chapterBarCombinedV3(window.__chapterBarCommandV3,window.__chapterBarStateReaderV5,%@,%@[0],%@,%@[1],%@,%@[2],%@[3],%@[4])",json,params,fullscreenPredicate,params,full?@"false":@"true",params,params,params];
    NSString *direct=[NSString stringWithFormat:@"(()=>{if(typeof window.__chapterBarCommandV3!=='function'||typeof window.__chapterBarCombinedV3!=='function')return '%@';return (%@);})()",cbRouteMiss,invoke];
    // Only a proven pre-execution route miss reaches this bootstrapping path.
    NSString *js=[NSString stringWithFormat:@"(()=>{window.__chapterBarLiveEnabled=false;window.__chapterBarProtocol=5;window.__chapterBarCommandV3=(%@);window.__chapterBarCombinedV3=(%@);(%@);return (%@);})()",self.scrubJS,self.combinedJS,self.stateJS,invoke];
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
            BOOL failed=NO;NSString *result=allowed?evalJS(js,&failed,documentToken,documentToken,routeFullscreen,direct):nil;
            id decoded=CBDecodeReply(result);
            NSDictionary *reply=[decoded isKindOfClass:NSDictionary.class]?decoded:nil;
            NSString *commandResult=[reply[@"result"] isKindOfClass:NSString.class]?reply[@"result"]:nil;
            if(allowed&&!preview)NSLog(@"command %@ -> %@",op,commandResult);
            id evidence=reply[@"evidence"];BOOL observed=[evidence isKindOfClass:NSDictionary.class]&&[evidence[@"observed"] isEqual:@YES];
            dispatch_async(dispatch_get_main_queue(),^{
                if(allowed&&presentation==self.presentationEpoch)[self recordBridgeResult:failed||!reply];
                if(epoch==self.commandEpoch&&presentation==self.presentationEpoch&&seek){
                    if(![commandResult isEqualToString:@"ok"]){[self.timeline clearPending];NSLog(@"seek command skipped or rejected");}
                    else {self.timeline.pendingSince=CACurrentMediaTime();self.timeline.pendingDeadline=self.timeline.pendingSince+3;if(ending&&!observed)NSLog(@"scrub release delivered; waiting for media confirmation");}
                }
                if(allowed&&epoch==self.commandEpoch&&presentation==self.presentationEpoch&&self.enabled&&[self safariFront]){
                    NSDictionary *state=tb_expand_state(reply[@"state"],self.timeline.state);
                    if(tb_valid_state(state)&&[state[@"id"] isEqual:videoID]&&[state[@"documentToken"] isEqual:documentToken]){
                        self.lastPollAt=CACurrentMediaTime();if(full)self.lastFullPollAt=self.lastPollAt;
                        [self acceptSafariState:state];
                    }else {self.lastPollAt=0;self.lastFullPollAt=0;self.targetState=cb_target_transition(self.targetState,CB_TARGET_LOST);self.targetUncertainSince=CACurrentMediaTime();[self.timeline cancelInput];}
                }
                dispatch_block_t next=self.pendingCommand;self.pendingCommand=nil;self.requestState=cb_request_transition(self.requestState,CB_END_COMMAND);
                if(preview&&epoch==self.commandEpoch&&presentation==self.presentationEpoch&&![commandResult isEqualToString:@"ok"]){[self.timeline cancelInput];}
                if(next&&!self.targetUncertain&&CACurrentMediaTime()>=self.bridgeRetryAt)next();
                else {if(next)[self.timeline clearPending];if(preview&&!failed&&reply&&[commandResult isEqual:@"ok"])[self.timeline sendScrubPreview];[self updatePlaybackButton];[self tick:nil];}
            });
        }});
    };
    if(self.busy)self.pendingCommand=start;else start();
}
- (void)toggle:(id)sender {self.enabled=!self.enabled;if(!self.enabled)[self invalidatePresentation];else {[self resetBridgeBackoff];[self tick:nil];}[self updateStatusIcon];}
- (void)returnToSystem:(id)sender {
    self.enabled=NO;[self updateStatusIcon];BOOL wasPresented=self.presented;[self invalidatePresentation];if(!wasPresented)[self dismissModal];
}
- (void)manual:(id)sender {
    // The system close button can dismiss the modal without informing us.
    // Never trust our cached presented flag on an explicit reopen request.
    self.enabled=YES;[self updateStatusIcon];
    self.reopenNotBefore=0;[self resetBridgeBackoff];
    NSLog(@"manual reopen: cached presented=%d",self.presented);
    BOOL wasPresented=self.presented;[self invalidatePresentation];if(!wasPresented)[self dismissModal];
    // The menu item can also be invoked while another app is foreground.
    // Explicitly restore Safari; polling will validate the active video before showing.
    if(![self safariFront]){
        NSRunningApplication *safari=[NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.Safari"].firstObject;
        if(safari)[safari activateWithOptions:NSApplicationActivateIgnoringOtherApps];
        else NSLog(@"manual reopen: Safari is not running");
    }
    // Always validate a fresh sample before reopening; the active tab may have changed.
    dispatch_async(dispatch_get_main_queue(),^{[self tick:nil];});
}
- (void)quit:(id)sender {[NSApp terminate:nil];}
- (void)applicationWillTerminate:(NSNotification *)n {
    self.enabled=NO;self.presentationEpoch++;self.pendingCommand=nil;
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];[self.timer invalidate];[self.timeline stopTimeFadeTimer];[self hide];if(self.tray){CBVoidCall(NSTouchBarItem.class,NSSelectorFromString(@"removeSystemTrayItem:"),@[self.tray]);CBTrayPresence(trayID,NO);}
    CBCloseBox(YES);
}
@end
int main(int argc,const char *argv[]){@autoreleasepool{NSApplication *app=NSApplication.sharedApplication;[app setActivationPolicy:NSApplicationActivationPolicyAccessory];__attribute__((objc_precise_lifetime)) Delegate *delegate=[Delegate new];app.delegate=delegate;[app run];}return 0;}
