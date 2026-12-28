#import <Cocoa/Cocoa.h>
@interface CBSetupWizard : NSObject <NSWindowDelegate>
@property(nonatomic,readonly,getter=isRunning) BOOL running;
- (instancetype)initWithQueue:(dispatch_queue_t)queue;
@property(copy) void (^didStop)(void);
- (void)show;
- (void)stop;
@end
