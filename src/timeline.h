#ifndef CB_TIMELINE_H
#define CB_TIMELINE_H
#import <Cocoa/Cocoa.h>
#import "adaptive_touch.h"
#import "request_state.h"
#import "display_modes.h"
FOUNDATION_EXPORT void CBDrawTextRun(NSCache *lines,NSString *text,NSDictionary *attributes,NSSize size,NSPoint origin);
FOUNDATION_EXPORT NSString *CBFitTitle(NSString *title,CGFloat width,NSDictionary *font);
// Verified chapters are sorted and start at zero. Use the same boundary rule
// for drawing, hit testing and release, including the exact end of a video.
static inline NSUInteger CBChapterIndex(NSArray *chapters,double time){
    NSUInteger lo=0,hi=chapters.count;
    if(!hi)return NSNotFound;
    while(lo+1<hi){
        NSUInteger mid=lo+(hi-lo)/2;
        if([chapters[mid][@"start"] doubleValue]<=time)lo=mid;else hi=mid;
    }
    return lo;
}
FOUNDATION_EXPORT NSArray *CBTimelineChapters(NSDictionary *state);
FOUNDATION_EXPORT NSData *CBTrackSegments(NSArray *chapters,double x,double span,double duration,NSBezierPath *bars);
@interface Timeline : NSView
@property(nonatomic) CBDisplayMode displayMode;
@property BOOL remainingTime,clockLocked,clockTracking;
@property(copy) void (^clockChanged)(BOOL remaining);
@property BOOL clockFading;
- (void)drawClockLabel:(NSString *)label rect:(NSRect)rect attributes:(NSDictionary *)attributes alpha:(CGFloat)alpha upper:(BOOL)upper;
- (void)selectRemainingTime:(BOOL)remaining;
- (NSString *)clockAt:(double)time duration:(double)duration total:(NSString *)label;
- (CBClockWidths)clockWidthsForTotal:(NSString *)total attributes:(NSDictionary *)attributes;
@property(nonatomic) CBDisplayMode renderedMode;
@property(nonatomic) BOOL resizingTrack;
@property(nonatomic) double wideFraction, resizeProgress, contentFade;
@property(nonatomic,readonly) double modeLabelAlpha;
@property(nonatomic,readonly) BOOL modeTransitionActive;
@property CBModeMotion wideMotion,carouselMotion,carouselExpandMotion;
@property CBCarouselPan carouselPan;
@property CBScrollWheel carouselWheel;
@property CBTitleScroll titleScroll;
@property CBCarouselFill carouselFill;
@property CBCarouselEdgeState carouselEdgeState;
@property CBCarouselEdges carouselEdges;
@property double carouselFillEdge;
@property(strong) NSTimer *carouselHoldTimer;
@property double carouselHoldDeadline,carouselScrubStart,carouselScrubEnd;
@property NSInteger carouselPressedIndex,carouselExpandedIndex;
@property BOOL carouselScrubbing;
@property NSRect modeTrackRect,modeInputRect,carouselViewport;
@property CBWideLayout wideRenderedLayout;
@property CBWideFade wideTitleFade;
@property(copy) NSArray *wideShownTitleKey;
@property double modeClockWidth,modeClockDuration;
@property CBClockWidths modeClockWidths;
@property CBModeMotion clockMotion;
@property BOOL modeClockHeld;
@property(copy) NSString *modeClockTotal;
@property(copy) NSArray *carouselChapters;
@property(copy) NSData *carouselGeometry;
@property(weak) NSArray *measuredChapters;
@property(strong) NSData *carouselTitleSizes;
@property(strong) NSOperation *carouselMeasurement;
@property double carouselLength,carouselCachedWidth,carouselMaxTitleWidth,carouselOffset,carouselOriginX,carouselOriginOffset,carouselBrowseUntil;
@property NSInteger carouselActive;
@property BOOL carouselTracking,carouselMoved;
@property(copy) NSString *carouselVideoID,*carouselDocumentToken;
@property(strong) NSCache<NSString *,NSValue *> *modeTitleSizes;
@property(strong) NSCache<NSString *,id> *modeTitleLines;
@property(strong) NSMutableDictionary<NSArray *,NSValue *> *modeMarquees;
@property(strong) NSMutableSet<NSArray *> *modeMarqueeVisible;
@property BOOL modeMarqueeAnimating;
@property double modeWakeAt,modeScheduledWakeAt;
// Last painted media time and next playback boundary (zero without a playback wake).
@property double modeFrameTime,modeNextFrameTime;
@property(strong) NSTimer *modeWakeTimer;
@property(copy) NSArray *wideGeometryChapters;
@property(copy) NSData *wideGeometrySegments,*wideLabelRanges;
@property NSSize wideLabelSpans;
@property(strong) NSBezierPath *wideGeometryMask,*wideGeometryBars;
@property NSRect wideGeometryRect;
@property double wideGeometryDuration;
@property(strong) NSDictionary *state;
@property(strong) NSImage *heatImage;
@property(copy) NSString *heatImageKey;
@property(nonatomic) BOOL hideChapterNames,hideHeatmap;
@property(nonatomic,readonly) BOOL trackHasLabels;
- (void)measureTrackLabels:(NSArray *)chapters geometry:(NSData *)geometry moving:(BOOL)moving;
- (CBTrackLayout)trackLayout;
@property(copy) void (^command)(NSString *,double,NSString *);
@property(copy) NSString *scrubGesture;
@property double received;
@property TBScrubBlend browserScrubBlend;
@property(nonatomic) BOOL dragging;
@property(copy) void (^draggingChanged)(void);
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
@property(strong) NSTimer *frameTimer;
@property(copy) NSArray *geometryChapters;
@property double geometryWidth,geometryDuration;
@property(strong) NSData *geometrySegments;
@property(strong) NSBezierPath *geometryMask,*geometryTrack;
- (void)clearPending;
- (void)finishSeek:(CBSeekState)result;
- (void)clearState;
- (void)acceptState:(NSDictionary *)obj;
- (void)stopFrameDriver;
- (void)drawHeatInRect:(NSRect)rect;
- (void)drawWideHeatInRect:(NSRect)rect resizingClock:(BOOL)resizingClock;
- (void)drawStatic;
- (void)drawTrackInRect:(NSRect)band geometry:(NSData *)geometry bars:(NSBezierPath *)bars time:(double)time transient:(BOOL)transient;
- (void)drawProgress:(NSData *)geometry at:(CGFloat)playhead transient:(BOOL)transient;
- (void)drawDynamic;
- (BOOL)drawLabelStrip:(NSArray *)chapters geometry:(NSData *)geometry excluding:(long)first and:(long)second;
- (NSSize)bottomPrefixWidths:(NSString *)first;
- (BOOL)drawBottomLabel:(NSString *)title inRect:(NSRect)rect alpha:(double)alpha moving:(BOOL)moving widths:(NSSize)widths;
- (void)scheduleFrameAt:(double)now continuous:(BOOL)continuous time:(double)t pointsPerSecond:(double)speed chapterEnd:(double)end;
- (void)updateFrameDriver:(BOOL)needed;
- (double)displayTimeAt:(double)now;
- (void)setDisplayMode:(CBDisplayMode)displayMode;
@property(strong) NSView *staticView,*dynamicView;
@end
@interface Timeline (DisplayModes)
@property(readonly) BOOL reduceScrollMotion;
- (void)drawWaitingLabel;
- (void)resetModeLayout;
- (void)resetModeLayoutKeepingClock:(BOOL)keep;
- (void)drawAlternateMode;
- (void)prepareCarouselTitles;
- (void)updateAlternateLayoutAt:(double)now time:(double)time;
- (BOOL)beginTitleAt:(CGFloat)x time:(double)timestamp;
- (void)moveTitleTo:(CGFloat)x release:(BOOL)release time:(double)timestamp;
- (BOOL)beginCarouselAt:(CGFloat)x time:(double)timestamp;
- (void)moveCarouselTo:(CGFloat)x time:(double)timestamp;
- (void)activateCarouselHoldAt:(double)now;
- (void)endCarouselAt:(CGFloat)x time:(double)timestamp;
- (void)cancelCarouselInput;
@end
@interface Timeline (Input)
- (void)beginX:(CGFloat)x;
- (void)beginX:(CGFloat)x at:(double)timestamp;
- (void)moveInputToX:(CGFloat)x at:(double)timestamp;
- (void)updateDragX:(CGFloat)x;
- (void)endX:(CGFloat)x at:(double)timestamp;
- (void)sendScrubPreview;
- (void)persistTouchModel;
- (void)resetTouchLearning;
- (void)expireTouchLearning;
- (void)observeTouch:(double)held;
- (void)cancelInput;
@end
#endif
