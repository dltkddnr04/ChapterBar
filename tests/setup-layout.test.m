#import "../src/setup_wizard.h"
#import "../src/setup_state.h"
#include <assert.h>

// Only construct the views. Showing the wizard would probe a real browser.
@interface CBSetupWizard (LayoutTest)
- (void)buildPanel;
- (void)render;
@end

static NSRect boundsIn(NSView *view,NSView *parent){
    NSRect frame=[view convertRect:view.bounds toView:parent];
    assert(NSContainsRect(parent.bounds,frame));
    return frame;
}

// AppKit includes decorative margins in a button's frame on some releases.
// Check containment of the whole frame, then measure the same rectangles
// the stack view uses for spacing its buttons.
static NSRect buttonIn(NSButton *button,NSView *parent){
    (void)boundsIn(button,parent);
    NSRect bezel=[button alignmentRectForFrame:button.frame];
    assert(!NSIsEmptyRect(bezel));
    return [button.superview convertRect:bezel toView:parent];
}

int main(void){@autoreleasepool{
    [NSApplication sharedApplication];
    CBSetupWizard *wizard=[[CBSetupWizard alloc] initWithQueue:dispatch_get_main_queue()];
    [wizard buildPanel];
    NSPanel *panel=[wizard valueForKey:@"panel"];
    NSView *content=panel.contentView;
    NSArray<NSTextField *> *steps=[wizard valueForKey:@"steps"],*details=[wizard valueForKey:@"details"];
    NSArray<NSImageView *> *markers=[wizard valueForKey:@"markers"];
    NSButton *advance=[wizard valueForKey:@"advance"],*close=[wizard valueForKey:@"closeButton"];
    NSButton *open=[wizard valueForKey:@"openSafariButton"];
    NSTextField *status=[wizard valueForKey:@"status"];
    assert(steps.count==3&&details.count==3&&markers.count==3);
    assert([advance.keyEquivalent isEqual:@"\r"]&&[close.keyEquivalent isEqual:@"\e"]);
    BOOL measured=NO;
    for(NSString *appearance in @[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]){
        panel.appearance=[NSAppearance appearanceNamed:appearance];
        for(NSNumber *probe in @[@(CBProbeUnknown),@(CBProbeNeedsJS),@(CBProbeNeedsAutomation),
                                  @(CBProbeNoTab),@(CBProbeReady),@(CBProbeUnknown)]){
            BOOL configured=probe.intValue!=CBProbeUnknown;
            [wizard setValue:@(configured) forKey:@"developerConfirmed"];
            [wizard setValue:@(configured) forKey:@"jsConfirmed"];
            [wizard setValue:probe forKey:@"lastProbe"];
            [wizard render];[content layoutSubtreeIfNeeded];
            CBSetupStage stage=cb_setup_stage(configured,configured,probe.intValue);
            BOOL done=stage==CBSetupComplete;
            assert(!wizard.isRunning&&!panel.visible);
            assert(advance.hidden==done&&open.hidden==done);
            NSRect footer=boundsIn(status,content),later=buttonIn(close,content);
            assert(!NSIntersectsRect(footer,later));
            if(!done){
                NSRect primary=buttonIn(advance,content),browser=buttonIn(open,content);
                CGFloat gap=NSMinX(primary)-NSMaxX(later);
                if(!measured){
                    CGFloat outer=NSMinX(boundsIn(advance,content))-NSMaxX(boundsIn(close,content));
                    fprintf(stderr,"Setup buttons: frame gap %.1f pt, alignment gap %.1f pt\n",outer,gap);
                    measured=YES;
                }
                assert(NSMaxX(browser)<NSMinX(later)&&fabs(gap-8)<1);
                assert(!NSIntersectsRect(footer,primary)&&!NSIntersectsRect(footer,browser));
            }
            for(NSUInteger i=0;i<steps.count;i++){
                assert(markers[i].image&&![markers[i] isAccessibilityElement]);
                assert(steps[i].accessibilityLabel.length&&steps[i].stringValue.length);
                assert(details[i].hidden==(stage!=i));
                NSRect label=boundsIn(steps[i],content);
                assert(NSMaxX(boundsIn(markers[i],content))<NSMinX(label));
                assert(!NSIntersectsRect(label,footer));
                if(stage==i){
                    NSRect help=boundsIn(details[i],content);
                    assert(fabs(NSMinX(help)-NSMinX(label))<1);
                    assert(!NSIntersectsRect(help,footer)&&!NSIntersectsRect(help,label));
                    assert(NSHeight(help)+1>=details[i].fittingSize.height);
                }
            }
        }
    }
    printf("PASS: %s setup steps, button layout and keyboard shortcuts in light and dark appearances\n",
           NSBundle.mainBundle.preferredLocalizations.firstObject.UTF8String);
    return 0;
}}
