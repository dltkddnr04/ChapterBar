#ifndef CB_SAFARI_TRANSPORT_H
#define CB_SAFARI_TRANSPORT_H
#import <Foundation/Foundation.h>
#import "interaction.h"
TBSafariContext CBCurrentSafariContext(void);
extern NSString *const fullscreenPredicate;
extern NSString *const cbRouteMiss;
// Calls must be serialized on the Safari queue.
typedef NSString * (^CBBootstrap)(void);
NSString *evalJS(CBBootstrap bootstrap,BOOL *failed,NSString *expectedDocument,NSString *routeDocument,BOOL fullscreen,NSString *fastJS);
// Safari queue only. Reset timestamps, never skip target validation.
void CBResetSafariDiscoveryThrottle(void);
// Strict read-only absence proof for update handoff, never a cached route.
BOOL CBVerifySafariIdle(TBSafariContext expected);
NSString *evalJSWithDiscoveryPriority(CBBootstrap bootstrap,BOOL *failed,NSString *expectedDocument,NSString *routeDocument,BOOL fullscreen,NSString *fastJS,BOOL transitioning);
#endif
