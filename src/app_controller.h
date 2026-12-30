#ifndef CB_APP_CONTROLLER_H
#define CB_APP_CONTROLLER_H
#import <Cocoa/Cocoa.h>
#import "timeline.h"
#import "setup_wizard.h"
#import "request_state.h"
@class CBStatusMenu;
@interface Delegate : NSObject <NSApplicationDelegate, NSMenuDelegate>
@property(strong) Timeline *timeline;
@property CBDisplayMode preferredMode;
- (void)applyPreferredModeForChapters:(NSArray *)chapters;
@property(strong) NSTouchBar *bar;
@property(strong) NSObject *departureToken;
- (BOOL)fadeOutPresentation;
@property(strong) NSButton *playButton;
@property(strong) NSView *nativeButtonOwner;
@property(strong) NSImage *playIcon,*pauseIcon;
@property NSInteger lastPlaybackIcon;
@property NSUInteger commandEpoch, presentationEpoch;
@property(strong) NSCustomTouchBarItem *tray;
@property(strong) NSStatusItem *status;
@property(strong) CBStatusMenu *displayModeMenu,*clockMenu;
@property(strong) NSMenuItem *clockLockItem;
@property(strong) NSMenuItem *modeMenuItem,*namesItem,*heatItem,*updateMenuItem;
@property BOOL updating,autoUpdateEnabled,updateMenuTracking;
@property(nonatomic) BOOL autoUpdateDrainingPoll;
@property(strong) NSMenuItem *autoUpdateMenuItem;
@property(strong) NSTimer *autoUpdateTimer;
@property(copy) NSString *autoUpdateStage,*autoUpdateTarget;
@property double autoUpdateNextCheck,autoUpdateIdleSince,autoUpdatePreparedAt;
@property(copy) NSString *playbackRequest;
@property BOOL playbackDesiredPaused,playbackDelivered;
@property double playbackDeadline;
@property(strong) CBSetupWizard *setupWizard;
@property(nonatomic,strong) dispatch_source_t sessionTimer;
@property(nonatomic) double sessionWakeAt;
@property(strong) NSString *stateJS,*scrubJS,*combinedJS,*sessionJS;
@property(copy) NSString *bridgeOwner;
@property double lastPollAt,lastFullPollAt,targetUncertainSince;
@property double lastPreviewAt,lastPreviewTarget;
@property(copy) NSString *lastPreviewGesture;
@property CBTargetState targetState;
@property(readonly) BOOL targetUncertain;
@property BOOL presented, enabled;
@property CBRequestState requestState;
@property(readonly) BOOL polling,busy;
@property BOOL panelAttached,readTimedOut;
@property double lastShowAt;
@property unsigned int presentationRetries;
@property int instanceFD;
@property BOOL emptyEscapeConfigured;
@property double reopenNotBefore, bridgeRetryAt;
@property double transitionStartedAt,transitionUntil;
@property NSUInteger transitionSequence;
@property BOOL discoveryResetPending,invalidatingPresentation;
@property NSUInteger activityEpoch;
@property BOOL autoUpdateMetadataUnconfirmed;
@property unsigned int bridgeFailures;
@property(copy) dispatch_block_t pendingCommand;
@property double pendingCommandDeadline;
@property(copy) NSString *deferredOp,*deferredGesture,*deferredDocument,*deferredVideo;
@property(strong) NSNumber *deferredRevision;
@property double deferredTime,deferredDeadline;
@property NSUInteger deferredPresentation;
@property(copy) NSString *lastStateKey;
@property(strong) dispatch_queue_t queue;
- (BOOL)safariFront;
- (void)show;
- (void)hide;
- (void)dismissModal;
- (void)updateStatusIcon;
- (void)updateStatusMenu;
- (void)manual:(id)sender;
- (void)toggle:(id)sender;
- (void)returnToSystem:(id)sender;
- (void)quit:(id)sender;
- (void)showSetup:(id)sender;
- (void)resetTouchLearning:(id)sender;
@end

@interface Delegate (Session)
- (void)invalidatePresentation;
- (void)expireDeferredInput;
- (void)verifyIdleForUpdate:(void (^)(BOOL))completion;
- (void)beginPresentationTransition:(NSString *)reason settle:(double)settle;
- (void)activeSpaceChanged:(NSNotification *)note;
- (void)acceptSafariState:(NSDictionary *)obj;
- (void)frontApplicationChanged:(NSNotification *)note;
- (void)resetBridgeBackoff;
- (void)recordBridgeResult:(BOOL)failed;
- (TBSessionPhase)sessionPhase;
- (void)startSessionScheduler;
- (void)wakeSession;
- (void)tick:(id)sender;
- (void)togglePlayback:(id)sender;
- (void)updatePlaybackButton;
- (void)send:(NSString *)op time:(double)t gesture:(NSString *)gesture;
@end
@interface Delegate (Update)
- (NSString *)versionLabel;
- (void)updateNotice:(NSString *)title detail:(NSString *)detail;
- (void)setUpdateBusy:(BOOL)busy title:(NSString *)title;
- (void)checkUpdate:(id)sender;
- (void)startAutoUpdater;
- (void)stopAutoUpdater;
- (void)toggleAutoUpdate:(id)sender;
- (void)autoUpdateTick:(id)sender;
@end
#endif
