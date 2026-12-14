#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static NSString *const touchID=@"local.chapterbar.touch-duration.surface";
static void drawText(NSString *s,NSPoint p,CGFloat size,NSColor *color){
    [s drawAtPoint:p withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:size],NSForegroundColorAttributeName:color}];
}

@interface DurationSurface : NSView
@property(strong) id identity;
@property double start,origin,maxDisplacement;
@property(copy) void (^record)(double ms,double movement);
@property(copy) void (^discard)(void);
@property BOOL holding;
@end
@implementation DurationSurface
- (NSSize)intrinsicContentSize{return NSMakeSize(620,30);}
- (void)drawRect:(NSRect)dirty{
    [[NSColor colorWithWhite:self.holding?.24:.12 alpha:1] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,1,1) xRadius:7 yRadius:7] fill];
    NSString *label=self.holding?@"측정 중 — 손을 떼세요":@"이곳을 평소처럼 탭하거나 길게 누르세요";
    NSDictionary *attrs=@{NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightMedium],NSForegroundColorAttributeName:NSColor.whiteColor};
    NSSize size=[label sizeWithAttributes:attrs];
    [label drawAtPoint:NSMakePoint((self.bounds.size.width-size.width)/2,(self.bounds.size.height-size.height)/2) withAttributes:attrs];
}
- (void)touchesBeganWithEvent:(NSEvent *)event{
    if(self.identity){[self invalidateSample];return;}
    NSSet<NSTouch *> *touches=[event touchesMatchingPhase:NSTouchPhaseBegan inView:self];
    if(touches.count!=1)return;
    NSTouch *t=touches.anyObject;if(t.type!=NSTouchTypeDirect)return;
    self.identity=t.identity;self.start=event.timestamp;self.origin=[t locationInView:self].x;self.maxDisplacement=0;self.holding=YES;self.needsDisplay=YES;
}
- (void)measure:(NSTouch *)touch{
    self.maxDisplacement=fmax(self.maxDisplacement,fabs([touch locationInView:self].x-self.origin));
}
- (void)touchesMovedWithEvent:(NSEvent *)event{
    for(NSTouch *t in [event touchesMatchingPhase:NSTouchPhaseMoved inView:self])
        if([t.identity isEqual:self.identity])[self measure:t];
}
- (void)touchesEndedWithEvent:(NSEvent *)event{
    for(NSTouch *t in [event touchesMatchingPhase:NSTouchPhaseEnded inView:self]){
        if(![t.identity isEqual:self.identity])continue;
        [self measure:t];double ms=(event.timestamp-self.start)*1000;
        if(isfinite(ms)&&ms>0&&self.maxDisplacement<5){if(self.record)self.record(ms,self.maxDisplacement);}
        else if(self.discard)self.discard();
        self.identity=nil;self.holding=NO;self.needsDisplay=YES;break;
    }
}
- (void)invalidateSample{
    if(self.identity&&self.discard)self.discard();
    self.identity=nil;self.holding=NO;self.needsDisplay=YES;
}
- (void)touchesCancelledWithEvent:(NSEvent *)event{[self invalidateSample];}
@end

