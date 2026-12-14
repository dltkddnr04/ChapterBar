#ifndef CB_SAFARI_TRANSPORT_H
#define CB_SAFARI_TRANSPORT_H
#import <Foundation/Foundation.h>
extern NSString *const fullscreenPredicate;
extern NSString *const cbRouteMiss;
// Calls must be serialized on the Safari queue.
NSString *evalJS(NSString *js,BOOL *failed,NSString *expectedDocument,NSString *routeDocument,BOOL fullscreen,NSString *fastJS);
#endif
