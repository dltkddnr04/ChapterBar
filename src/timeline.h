#ifndef CB_TIMELINE_H
#define CB_TIMELINE_H
#import <Cocoa/Cocoa.h>
#import "adaptive_touch.h"
#import "request_state.h"
@interface Timeline : NSView
@property(strong) NSDictionary *state;
@property(strong) NSImage *heatImage;
@property(copy) NSString *heatImageKey;
@property(copy) void (^command)(NSString *,double,NSString *);
@property(copy) NSString *scrubGesture;
@property double lastScrubSend;
@property double received;
@property BOOL dragging;
@property double dragTime, originX, inputBeganAt;
@property TBTouchModel touchModel;
@property double inputThreshold;
@property BOOL moved;
@property(readonly) BOOL pendingSeek;
@property CBSeekState seekState;
@property double pendingTime, pendingSince, pendingDeadline;
@property(copy) NSString *pendingVideoID;
@property(strong) id touchIdentity;
@property(copy) NSString *dragVideoID;
@property TBTimeFade timeFade;
@property TBChapterFade chapterFade;
@property(copy) NSString *shownChapterTitle;
@property(copy) NSString *otherChapterTitle;
@property(strong) NSTimer *timeFadeTimer;
@property(copy) NSArray *geometryChapters;
@property double geometryWidth,geometryDuration;
@property(strong) NSData *geometrySegments;
@property(strong) NSBezierPath *geometryMask,*geometryTrack;
- (void)clearPending;
- (void)finishSeek:(CBSeekState)result;
- (void)clearState;
- (void)acceptState:(NSDictionary *)obj;
- (void)stopTimeFadeTimer;
- (void)drawStatic;
- (void)drawDynamic;
@property(strong) NSView *staticView,*dynamicView;
@end
@interface Timeline (Input)
- (void)sendScrubPreview;
- (void)persistTouchModel;
- (void)resetTouchLearning;
- (void)expireTouchLearning;
- (void)cancelInput;
@end
#endif
