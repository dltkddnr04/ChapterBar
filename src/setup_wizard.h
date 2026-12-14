#import <Cocoa/Cocoa.h>
@interface CBSetupWizard : NSObject <NSWindowDelegate>
@property(nonatomic,readonly,getter=isRunning) BOOL running;
- (instancetype)initWithQueue:(dispatch_queue_t)queue;
- (void)show;
- (void)stop;
@end
