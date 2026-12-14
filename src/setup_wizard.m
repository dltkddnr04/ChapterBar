#import "setup_wizard.h"
#import <ApplicationServices/ApplicationServices.h>
#import "setup_state.h"

static BOOL safariRunning(void){return [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.Safari"].count>0;}
// External preference values are hints, not proof; never open Safari's protected container.
static BOOL enabledHint(NSString *key){
    CFPropertyListRef v=CFPreferencesCopyAppValue((__bridge CFStringRef)key,CFSTR("com.apple.Safari"));
    BOOL yes=v&&CFGetTypeID(v)==CFBooleanGetTypeID()&&CFBooleanGetValue((CFBooleanRef)v);
    if(v)CFRelease(v);
    return yes;
}
static OSStatus automationStatus(BOOL prompt){
    NSAppleEventDescriptor *target=[NSAppleEventDescriptor descriptorWithBundleIdentifier:@"com.apple.Safari"];
    return AEDeterminePermissionToAutomateTarget(target.aeDesc,typeWildCard,typeWildCard,prompt);
}
static CBProbe probeSafari(void){
    if(!safariRunning())return CBProbeNoSafari;
    OSStatus permission=automationStatus(NO);
    if(permission==errAEEventNotPermitted||permission==errAEEventWouldRequireUserConsent)return CBProbeNeedsAutomation;
    if(permission!=noErr)return CBProbeUnknown;
    NSString *source=@"tell application \"Safari\"\n"
    "with timeout of 3 seconds\n"
    "if (count of windows) is 0 then return \"no-tab\"\n"
    "set foundWebTab to false\n"
    "repeat with w in every window\n"
    "try\n"
    "set t to current tab of w\n"
    "set u to URL of t\n"
    "if u is not missing value then\n"
    "if u starts with \"https://\" or u starts with \"http://\" then\n"
    "set foundWebTab to true\n"
    "try\n"
    "if (do JavaScript \"'chapterbar-ready'\" in t) is \"chapterbar-ready\" then return \"ready\"\n"
    "on error errMsg number errNum\n"
    "if errNum is -1743 then return \"automation\"\n"
    "end try\n"
    "end if\n"
    "end if\n"
    "end try\n"
    "end repeat\n"
    "if foundWebTab then return \"js-unavailable\"\n"
    "return \"no-tab\"\n"
    "end timeout\n"
    "end tell";
    NSDictionary *error=nil;
    NSAppleEventDescriptor *result=[[[NSAppleScript alloc] initWithSource:source] executeAndReturnError:&error];
    if([error[NSAppleScriptErrorNumber] intValue]==errAEEventNotPermitted)return CBProbeNeedsAutomation;
    if(error)return CBProbeUnknown;
    NSString *value=result.stringValue;
    if([value isEqualToString:@"ready"])return CBProbeReady;
    if([value isEqualToString:@"automation"])return CBProbeNeedsAutomation;
    if([value isEqualToString:@"no-tab"])return CBProbeNoTab;
    if([value isEqualToString:@"js-unavailable"])return CBProbeNeedsJS;
    return CBProbeUnknown;
}

@interface CBSetupWizard ()
@property(nonatomic,readwrite,getter=isRunning) BOOL running;
@property(strong) NSPanel *panel;
@property(strong) NSArray<NSButton *> *checks;
@property(strong) NSArray<NSTextField *> *details;
@property(strong) NSArray<NSStackView *> *detailRows;
@property(strong) NSButton *advance,*openSafariButton;
@property(strong) NSTextField *status;
@property(strong) NSTimer *timer;
@property(strong) dispatch_queue_t queue;
@property BOOL probing,developerConfirmed,jsConfirmed,developerHint,jsHint;
@property NSUInteger generation;
@property CBProbe lastProbe;
@end
@implementation CBSetupWizard
- (instancetype)initWithQueue:(dispatch_queue_t)queue {
    if((self=[super init]))self.queue=queue;
    return self;
}
- (void)buildPanel {
    self.panel=[[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,450,350) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    self.panel.title=@"ChapterBar 초기 설정";self.panel.releasedWhenClosed=NO;
    self.panel.delegate=self;self.panel.floatingPanel=YES;self.panel.hidesOnDeactivate=NO;
    NSView *content=self.panel.contentView;
    NSStackView *stack=[NSStackView new];stack.orientation=NSUserInterfaceLayoutOrientationVertical;
    stack.alignment=NSLayoutAttributeLeading;stack.spacing=10;stack.translatesAutoresizingMaskIntoConstraints=NO;
    [content addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:22],[stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-22],[stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:20]]];
    NSTextField *title=[NSTextField labelWithString:@"Safari 연결 설정"];
    title.font=[NSFont systemFontOfSize:18 weight:NSFontWeightSemibold];
    NSImageView *brand=[[NSImageView alloc] initWithFrame:NSZeroRect];
    brand.image=NSApp.applicationIconImage;brand.imageScaling=NSImageScaleProportionallyUpOrDown;
    brand.translatesAutoresizingMaskIntoConstraints=NO;
    [NSLayoutConstraint activateConstraints:@[[brand.widthAnchor constraintEqualToConstant:48],[brand.heightAnchor constraintEqualToConstant:48]]];
    NSStackView *header=[NSStackView stackViewWithViews:@[brand,title]];
    header.orientation=NSUserInterfaceLayoutOrientationHorizontal;header.alignment=NSLayoutAttributeCenterY;header.spacing=10;
    [stack addArrangedSubview:header];
    NSMutableArray *checks=[NSMutableArray array],*details=[NSMutableArray array],*rows=[NSMutableArray array];
    for(NSString *name in @[@"웹 개발자용 기능 활성화",@"Apple Events의 JavaScript 허용",@"Safari 제어 권한 및 연결 확인"]){
        NSButton *check=[NSButton checkboxWithTitle:name target:nil action:NULL];
        check.enabled=NO;check.state=NSControlStateValueOff;
        [stack addArrangedSubview:check];[checks addObject:check];
        NSTextField *detail=[NSTextField wrappingLabelWithString:@""];
        detail.font=[NSFont systemFontOfSize:12];detail.textColor=NSColor.secondaryLabelColor;
        detail.preferredMaxLayoutWidth=376;detail.translatesAutoresizingMaskIntoConstraints=NO;
        NSStackView *indent=[NSStackView stackViewWithViews:@[detail]];indent.orientation=NSUserInterfaceLayoutOrientationVertical;indent.alignment=NSLayoutAttributeLeading;
        indent.edgeInsets=NSEdgeInsetsMake(0,22,0,0);
        [stack addArrangedSubview:indent];
        [detail.widthAnchor constraintLessThanOrEqualToConstant:376].active=YES;
        [details addObject:detail];[rows addObject:indent];
    }
    self.checks=checks;self.details=details;self.detailRows=rows;
    self.status=[NSTextField wrappingLabelWithString:@"설정 상태 확인 중…"];self.status.font=[NSFont systemFontOfSize:11];self.status.textColor=NSColor.secondaryLabelColor;self.status.preferredMaxLayoutWidth=406;
    [stack addArrangedSubview:self.status];
    self.openSafariButton=[NSButton buttonWithTitle:@"Safari 열기" target:self action:@selector(openSafari:)];
    self.advance=[NSButton buttonWithTitle:@"켰어요" target:self action:@selector(advance:)];
    NSButton *close=[NSButton buttonWithTitle:@"나중에" target:self action:@selector(closeWizard:)];
    NSStackView *buttons=[NSStackView stackViewWithViews:@[self.openSafariButton,self.advance,close]];
    buttons.orientation=NSUserInterfaceLayoutOrientationHorizontal;buttons.spacing=8;[stack addArrangedSubview:buttons];
}
- (CBSetupStage)stage {
    return cb_setup_stage(self.developerHint||self.developerConfirmed,self.jsHint||self.jsConfirmed,self.lastProbe);
}
- (void)render {
    CBSetupStage stage=[self stage];BOOL done=stage==CBSetupComplete;
    for(NSUInteger i=0;i<3;i++){
        self.checks[i].state=(done||i<(NSUInteger)stage)?NSControlStateValueOn:NSControlStateValueOff;
        self.detailRows[i].hidden=done||i!=(NSUInteger)stage;
    }
    self.details[0].stringValue=@"Safari에서 ⌘ + , → 고급 → 웹 개발자용 기능 보기를 켜세요.";
    self.details[1].stringValue=@"Safari 설정 → 개발자 → 자동화 → Apple Events의 JavaScript 허용을 켜세요. 구버전은 개발자용 메뉴에 있습니다.";
    self.details[2].stringValue=self.lastProbe==CBProbeNoTab?@"Safari에서 일반 웹페이지를 열어 연결을 확인하세요.":self.lastProbe==CBProbeNeedsAutomation?@"연결 확인을 누르고 Safari 제어 요청을 허용하세요. 거부했다면 시스템 설정 → 개인정보 보호 및 보안 → 자동화에서 ChapterBar를 허용하세요.":@"Safari와의 실제 JavaScript 연결을 확인합니다.";
    self.advance.title=stage==CBSetupConnect?@"연결 확인":@"켰어요";
    self.advance.hidden=done;self.advance.enabled=!self.probing;
    self.openSafariButton.hidden=done;
    self.openSafariButton.title=self.lastProbe==CBProbeNoTab?@"YouTube 열기":@"Safari 열기";
    self.status.stringValue=done?@"연결 완료":stage<CBSetupConnect?@"자동 확인 중 · 감지되지 않으면 켰어요를 누르세요.":@"연결 확인 중…";
    if(done){
        [self.timer invalidate];self.timer=nil;
        NSUInteger generation=self.generation;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.8*NSEC_PER_SEC)),dispatch_get_main_queue(),^{if(self.running&&self.generation==generation)[self stop];});
    }
}
- (void)checkWithConsent:(BOOL)consent {
    if(!self.running||self.probing)return;
    self.probing=YES;NSUInteger generation=self.generation;
    if(consent)self.advance.enabled=NO;
    dispatch_async(self.queue,^{@autoreleasepool{
        if(consent&&safariRunning())automationStatus(YES);
        BOOL dev=enabledHint(@"IncludeDevelopMenu"),js=enabledHint(@"AllowJavaScriptFromAppleEvents");
        CBProbe probe=probeSafari();
        dispatch_async(dispatch_get_main_queue(),^{
            self.probing=NO;if(!self.running||generation!=self.generation)return;
            self.developerHint=dev;self.jsHint=js;self.lastProbe=probe;[self render];
        });
    }});
}
- (void)poll:(NSTimer *)timer {[self checkWithConsent:NO];}
- (void)openSafari:(id)sender {
    NSURL *url=[NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:@"com.apple.Safari"];if(!url)return;
    NSWorkspaceOpenConfiguration *config=[NSWorkspaceOpenConfiguration configuration];
    if(self.lastProbe==CBProbeNoTab)[NSWorkspace.sharedWorkspace openURLs:@[[NSURL URLWithString:@"https://www.youtube.com/"]] withApplicationAtURL:url configuration:config completionHandler:nil];
    else [NSWorkspace.sharedWorkspace openApplicationAtURL:url configuration:config completionHandler:nil];
}
- (void)advance:(id)sender {
    if(!self.running||self.probing)return;
    CBSetupStage stage=[self stage];
    if(stage==CBSetupDeveloper){self.developerConfirmed=YES;[self render];[self poll:nil];return;}
    if(stage==CBSetupJS){self.developerConfirmed=YES;self.jsConfirmed=YES;if(self.lastProbe==CBProbeNeedsJS)self.lastProbe=CBProbeUnknown;[self render];}
    if(!safariRunning()){[self openSafari:nil];return;}
    // Explicit click only; periodic probes never ask for Automation consent.
    [self checkWithConsent:YES];
}
- (void)show {
    if(self.running){[self.panel makeKeyAndOrderFront:nil];return;}
    if(!self.panel)[self buildPanel];
    self.running=YES;self.generation++;self.developerConfirmed=NO;self.jsConfirmed=NO;self.developerHint=NO;self.jsHint=NO;self.lastProbe=CBProbeUnknown;
    [self render];
    [self.panel center];[NSApp activateIgnoringOtherApps:YES];[self.panel makeKeyAndOrderFront:nil];
    self.timer=[NSTimer timerWithTimeInterval:1.0 target:self selector:@selector(poll:) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];[self poll:nil];
    if(!safariRunning())[self openSafari:nil];
}
- (void)stop {
    self.running=NO;self.generation++;[self.timer invalidate];self.timer=nil;[self.panel orderOut:nil];
}
- (void)closeWizard:(id)sender {[self stop];}
- (BOOL)windowShouldClose:(NSWindow *)sender {[self stop];return NO;}
@end
