// Use the same AppKit event loop as ChapterBar. Manually pumping NSRunLoop
// changes SwiftUI's animation scheduling and autorelease pool lifetime.
#import "platform.h"
#import <QuartzCore/QuartzCore.h>
#import <mach/mach.h>
#import <sys/resource.h>

static double cpuSeconds(void) {
    struct rusage r;
    getrusage(RUSAGE_SELF, &r);
    return r.ru_utime.tv_sec + r.ru_stime.tv_sec + (r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6;
}

static double footprintMiB(void) {
    task_vm_info_data_t info = {0};
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return -1;
    return info.phys_footprint / 1048576.;
}

@interface ProfileTimeline : Timeline
@property NSUInteger draws, readings;
@property(copy) NSString *previous;
@property double drawSeconds, maxDraw;
@end
@implementation ProfileTimeline
- (void)drawDynamic {
    double start = CACurrentMediaTime();
    [super drawDynamic];
    double spent = CACurrentMediaTime() - start;
    _draws++;
    _drawSeconds += spent;
    _maxDraw = fmax(_maxDraw, spent);
}
- (void)drawClockLabel:(NSString *)text rect:(NSRect)rect attributes:(NSDictionary *)attr alpha:(CGFloat)alpha upper:(BOOL)upper {
    if (![text isEqual:_previous]) {
        self.previous = text;
        _readings++;
    }
    [super drawClockLabel:text rect:rect attributes:attr alpha:alpha upper:upper];
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 3) return 2;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        NSArray *args = NSProcessInfo.processInfo.arguments;
        NSString *mode = args[1];
        double seconds = [args[2] doubleValue];
        BOOL mixed = [mode isEqual:@"mixed"];
        ProfileTimeline *view = [[ProfileTimeline alloc] initWithFrame:NSMakeRect(0, 0, 555, 30)];
        view.displayMode = [mode isEqual:@"carousel"] ? CB_MODE_CAROUSEL : CB_MODE_WIDE;
        NSTouchBar *bar = nil;
        NSWindow *window = nil;
        if ([args containsObject:@"--touch-bar"]) {
            bar = [NSTouchBar new];
            NSCustomTouchBarItem *item = [[NSCustomTouchBarItem alloc] initWithIdentifier:@"local.chapterbar.profile"];
            item.view = view;
            item.visibilityPriority = NSTouchBarItemPriorityHigh;
            bar.templateItems = [NSSet setWithObject:item];
            bar.defaultItemIdentifiers = @[item.identifier];
            if (!CBVoidCall(NSTouchBar.class, NSSelectorFromString(@"presentSystemModalTouchBar:systemTrayItemIdentifier:"), @[bar, NSNull.null])) return 3;
        } else {
            window = [[NSWindow alloc] initWithContentRect:NSMakeRect(24, 64, 555, 30)
                                               styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
            window.ignoresMouseEvents = YES;
            window.backgroundColor = NSColor.blackColor;
            window.contentView = view;
            [window orderBack:nil];
        }
        NSArray *chapters = @[@{@"start":@0, @"title":@"Introduction"}, @{@"start":@280, @"title":@"Startup"},
                              @{@"start":@560, @"title":@"The clock"}, @{@"start":@690, @"title":@"Conclusion"}];
        double start = CACurrentMediaTime() + 1.5;
        __block double last = 0, cpu = 0, nextReport = 0;
        __block NSUInteger samples = 0;
        [NSTimer scheduledTimerWithTimeInterval:.05 repeats:YES block:^(NSTimer *timer) {
            double now = CACurrentMediaTime(), t = now - start;
            if (t >= 0 && (!view.window || (!last && !view.draws))) {
                fprintf(stderr, "Test view is detached or did not render.\n");
                exit(4);
            }
            if (t >= nextReport) {
                if (last) {
                    printf("%.2f,%s,%lu,%lu,%lu,%.3f,%.2f,%.3f,%.3f\n", t,
                           view.displayMode == CB_MODE_WIDE ? "wide" : "carousel",
                           (unsigned long)samples, (unsigned long)view.draws, (unsigned long)view.readings,
                           100 * (cpuSeconds() - cpu) / (now - last), footprintMiB(),
                           1000 * view.drawSeconds, 1000 * view.maxDraw);
                } else {
                    printf("elapsed_s,mode,polls,draws,reading_changes,cpu_pct,footprint_mib,dynamic_draw_ms,max_dynamic_draw_ms\n");
                }
                fflush(stdout);
                if (t >= seconds) {
                    [timer invalidate];
                    if (bar) CBVoidCall(NSTouchBar.class, NSSelectorFromString(@"dismissSystemModalTouchBar:"), @[bar]);
                    [window orderOut:nil];
                    [NSApp terminate:nil];
                    return;
                }
                view.draws = view.readings = samples = 0;
                view.drawSeconds = view.maxDraw = 0;
                cpu = cpuSeconds();
                last = now;
                nextReport = fmin(seconds, 60 * (floor(t / 60) + 1));
            }
            double phase = fmod(fmax(0, t), 60);
            if (mixed) {
                view.displayMode = ((int)(fmax(0, t) / 60) % 2) ? CB_MODE_CAROUSEL : CB_MODE_WIDE;
                [view selectRemainingTime:phase >= 15 && phase < 35];
            }
            BOOL paused = [mode isEqual:@"paused"] || (mixed && phase >= 50 && phase < 55);
            BOOL scrub = [mode isEqual:@"scrub"] || (mixed && phase >= 45 && phase < 50);
            double time = paused ? 598.4 : scrub ? 430 + sin(t) * 200 : 597.2 + fmod(t, 80);
            [view acceptState:@{@"id":@"video", @"documentToken":@"doc", @"duration":@863, @"time":@(time),
                                @"paused":@(paused), @"rate":@1, @"advancing":@(!paused), @"seeking":@NO,
                                @"scrubbing":@(scrub), @"scrubTime":@(scrub ? time : 0),
                                @"chapters":chapters, @"diagnostics":@{}}];
            samples++;
        }];
        [NSApp run];
    }
    return 0;
}
