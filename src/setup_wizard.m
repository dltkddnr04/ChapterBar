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
@property(strong) NSArray<NSImageView *> *markers;
@property(strong) NSArray<NSTextField *> *steps,*details;
@property(strong) NSButton *advance,*openSafariButton,*closeButton;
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
    self.panel=[[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,490,308) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    self.panel.title=NSLocalizedString(@"Set Up ChapterBar", nil);self.panel.releasedWhenClosed=NO;
    self.panel.delegate=self;self.panel.floatingPanel=YES;self.panel.hidesOnDeactivate=NO;
    NSView *content=self.panel.contentView;
    NSStackView *stack=[NSStackView new];stack.orientation=NSUserInterfaceLayoutOrientationVertical;
    stack.alignment=NSLayoutAttributeLeading;stack.spacing=12;stack.translatesAutoresizingMaskIntoConstraints=NO;
    [content addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-20],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:20]]];
    NSTextField *title=[NSTextField labelWithString:NSLocalizedString(@"Connect to Safari", nil)];
    title.font=[NSFont systemFontOfSize:18 weight:NSFontWeightSemibold];
    NSImageView *brand=[[NSImageView alloc] initWithFrame:NSZeroRect];
    brand.image=NSApp.applicationIconImage;brand.imageScaling=NSImageScaleProportionallyUpOrDown;
    brand.translatesAutoresizingMaskIntoConstraints=NO;
    [NSLayoutConstraint activateConstraints:@[[brand.widthAnchor constraintEqualToConstant:48],[brand.heightAnchor constraintEqualToConstant:48]]];
    NSStackView *header=[NSStackView stackViewWithViews:@[brand,title]];
    header.orientation=NSUserInterfaceLayoutOrientationHorizontal;header.alignment=NSLayoutAttributeCenterY;header.spacing=10;
    [stack addArrangedSubview:header];
    NSMutableArray *markers=[NSMutableArray array],*details=[NSMutableArray array],*steps=[NSMutableArray array];
    for(NSString *name in @[NSLocalizedString(@"Enable web developer features", nil),NSLocalizedString(@"Allow JavaScript from Apple Events", nil),NSLocalizedString(@"Allow Safari control and verify the connection", nil)]){
        // These rows report Safari's state. Only the footer contains controls.
        NSImageView *marker=[NSImageView new];
        marker.imageScaling=NSImageScaleProportionallyUpOrDown;
        [marker setAccessibilityElement:NO];
        NSTextField *step=[NSTextField labelWithString:name];
        NSTextField *detail=[NSTextField wrappingLabelWithString:@""];
        detail.font=[NSFont systemFontOfSize:12];detail.textColor=NSColor.secondaryLabelColor;
        detail.preferredMaxLayoutWidth=426;
        NSStackView *text=[NSStackView stackViewWithViews:@[step,detail]];
        text.orientation=NSUserInterfaceLayoutOrientationVertical;text.alignment=NSLayoutAttributeLeading;text.spacing=4;
        NSStackView *row=[NSStackView stackViewWithViews:@[marker,text]];
        row.alignment=NSLayoutAttributeTop;row.spacing=8;
        [stack addArrangedSubview:row];
        [NSLayoutConstraint activateConstraints:@[
            [marker.widthAnchor constraintEqualToConstant:16],[marker.heightAnchor constraintEqualToConstant:16],
            [text.widthAnchor constraintEqualToAnchor:stack.widthAnchor constant:-24],
            [detail.widthAnchor constraintLessThanOrEqualToAnchor:text.widthAnchor]]];
        [markers addObject:marker];[steps addObject:step];[details addObject:detail];
    }
    self.markers=markers;self.steps=steps;self.details=details;
    self.status=[NSTextField wrappingLabelWithString:NSLocalizedString(@"Checking settings…", nil)];
    self.status.font=[NSFont systemFontOfSize:12];self.status.textColor=NSColor.secondaryLabelColor;
    self.status.translatesAutoresizingMaskIntoConstraints=NO;
    [content addSubview:self.status];
    self.openSafariButton=[NSButton buttonWithTitle:NSLocalizedString(@"Open Safari", nil) target:self action:@selector(openSafari:)];
    self.openSafariButton.translatesAutoresizingMaskIntoConstraints=NO;
    [content addSubview:self.openSafariButton];
    self.advance=[NSButton buttonWithTitle:NSLocalizedString(@"Continue",nil) target:self action:@selector(advance:)];
    self.closeButton=[NSButton buttonWithTitle:NSLocalizedString(@"Later",nil) target:self action:@selector(closeWizard:)];
    self.advance.keyEquivalent=@"\r";self.closeButton.keyEquivalent=@"\e";
    NSStackView *buttons=[NSStackView stackViewWithViews:@[self.closeButton,self.advance]];
    buttons.spacing=8;buttons.translatesAutoresizingMaskIntoConstraints=NO;
    [content addSubview:buttons];
    [NSLayoutConstraint activateConstraints:@[
        [buttons.trailingAnchor constraintEqualToAnchor:stack.trailingAnchor],
        [buttons.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-20],
        [self.openSafariButton.leadingAnchor constraintEqualToAnchor:stack.leadingAnchor],
        [self.openSafariButton.centerYAnchor constraintEqualToAnchor:buttons.centerYAnchor],
        [self.status.leadingAnchor constraintEqualToAnchor:stack.leadingAnchor],
        [self.status.trailingAnchor constraintEqualToAnchor:stack.trailingAnchor],
        [self.status.bottomAnchor constraintEqualToAnchor:buttons.topAnchor constant:-12],
        [stack.bottomAnchor constraintLessThanOrEqualToAnchor:self.status.topAnchor constant:-12]]];
}
- (CBSetupStage)stage {
    return cb_setup_stage(self.developerHint||self.developerConfirmed,self.jsHint||self.jsConfirmed,self.lastProbe);
}
- (void)render {
    CBSetupStage stage=[self stage];BOOL done=stage==CBSetupComplete;
    for(NSUInteger i=0;i<self.steps.count;i++){
        BOOL complete=i<(NSUInteger)stage,current=i==(NSUInteger)stage;
        NSImageView *marker=self.markers[i];
        NSImage *image=nil;
        if(@available(macOS 11.0,*)){
            NSString *symbol=complete?@"checkmark.circle.fill":current?@"largecircle.fill.circle":@"circle";
            image=[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
        }
        marker.image=image?:[NSImage imageNamed:complete?NSImageNameMenuOnStateTemplate:current?NSImageNameStatusPartiallyAvailable:NSImageNameStatusNone];
        marker.contentTintColor=complete||current?NSColor.controlAccentColor:NSColor.tertiaryLabelColor;
        NSTextField *step=self.steps[i];
        step.font=[NSFont systemFontOfSize:13 weight:current?NSFontWeightSemibold:NSFontWeightRegular];
        step.textColor=current?NSColor.labelColor:NSColor.secondaryLabelColor;
        step.accessibilityLabel=complete?NSLocalizedString(@"Completed",nil):current?NSLocalizedString(@"Current step",nil):NSLocalizedString(@"Pending",nil);
        self.details[i].hidden=!current;
    }
    self.details[0].stringValue=NSLocalizedString(@"In Safari, press ⌘, and open Advanced. Select “Show features for web developers.”", nil);
    self.details[1].stringValue=NSLocalizedString(@"In Safari Settings, open Developer → Automation and select “Allow JavaScript from Apple Events.” In older versions, use the Develop menu.", nil);
    self.details[2].stringValue=self.lastProbe==CBProbeNoTab?NSLocalizedString(@"Open a webpage in Safari to check the connection.", nil):self.lastProbe==CBProbeNeedsAutomation?NSLocalizedString(@"Click Check Connection and allow ChapterBar to control Safari. If you denied access, enable it in System Settings → Privacy & Security → Automation.", nil):NSLocalizedString(@"Check that ChapterBar can run JavaScript in Safari.", nil);
    self.advance.title=stage==CBSetupConnect?NSLocalizedString(@"Check Connection", nil):NSLocalizedString(@"Continue", nil);
    self.closeButton.title=done?NSLocalizedString(@"Done",nil):NSLocalizedString(@"Later",nil);
    self.advance.hidden=done;self.advance.enabled=!self.probing;
    self.openSafariButton.hidden=done;
    self.openSafariButton.title=self.lastProbe==CBProbeNoTab?NSLocalizedString(@"Open YouTube", nil):NSLocalizedString(@"Open Safari", nil);
    self.status.stringValue=done?NSLocalizedString(@"Connected", nil):stage<CBSetupConnect?NSLocalizedString(@"If the next step doesn’t appear after you enable the setting, click Continue.", nil):NSLocalizedString(@"Checking connection…", nil);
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
            BOOL changed=dev!=self.developerHint||js!=self.jsHint||probe!=self.lastProbe;
            self.developerHint=dev;self.jsHint=js;self.lastProbe=probe;
            if(changed||!self.advance.enabled)[self render];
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
    if(!self.running)return;
    self.running=NO;self.generation++;[self.timer invalidate];self.timer=nil;[self.panel orderOut:nil];
    if(self.didStop)self.didStop();
}
- (void)closeWizard:(id)sender {[self stop];}
- (BOOL)windowShouldClose:(NSWindow *)sender {[self stop];return NO;}
@end
