#import <Foundation/Foundation.h>
@interface CBLiveBridge : NSObject
@property(nonatomic,readonly) uint16_t port;
@property(nonatomic,readonly,copy) NSString *token;
@property(nonatomic,readonly) BOOL connected;
@property(nonatomic,copy) void (^onMessage)(NSDictionary *);
@property(nonatomic,copy) void (^onDisconnect)(void);
- (void)start;
- (void)stop;
- (BOOL)send:(NSDictionary *)message;
@end