@interface Histogram : NSView
@property(strong) NSArray<NSNumber *> *samples;
@end
@implementation Histogram
- (void)drawRect:(NSRect)dirty{
    NSRect bounds=self.bounds;[NSColor.controlBackgroundColor setFill];NSRectFill(bounds);
    CGFloat left=52,bottom=46,right=20,top=22,w=bounds.size.width-left-right,h=bounds.size.height-bottom-top;
    if(w<=0||h<=0)return;
    double maxValue=1000;
    for(NSNumber *n in self.samples)maxValue=fmax(maxValue,n.doubleValue);
    double bin=25;
    while(maxValue/bin>80)bin*=2;
    NSUInteger count=(NSUInteger)ceil(maxValue/bin)+1;
    double range=count*bin;
    NSMutableArray<NSNumber *> *bins=[NSMutableArray arrayWithCapacity:count];
    for(NSUInteger i=0;i<count;i++)[bins addObject:@0];
    NSUInteger peak=1;
    for(NSNumber *n in self.samples){
        NSUInteger i=MIN(count-1,(NSUInteger)floor(n.doubleValue/bin));
        NSUInteger value=bins[i].unsignedIntegerValue+1;bins[i]=@(value);peak=MAX(peak,value);
    }
    NSColor *axis=NSColor.secondaryLabelColor;
    for(int i=0;i<=4;i++){
        CGFloat y=bottom+h*i/4.0;
        [[NSColor separatorColor] setStroke];NSBezierPath *line=[NSBezierPath bezierPath];[line moveToPoint:NSMakePoint(left,y)];[line lineToPoint:NSMakePoint(left+w,y)];[line stroke];
        drawText([NSString stringWithFormat:@"%.1f",peak*i/4.0],NSMakePoint(8,y-6),10,axis);
    }
    CGFloat step=w/count;
    [NSColor.systemBlueColor setFill];
    for(NSUInteger i=0;i<count;i++){
        CGFloat bh=h*bins[i].doubleValue/peak;
        if(bh>0)NSRectFill(NSMakeRect(left+i*step+.5,bottom,MAX(.5,step-1),bh));
    }
    for(int i=0;i<=5;i++){
        CGFloat x=left+w*i/5.0;
        drawText([NSString stringWithFormat:@"%.0f",range*i/5.0],NSMakePoint(x-12,bottom-19),10,axis);
    }
    drawText(@"지속 시간 (ms)",NSMakePoint(left+w/2-35,8),11,axis);
    drawText([NSString stringWithFormat:@"구간 폭 %.0f ms · 빈도",bin],NSMakePoint(left,bounds.size.height-17),11,axis);
    if(!self.samples.count)drawText(@"Touch Bar 입력을 기다리는 중",NSMakePoint(left+w/2-85,bottom+h/2),14,axis);
}
@end

@interface DemoWindow : NSWindow
@property(strong) DurationSurface *surface;
@end
@implementation DemoWindow
- (NSTouchBar *)makeTouchBar{
    NSTouchBar *bar=[NSTouchBar new];NSCustomTouchBarItem *item=[[NSCustomTouchBarItem alloc] initWithIdentifier:touchID];
    item.view=self.surface;item.visibilityPriority=NSTouchBarItemPriorityHigh;
    bar.templateItems=[NSSet setWithObject:item];bar.defaultItemIdentifiers=@[touchID];return bar;
}
@end

