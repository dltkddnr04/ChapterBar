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
#import "app_controller.h"
#import "status_menu.h"
#import <ImageIO/ImageIO.h>
#import <sys/file.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>

static NSString *const itemID=@"local.touchbarchapters.timeline";
static NSString *const trayID=@"local.touchbarchapters.tray";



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
@implementation Delegate
- (BOOL)polling{return cb_request_polling(self.requestState);}
- (BOOL)busy{return cb_request_busy(self.requestState);}
- (BOOL)targetUncertain{return self.targetState==CB_TARGET_UNCERTAIN;}
- (void)resetTouchLearning:(id)sender {[self.timeline resetTouchLearning];}
- (void)setAutoUpdateDrainingPoll:(BOOL)draining {
    if(_autoUpdateDrainingPoll==draining)return;
    _autoUpdateDrainingPoll=draining;
    [self wakeSession];
}
- (void)showSetup:(id)sender {
    if(!self.setupWizard){
        self.setupWizard=[[CBSetupWizard alloc] initWithQueue:self.queue];
        __weak Delegate *weakSelf=self;
        self.setupWizard.didStop=^{[weakSelf wakeSession];};
    }
    [self invalidatePresentation];[self.setupWizard show];
}
- (void)updateStatusMenu {
    self.modeMenuItem.state=self.enabled?NSControlStateValueOn:NSControlStateValueOff;
    self.namesItem.state=self.timeline.hideChapterNames?NSControlStateValueOff:NSControlStateValueOn;
    self.heatItem.state=self.timeline.hideHeatmap?NSControlStateValueOff:NSControlStateValueOn;
    self.autoUpdateMenuItem.state=self.autoUpdateEnabled?NSControlStateValueOn:NSControlStateValueOff;
    self.clockLockItem.state=self.timeline.clockLocked?NSControlStateValueOn:NSControlStateValueOff;
    for(NSMenuItem *item in self.clockMenu.itemArray){
        if(item.action!=@selector(chooseClock:))continue;
        item.state=item.tag==(NSInteger)self.timeline.remainingTime?NSControlStateValueOn:NSControlStateValueOff;
    }
    for(NSMenuItem *item in self.displayModeMenu.itemArray)item.state=item.tag==self.preferredMode?NSControlStateValueOn:NSControlStateValueOff;
}
- (void)toggleNames:(id)sender {
    self.timeline.hideChapterNames=!self.timeline.hideChapterNames;
    [NSUserDefaults.standardUserDefaults setBool:self.timeline.hideChapterNames forKey:@"hideChapterNamesV1"];
    [self updateStatusMenu];
}
- (void)toggleHeat:(id)sender {
    self.timeline.hideHeatmap=!self.timeline.hideHeatmap;
    [NSUserDefaults.standardUserDefaults setBool:self.timeline.hideHeatmap forKey:@"hideHeatmapV1"];
    [self updateStatusMenu];
}
- (void)chooseClock:(NSMenuItem *)sender {
    [self.timeline selectRemainingTime:sender.tag==1];
}
- (void)toggleClockLock:(id)sender {
    self.timeline.clockTracking=NO;
    self.timeline.clockLocked=!self.timeline.clockLocked;
    [NSUserDefaults.standardUserDefaults setBool:self.timeline.clockLocked forKey:@"clockTouchLockedV1"];
    [self updateStatusMenu];
}
- (void)applyPreferredModeForChapters:(NSArray *)chapters {
    self.timeline.displayMode=!chapters.count&&self.preferredMode==CB_MODE_CAROUSEL?CB_MODE_WIDE:self.preferredMode;
}
- (void)chooseDisplayMode:(NSMenuItem *)sender {
    self.preferredMode=cb_display_mode(sender.tag);
    [self applyPreferredModeForChapters:self.timeline.state[@"chapters"]];
    [NSUserDefaults.standardUserDefaults setInteger:self.preferredMode forKey:@"displayModeV1"];
    [self updateStatusMenu];
}
- (void)menuWillOpen:(NSMenu *)menu {
    if(menu==self.status.menu){self.updateMenuTracking=YES;self.autoUpdateIdleSince=-1;}
    if([menu isKindOfClass:CBStatusMenu.class])[(CBStatusMenu *)menu beginRowCheck];
}
- (void)menuDidClose:(NSMenu *)menu {
    if([menu isKindOfClass:CBStatusMenu.class])[(CBStatusMenu *)menu endRowCheck];
    if(menu==self.status.menu){self.updateMenuTracking=NO;self.autoUpdateIdleSince=-1;}
}
- (void)menu:(NSMenu *)menu willHighlightItem:(NSMenuItem *)item {
    if([menu isKindOfClass:CBStatusMenu.class])[(CBStatusMenu *)menu willHighlightRow:item];
}
- (void)menuNeedsUpdate:(NSMenu *)menu {
    if(menu==self.status.menu){[self.timeline expireTouchLearning];[self updateStatusMenu];}
    if([menu isKindOfClass:CBStatusMenu.class])[(CBStatusMenu *)menu prepareRowsForEvent:NSApp.currentEvent];
}
- (void)updateStatusIcon {
    NSStatusBarButton *button=self.status.button;
    NSString *label=[NSString stringWithFormat:@"%@ — %@",[self versionLabel],self.enabled?NSLocalizedString(@"On", nil):NSLocalizedString(@"Off", nil)];
    button.title=@"";button.imagePosition=NSImageOnly;
    button.image=chapterBarStatusImage(self.enabled);
    button.toolTip=nil;button.accessibilityLabel=label;
    [self updateStatusMenu];
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    self.instanceFD=-1;
    NSString *dir=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/ChapterBar"];
    if(![NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil]){[NSApp terminate:nil];return;}
    self.instanceFD=open([[dir stringByAppendingPathComponent:@"instance.lock"] fileSystemRepresentation],O_CREAT|O_RDWR|O_NOFOLLOW|O_CLOEXEC,0600);
    if(self.instanceFD<0||flock(self.instanceFD,LOCK_EX|LOCK_NB)!=0){if(self.instanceFD>=0)close(self.instanceFD);self.instanceFD=-1;[NSApp terminate:nil];return;}
    self.queue=dispatch_queue_create("local.touchbarchapters.safari",DISPATCH_QUEUE_SERIAL);
    self.bridgeOwner=NSUUID.UUID.UUIDString;
    self.sessionJS=[NSString stringWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"session" withExtension:@"js"] encoding:NSUTF8StringEncoding error:nil];
    NSLog(@"bridge startup generation=%@ build=%@ pid=%d",self.bridgeOwner,[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleVersion"],getpid());
    self.stateJS=[NSString stringWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"state" withExtension:@"js"] encoding:NSUTF8StringEncoding error:nil];
    if(![NSProcessInfo.processInfo.arguments containsObject:@"--verbose"])
        self.stateJS=[self.stateJS stringByReplacingOccurrencesOfString:@"/*CHAPTERBAR_DIAGNOSTICS*/ true" withString:@"false"];
    self.scrubJS=[NSString stringWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"scrub" withExtension:@"js"] encoding:NSUTF8StringEncoding error:nil];
    self.combinedJS=[NSString stringWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"combined" withExtension:@"js"] encoding:NSUTF8StringEncoding error:nil];
    if(!self.stateJS.length||!self.scrubJS.length||!self.combinedJS.length||!self.sessionJS.length){NSLog(@"Missing bridge JS; rebuild the application");[NSApp terminate:nil];return;}
    [NSUserDefaults.standardUserDefaults registerDefaults:@{@"displayEnabledV1":@YES,@"displayModeV1":@(CB_MODE_WIDE),@"autoUpdateEnabledV1":@NO}];
    self.enabled=[NSUserDefaults.standardUserDefaults boolForKey:@"displayEnabledV1"];
    self.autoUpdateEnabled=[NSUserDefaults.standardUserDefaults boolForKey:@"autoUpdateEnabledV1"];
    self.timeline=[[Timeline alloc] initWithFrame:NSMakeRect(0,0,555,30)];
    self.preferredMode=cb_display_mode([NSUserDefaults.standardUserDefaults integerForKey:@"displayModeV1"]);
    [self applyPreferredModeForChapters:nil];
    self.timeline.hideChapterNames=[NSUserDefaults.standardUserDefaults boolForKey:@"hideChapterNamesV1"];
    self.timeline.hideHeatmap=[NSUserDefaults.standardUserDefaults boolForKey:@"hideHeatmapV1"];
    self.timeline.allowedTouchTypes=NSTouchTypeMaskDirect;
    __weak Delegate *weakSelf=self;self.timeline.command=^(NSString *op,double t,NSString *gesture){[weakSelf send:op time:t gesture:gesture];};
    self.timeline.remainingTime=[NSUserDefaults.standardUserDefaults boolForKey:@"remainingTimeV1"];
    self.timeline.clockLocked=[NSUserDefaults.standardUserDefaults boolForKey:@"clockTouchLockedV1"];
    self.timeline.clockChanged=^(BOOL remaining){
        [NSUserDefaults.standardUserDefaults setBool:remaining forKey:@"remainingTimeV1"];
        [weakSelf updateStatusMenu];
    };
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
        if(!self.playIcon)self.playIcon=[NSImage imageWithSystemSymbolName:@"play.fill" accessibilityDescription:NSLocalizedString(@"Play", nil)];
        if(!self.pauseIcon)self.pauseIcon=[NSImage imageWithSystemSymbolName:@"pause.fill" accessibilityDescription:NSLocalizedString(@"Pause", nil)];
    }
    [self.playButton setButtonType:NSButtonTypeMomentaryPushIn];
    self.playButton.imagePosition=NSImageOnly;
    self.playButton.state=NSControlStateValueOff;
    self.lastPlaybackIcon=-1;
    NSLog(@"play icon assets: play=%@ pause=%@",self.playIcon?@"available":@"missing",self.pauseIcon?@"available":@"missing");
    self.playButton.enabled=NO;
    self.playButton.accessibilityLabel=NSLocalizedString(@"Play", nil);
    PlaybackPanel *panel=[[PlaybackPanel alloc] initWithFrame:NSMakeRect(0,0,600,30)];
    panel.wantsLayer=YES;panel.widthBudget=600;
    panel.attachmentChanged=^(BOOL attached){Delegate *d=weakSelf;if(d){d.panelAttached=attached;d.autoUpdateIdleSince=-1;if(attached){[d revealPanelAfter:.30];d.presentationRetries=0;if(d.transitionStartedAt>0&&d.lastShowAt>=d.transitionStartedAt&&d.timeline.state){NSLog(@"transition %lu panel attached: request-to-attach=%.1fms total=%.1fms",(unsigned long)d.transitionSequence,(CACurrentMediaTime()-d.lastShowAt)*1000,(CACurrentMediaTime()-d.transitionStartedAt)*1000);d.transitionStartedAt=0;d.transitionUntil=0;}}else{d.lastShowAt=CACurrentMediaTime();[d.timeline stopFrameDriver];}}};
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
    CBStatusMenu *menu=[CBStatusMenu new];menu.delegate=self;
    NSMenuItem *versionItem=[[NSMenuItem alloc] initWithTitle:[self versionLabel] action:NULL keyEquivalent:@""];
    versionItem.enabled=NO;[menu addItem:versionItem];
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *display=[[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Display Mode", nil) action:NULL keyEquivalent:@""];
    self.displayModeMenu=[[CBStatusMenu alloc] initWithTitle:NSLocalizedString(@"Display Mode", nil)];
    // Menu order is independent of the persisted displayModeV1 identifiers.
    CBDisplayMode order[]={CB_MODE_WIDE,CB_MODE_CAROUSEL,CB_MODE_TIMELINE};
    NSArray *modeNames=@[NSLocalizedString(@"Standard", nil),NSLocalizedString(@"Chapters", nil),NSLocalizedString(@"Timeline", nil)];
    for(NSInteger i=0;i<(NSInteger)modeNames.count;i++){
        [self.displayModeMenu addChoice:modeNames[i] target:self action:@selector(chooseDisplayMode:)].tag=order[i];
    }
    display.submenu=self.displayModeMenu;[menu addItem:display];
    NSMenuItem *parts=[menu addCommand:NSLocalizedString(@"Playback Bar Items", nil) target:nil action:NULL];
    CBStatusMenu *items=[[CBStatusMenu alloc] initWithTitle:parts.title];
    items.autoenablesItems=NO;
    NSMenuItem *bar=[items addChoice:NSLocalizedString(@"Playback Bar", nil) target:nil action:NULL];
    bar.state=NSControlStateValueOn;bar.enabled=NO;
    self.namesItem=[items addChoice:NSLocalizedString(@"Chapter Names", nil) target:self action:@selector(toggleNames:)];
    self.heatItem=[items addChoice:NSLocalizedString(@"Heatmap", nil) target:self action:@selector(toggleHeat:)];
    parts.submenu=items;
    NSMenuItem *clockItem=[[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Time Display", nil) action:NULL keyEquivalent:@""];
    self.clockMenu=[[CBStatusMenu alloc] initWithTitle:NSLocalizedString(@"Time Display", nil)];
    NSArray *clockNames=@[NSLocalizedString(@"Elapsed Time", nil),NSLocalizedString(@"Remaining Time", nil)];
    for(NSInteger i=0;i<2;i++){
        [self.clockMenu addChoice:clockNames[i] target:self action:@selector(chooseClock:)].tag=i;
    }
    clockItem.submenu=self.clockMenu;[menu addItem:clockItem];
    [self.clockMenu addItem:NSMenuItem.separatorItem];
    self.clockLockItem=[self.clockMenu addChoice:NSLocalizedString(@"Lock Time Display on Touch Bar", nil) target:self action:@selector(toggleClockLock:)];
    [menu addItem:NSMenuItem.separatorItem];

    NSMenuItem *settingsItem=[[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Settings", nil) action:NULL keyEquivalent:@""];
    CBStatusMenu *settings=[[CBStatusMenu alloc] initWithTitle:settingsItem.title];
    [settings addCommand:NSLocalizedString(@"Set Up Safari…", nil) target:self action:@selector(showSetup:)];
    [settings addCommand:NSLocalizedString(@"Reset Touch Learning", nil) target:self action:@selector(resetTouchLearning:)];
    settingsItem.submenu=settings;[menu addItem:settingsItem];

    NSMenuItem *updatesItem=[[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Updates", nil) action:NULL keyEquivalent:@""];
    CBStatusMenu *updates=[[CBStatusMenu alloc] initWithTitle:updatesItem.title];
    self.updateMenuItem=[updates addCommand:NSLocalizedString(@"Check for Updates…", nil) target:self action:@selector(checkUpdate:)];
    self.autoUpdateMenuItem=[updates addChoice:NSLocalizedString(@"Automatic Updates", nil) target:self action:@selector(toggleAutoUpdate:)];
    updatesItem.submenu=updates;[menu addItem:updatesItem];
    [menu addItem:NSMenuItem.separatorItem];
    self.modeMenuItem=[menu addChoice:NSLocalizedString(@"Enable ChapterBar", nil) target:self action:@selector(toggle:)];
    [menu addCommand:NSLocalizedString(@"Quit ChapterBar", nil) target:self action:@selector(quit:)];
    for(NSMenuItem *item in menu.itemArray)item.submenu.delegate=self;
    self.status.menu=menu;[self updateStatusMenu];[self startAutoUpdater];
    CBCloseBox(!self.emptyEscapeConfigured||[NSProcessInfo.processInfo.arguments containsObject:@"--show-close-box"]);
    BOOL showTray=[NSProcessInfo.processInfo.arguments containsObject:@"--show-tray"]||[NSProcessInfo.processInfo.arguments containsObject:@"--keep-tray-link"];
    if(showTray){self.tray=[[NSCustomTouchBarItem alloc] initWithIdentifier:trayID];self.tray.view=[NSButton buttonWithTitle:@"CB" target:self action:@selector(manual:)];if(CBVoidCall(NSTouchBarItem.class,NSSelectorFromString(@"addSystemTrayItem:"),@[self.tray]))CBTrayPresence(trayID,YES);else self.tray=nil;}
    else CBTrayPresence(trayID,NO);
    [self startSessionScheduler];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(workspaceDidWake:) name:NSWorkspaceDidWakeNotification object:nil];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(workspaceDidWake:) name:NSWorkspaceScreensDidWakeNotification object:nil];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(frontApplicationChanged:) name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(activeSpaceChanged:) name:NSWorkspaceActiveSpaceDidChangeNotification object:nil];
    if([NSProcessInfo.processInfo.arguments containsObject:@"--setup"])[self showSetup:nil];
    NSString *recoveryScript=[NSBundle.mainBundle pathForResource:@"update" ofType:@"sh"];
    if(recoveryScript.length)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{runUpdateTask(recoveryScript,@[@"recover",NSBundle.mainBundle.bundlePath,[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"],[NSString stringWithFormat:@"%d",getpid()]],^(int status,NSString *output){if(status!=0&&output.length)NSLog(@"Update recovery: %@",output);});});
    NSArray *args=NSProcessInfo.processInfo.arguments;NSUInteger readyIndex=[args indexOfObject:@"--update-ready"];
    if(readyIndex!=NSNotFound&&readyIndex+1<args.count){
        NSString *stage=[args[readyIndex+1] stringByStandardizingPath],*parent=NSBundle.mainBundle.bundlePath.stringByDeletingLastPathComponent;
        struct stat st={0};
        if([stage.stringByDeletingLastPathComponent isEqualToString:parent]&&([stage.lastPathComponent hasPrefix:@".chapterbar-update."]||[stage.lastPathComponent hasPrefix:@".chapterbar-install."])&&lstat(stage.fileSystemRepresentation,&st)==0&&S_ISDIR(st.st_mode)&&st.st_uid==getuid()){
            // Prove the initialized app can service the main run loop, not
            // merely that launch reached this line. Safari need not be running.
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.75*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                struct stat receiptDir={0};
                if(lstat(stage.fileSystemRepresentation,&receiptDir)!=0||!S_ISDIR(receiptDir.st_mode)||receiptDir.st_uid!=getuid()||receiptDir.st_ino!=st.st_ino||receiptDir.st_dev!=st.st_dev)return;
                if(!self.sessionTimer||dispatch_source_testcancel(self.sessionTimer)||!self.timeline||!self.bar||!self.status.button||!self.playButton||!self.queue||
                   !self.stateJS.length||!self.sessionJS.length||!self.scrubJS.length||!self.combinedJS.length||!recoveryScript.length){
                    NSLog(@"Startup health check failed; update receipt withheld");return;
                }
                NSString *marker=[stage stringByAppendingPathComponent:@"ready"];
                int fd=open(marker.fileSystemRepresentation,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW,0600);
                if(fd>=0){
                    NSString *ready=[NSString stringWithFormat:@"%@\n%d",[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"],getpid()];
                    const char *value=ready.UTF8String;size_t n=value?strlen(value):0;
                    BOOL ok=n&&write(fd,value,n)==(ssize_t)n&&fsync(fd)==0;close(fd);
                    if(!ok)unlink(marker.fileSystemRepresentation);
                }
            });
        }
    }
}
- (void)workspaceDidWake:(NSNotification *)note {
    // Both notifications can arrive for one wake. Re-evaluate the front
    // application once on the same queue that owns the session and its timer.
    dispatch_async(dispatch_get_main_queue(),^{[self wakeSession];});
}
- (BOOL)safariFront {
    // Session eligibility reflects the displayed context, not keyboard focus.
    return CBCurrentSafariContext()!=TB_SAFARI_NONE;
}
// The modal host slides its surface into place independently of AppKit.
// Hold the complete content (including the native play button and clock)
// transparent until the host has settled. A single CA animation needs no timer.
- (void)revealPanelAfter:(double)delay {
    NSView *panel=self.timeline.superview;
    CALayer *layer=panel.layer;
    if(!layer)return;
    [CATransaction begin];[CATransaction setDisableActions:YES];
    [layer removeAnimationForKey:@"panelReveal"];
    layer.opacity=1;
    if(!self.timeline.reduceScrollMotion){
        CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue=@0;fade.toValue=@1;fade.duration=.14;
        fade.beginTime=[layer convertTime:CACurrentMediaTime() fromLayer:nil]+delay;
        fade.fillMode=kCAFillModeBackwards;
        fade.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [layer addAnimation:fade forKey:@"panelReveal"];
    }
    [CATransaction commit];
}
- (BOOL)fadeOutPresentation {
    NSView *panel=self.timeline.superview;
    CALayer *layer=panel.layer;
    if(!self.presented||!self.panelAttached||!layer||self.timeline.reduceScrollMotion||!self.timeline.state)return NO;
    CALayer *visible=layer.presentationLayer?:layer;
    float opacity=visible.opacity;
    if(opacity<.01||NSIsEmptyRect(panel.bounds))return NO;
    // Fade the live subtree. A bitmap snapshot can omit the IOSurface-backed
    // progress track or SwiftUI clock. The controller retires input immediately.
    NSObject *token=[NSObject new];self.departureToken=token;
    [CATransaction begin];[CATransaction setDisableActions:YES];
    [layer removeAnimationForKey:@"panelReveal"];layer.opacity=0;
    CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue=@(opacity);fade.toValue=@0;fade.duration=.12;
    fade.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [CATransaction setCompletionBlock:^{
        if(self.departureToken==token){
            [self.timeline clearState];
            [self dismissModal];
            [self updatePlaybackButton];[self wakeSession];
        }
    }];
    [layer addAnimation:fade forKey:@"panelDeparture"];
    [CATransaction commit];
    return YES;
}
- (void)cancelPanelDeparture {
    if(!self.departureToken)return;
    self.departureToken=nil;
    [self.timeline.superview.layer removeAnimationForKey:@"panelDeparture"];
}
- (void)restoreTray {if(self.tray)CBTrayPresence(trayID,YES);}
- (void)show {
    double now=CACurrentMediaTime();
    if(now<self.reopenNotBefore)return;
    if(tb_presentation_retry(self.presented,self.panelAttached,self.busy||self.timeline.dragging||self.timeline.carouselTracking,now-self.lastShowAt,self.presentationRetries)){
        if(self.presentationRetries<TB_PRESENTATION_RETRY_LIMIT)self.presentationRetries++;NSLog(@"Touch Bar presentation retry %u (panel unattached)",self.presentationRetries);[self dismissModal];self.reopenNotBefore=now+CB_PRESENTATION_REOPEN_SECONDS;return;
    }
    if(self.departureToken){
        [self cancelPanelDeparture];
        [self updatePlaybackButton];
        if(self.panelAttached){[self revealPanelAfter:0];return;}
        [self dismissModal];
    }
    if(self.presented)return;self.lastShowAt=now;
    if(self.transitionStartedAt>0)NSLog(@"transition %lu display request: %.1fms",(unsigned long)self.transitionSequence,(now-self.transitionStartedAt)*1000);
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
    [self cancelPanelDeparture];
    [self.timeline cancelInput];for(NSString *name in @[@"dismissSystemModalTouchBar:",@"dismissSystemModalFunctionBar:"]){SEL s=NSSelectorFromString(name);if(CBVoidCall(NSTouchBar.class,s,@[self.bar]))break;}self.presented=NO;[self restoreTray];
}
// Focus/enable transitions invalidate any outstanding sample without losing the
// in-flight command's completion (which independently owns the busy flag).
- (void)toggle:(id)sender {
    if(self.enabled){[self returnToSystem:sender];return;}
    self.enabled=YES;
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"displayEnabledV1"];
    [self resetBridgeBackoff];[self tick:nil];[self updateStatusIcon];
}
- (void)returnToSystem:(id)sender {
    self.enabled=NO;[NSUserDefaults.standardUserDefaults setBool:NO forKey:@"displayEnabledV1"];[self updateStatusIcon];BOOL wasPresented=self.presented;[self invalidatePresentation];if(!wasPresented)[self dismissModal];
}
- (void)manual:(id)sender {
    // The system close button can dismiss the modal without informing us.
    // Never trust our cached presented flag on an explicit reopen request.
    self.enabled=YES;[NSUserDefaults.standardUserDefaults setBool:YES forKey:@"displayEnabledV1"];[self updateStatusIcon];
    self.reopenNotBefore=0;[self resetBridgeBackoff];
    NSLog(@"manual reopen: cached presented=%d",self.presented);
    BOOL wasPresented=self.presented;[self invalidatePresentation];if(!wasPresented)[self dismissModal];
    // The optional tray button can also be invoked while another app is foreground.
    // Explicitly restore Safari; polling will validate the active video before showing.
    if(![self safariFront]){
        NSRunningApplication *safari=[NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.Safari"].firstObject;
        if(safari)[safari activateWithOptions:NSApplicationActivateIgnoringOtherApps];
        else NSLog(@"manual reopen: Safari is not running");
    }
    // Always validate a fresh sample before reopening; the active tab may have changed.
    [self beginPresentationTransition:@"manual reopen" settle:0];
    dispatch_async(dispatch_get_main_queue(),^{[self tick:nil];});
}
- (void)quit:(id)sender {[NSApp terminate:nil];}
- (void)applicationWillTerminate:(NSNotification *)n {
    [self stopAutoUpdater];self.enabled=NO;self.presentationEpoch++;self.pendingCommand=nil;
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];if(self.sessionTimer)dispatch_source_cancel(self.sessionTimer);self.sessionTimer=nil;[self.timeline stopFrameDriver];[self hide];if(self.tray){CBVoidCall(NSTouchBarItem.class,NSSelectorFromString(@"removeSystemTrayItem:"),@[self.tray]);CBTrayPresence(trayID,NO);}
    CBCloseBox(YES);
}
@end
int main(int argc,const char *argv[]){@autoreleasepool{NSApplication *app=NSApplication.sharedApplication;[app setActivationPolicy:NSApplicationActivationPolicyAccessory];__attribute__((objc_precise_lifetime)) Delegate *delegate=[Delegate new];app.delegate=delegate;[app run];}return 0;}