@interface Demo : NSObject <NSApplicationDelegate,NSWindowDelegate>
@property(strong) DemoWindow *window;
@property(strong) DurationSurface *surface;
@property(strong) Histogram *histogram;
@property(strong) NSTextField *stats;
@property(strong) NSMutableArray<NSDictionary *> *records;
@property NSUInteger discarded;
@end
@implementation Demo
- (void)applicationDidFinishLaunching:(NSNotification *)note{
    self.records=[NSMutableArray array];
    self.surface=[[DurationSurface alloc] initWithFrame:NSMakeRect(0,0,620,30)];
    self.surface.allowedTouchTypes=NSTouchTypeMaskDirect;
    self.window=[[DemoWindow alloc] initWithContentRect:NSMakeRect(0,0,760,470) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
    self.window.title=@"ChapterBar · Touch Duration Lab";self.window.minSize=NSMakeSize(580,360);self.window.delegate=self;self.window.surface=self.surface;
    NSView *root=self.window.contentView;
    NSStackView *stack=[NSStackView new];stack.orientation=NSUserInterfaceLayoutOrientationVertical;stack.alignment=NSLayoutAttributeLeading;stack.spacing=10;stack.translatesAutoresizingMaskIntoConstraints=NO;[root addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:20],[stack.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-20],[stack.topAnchor constraintEqualToAnchor:root.topAnchor constant:18],[stack.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-18]]];
    NSTextField *title=[NSTextField labelWithString:@"Touch Duration Lab"];title.font=[NSFont systemFontOfSize:22 weight:NSFontWeightSemibold];[stack addArrangedSubview:title];
    [stack addArrangedSubview:[NSTextField wrappingLabelWithString:@"Touch Bar에서 짧게 또는 길게 누르세요. 분류 없이 접촉 지속 시간을 수집합니다."]];
    self.stats=[NSTextField labelWithString:@"표본 0 · 제외 0"];self.stats.font=[NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightRegular];[stack addArrangedSubview:self.stats];
    self.histogram=[Histogram new];self.histogram.translatesAutoresizingMaskIntoConstraints=NO;
    [stack addArrangedSubview:self.histogram];[self.histogram.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;[self.histogram.heightAnchor constraintGreaterThanOrEqualToConstant:180].active=YES;
    [self.histogram setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationVertical];
    NSButton *clear=[NSButton buttonWithTitle:@"초기화" target:self action:@selector(clear:)];
    NSButton *export=[NSButton buttonWithTitle:@"CSV 저장…" target:self action:@selector(export:)];
    NSStackView *buttons=[NSStackView stackViewWithViews:@[clear,export]];buttons.orientation=NSUserInterfaceLayoutOrientationHorizontal;[stack addArrangedSubview:buttons];
    __weak Demo *weak=self;
    self.surface.record=^(double ms,double movement){Demo *d=weak;if(!d)return;[d.records addObject:@{@"duration_ms":@(ms),@"max_displacement_pt":@(movement)}];[d refresh];};
    self.surface.discard=^{Demo *d=weak;if(d){d.discarded++;[d refresh];}};
    [self.window center];[self.window makeKeyAndOrderFront:nil];[NSApp activateIgnoringOtherApps:YES];
}
- (void)refresh{
    self.histogram.samples=[self.records valueForKey:@"duration_ms"];self.histogram.needsDisplay=YES;
    NSNumber *last=self.records.lastObject[@"duration_ms"];
    self.stats.stringValue=last?[NSString stringWithFormat:@"표본 %lu · 마지막 %.1f ms · 제외 %lu",(unsigned long)self.records.count,last.doubleValue,(unsigned long)self.discarded]:[NSString stringWithFormat:@"표본 0 · 제외 %lu",(unsigned long)self.discarded];
}
- (void)clear:(id)sender{[self.records removeAllObjects];self.discarded=0;[self refresh];}
- (void)export:(id)sender{
    NSSavePanel *panel=[NSSavePanel savePanel];panel.nameFieldStringValue=@"touch-durations.csv";panel.allowedFileTypes=@[@"csv"];
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result){
        if(result!=NSModalResponseOK)return;
        NSMutableString *csv=[NSMutableString stringWithString:@"sample,duration_ms,max_displacement_pt\n"];
        NSUInteger i=0;for(NSDictionary *r in self.records)[csv appendFormat:@"%lu,%.3f,%.3f\n",(unsigned long)++i,[r[@"duration_ms"] doubleValue],[r[@"max_displacement_pt"] doubleValue]];
        NSError *error=nil;if(![csv writeToURL:panel.URL atomically:YES encoding:NSUTF8StringEncoding error:&error])[[NSAlert alertWithError:error] runModal];
    }];
}
- (void)windowDidResignKey:(NSNotification *)note{[self.surface invalidateSample];}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender{return YES;}
@end
int main(int argc,const char *argv[]){@autoreleasepool{NSApplication *app=NSApplication.sharedApplication;[app setActivationPolicy:NSApplicationActivationPolicyRegular];__attribute__((objc_precise_lifetime)) Demo *delegate=[Demo new];app.delegate=delegate;[app run];}return 0;}
