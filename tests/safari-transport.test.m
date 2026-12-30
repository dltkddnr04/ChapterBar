// Exercise the production route selection and nested JS guards without
// sending an Apple Event, inspecting a window or requiring a Safari session.
#import <Cocoa/Cocoa.h>
#import <JavaScriptCore/JavaScriptCore.h>
#import "../src/raw_apple_events.h"
#import "../src/safari_transport.h"
#include <assert.h>

static JSContext *tab,*other;
static BOOL witness,transportError,onlyFullscreen;
static int windowReads,rawReads,scans,compiles,boots;

@interface BrowserFixture : NSObject
@property BOOL hidden,terminated;
@property int processIdentifier;
@property(copy) NSString *bundleIdentifier;
@end
@implementation BrowserFixture
+ (instancetype)sharedWorkspace {
    static BrowserFixture *app;
    if(!app){app=[self new];app.bundleIdentifier=@"com.apple.Safari";app.processIdentifier=42;}
    return app;
}
- (BrowserFixture *)frontmostApplication {return self;}
+ (NSArray *)runningApplicationsWithBundleIdentifier:(NSString *)name {return @[[self sharedWorkspace]];}
- (NSURL *)URLForApplicationWithBundleIdentifier:(NSString *)name {return nil;}
@end
static CGError fixtureDisplays(uint32_t max,CGDirectDisplayID *ids,uint32_t *count){
    assert(max>0);ids[0]=1;*count=1;return kCGErrorSuccess;
}
static CGRect fixtureBounds(CGDirectDisplayID screen){return CGRectMake(0,0,1280,720);}
static CFArrayRef fixtureWindows(CGWindowListOption opts,CGWindowID relative){
    windowReads++;
    if(!witness)return CFBridgingRetain(@[]);
    NSDictionary *rect=CFBridgingRelease(CGRectCreateDictionaryRepresentation(fixtureBounds(1)));
    NSDictionary *window=@{(__bridge NSString *)kCGWindowOwnerPID:@42,
        (__bridge NSString *)kCGWindowLayer:@0,(__bridge NSString *)kCGWindowAlpha:@1,
        (__bridge NSString *)kCGWindowBounds:rect};
    return CFBridgingRetain(@[window]);
}
static NSString *run(JSContext *ctx,NSString *js){
    JSValue *result=[ctx evaluateScript:js];
    assert(!ctx.exception);return result.toString;
}
static NSString *readTab(NSString *js,NSString **error,NSTimeInterval timeout){
    rawReads++;return run(tab,js);
}
@interface LocalDiscovery : NSObject
@end
@implementation LocalDiscovery
- (instancetype)initWithSource:(NSString *)source {
    assert([source hasPrefix:@"on cbdiscover"]);return [super init];
}
- (BOOL)compileAndReturnError:(NSDictionary **)err {compiles++;return YES;}
- (NSAppleEventDescriptor *)executeAndReturnError:(NSDictionary **)err {abort();}
- (NSAppleEventDescriptor *)executeAppleEvent:(NSAppleEventDescriptor *)event error:(NSDictionary **)err {
    scans++;
    if(transportError){*err=@{@"reason":@"unknown delivery"};return nil;}
    NSAppleEventDescriptor *args=[event paramDescriptorForKeyword:keyDirectObject];
    assert(args.numberOfItems==5);
    onlyFullscreen=[args descriptorAtIndex:4].booleanValue;
    NSString *probe=run(other?:tab,[args descriptorAtIndex:1].stringValue);
    BOOL visible=[probe isEqual:@"visible"],full=visible||[probe isEqual:@"focused"];
    if(!full&&onlyFullscreen){
        assert(![args descriptorAtIndex:5].stringValue.length);
        return [NSAppleEventDescriptor descriptorWithString:@""];
    }
    NSString *result=run(full&&other?other:tab,[args descriptorAtIndex:full?(visible?3:2):5].stringValue);
    NSAppleEventDescriptor *reply=[NSAppleEventDescriptor listDescriptor];
    [reply insertDescriptor:[NSAppleEventDescriptor descriptorWithInt32:full?42:0] atIndex:1];
    [reply insertDescriptor:[NSAppleEventDescriptor descriptorWithInt32:full?1:0] atIndex:2];
    [reply insertDescriptor:[NSAppleEventDescriptor descriptorWithString:result] atIndex:3];
    [reply insertDescriptor:[NSAppleEventDescriptor descriptorWithBoolean:visible] atIndex:4];
    return reply;
}
@end

#define NSWorkspace BrowserFixture
#define NSRunningApplication BrowserFixture
#define CGGetActiveDisplayList fixtureDisplays
#define CGDisplayBounds fixtureBounds
#define CGWindowListCopyWindowInfo fixtureWindows
#define NSAppleScript LocalDiscovery
#define CBRaw readTab
#define CBRawFullscreen(...) (abort(), (NSString *)nil)
#import "../src/safari_transport.m"

static JSContext *fixture(void){
    JSContext *ctx=[JSContext new];
    run(ctx,@"var window={__chapterBarProtocol:11,__chapterBarDocumentToken:'doc',"
        "__chapterBarStateReaderV5(){return {active:true,id:'resident'}},commands:0},"
        "location={hostname:'www.youtube.com',pathname:'/watch'},"
        "document={hidden:false,visibilityState:'visible',hasFocus:()=>true,querySelector:()=>null,fullscreenElement:null}");
    return ctx;
}
static NSString *request(NSString *doc,BOOL command,BOOL transition){
    windowReads=rawReads=scans=boots=0;
    BOOL failed=NO;
    CBBootstrap boot=^NSString *{
        boots++;
        return command?@"'installed'":@"JSON.stringify({active:true,id:'bootstrap'})";
    };
    NSString *fast=command?@"(window.commands++,'sent')":@"window.__chapterBarStateReaderV5()";
    NSString *result=evalJSWithDiscoveryPriority(boot,&failed,command?doc:nil,doc,NO,doc?fast:nil,transition);
    assert(failed==transportError);return result;
}
int main(void){@autoreleasepool{
    tab=fixture();witness=YES;
    assert([request(@"doc",NO,NO) containsString:@"resident"]);
    assert(windowReads==1&&scans==1&&rawReads==0&&boots==0);
    CBResetSafariDiscoveryThrottle();
    run(tab,@"document.fullscreenElement=true");
    assert([request(@"doc",NO,NO) containsString:@"\"fullscreenTarget\":true"]);
    assert(!boots&&scans==1&&compiles==1);

    run(tab,@"document.fullscreenElement=null;window.__chapterBarDocumentToken='other'");
    assert([request(@"doc",YES,NO) isEqual:@"stale"]&&scans==1&&!boots);
    CBResetSafariDiscoveryThrottle();
    assert([request(@"doc",NO,NO) containsString:@"bootstrap"]&&boots==1&&scans==2);
    run(tab,@"window.__chapterBarDocumentToken='doc'");
    assert([request(@"doc",YES,NO) isEqual:@"sent"]&&!boots&&scans==1);
    transportError=YES;
    assert(!request(@"doc",YES,NO)&&scans==1&&!boots);
    transportError=NO;
    assert(tab[@"window"][@"commands"].toInt32==1);
    CBResetSafariDiscoveryThrottle();
    run(tab,@"delete window.__chapterBarStateReaderV5");
    assert([request(@"doc",NO,NO) containsString:@"bootstrap"]&&boots==1&&scans==2);

    // An unrelated front tab never rules out a separate fullscreen video.
    run(tab,@"location.pathname='/feed'");
    witness=NO;cbLastEmptyDiscovery=NSProcessInfo.processInfo.systemUptime;
    assert(!request(nil,NO,NO).length&&rawReads==1&&!scans&&!windowReads&&!boots);
    cbLastEmptyDiscovery-=2;
    assert(!request(nil,NO,NO).length&&rawReads==1&&scans==1&&onlyFullscreen);
    other=fixture();witness=YES;
    run(other,@"document.fullscreenElement=true;document.hasFocus=()=>false");
    cbLastEmptyDiscovery-=2;
    assert([request(nil,NO,NO) containsString:@"\"fullscreenTarget\":true"]&&scans==1);
    assert(onlyFullscreen&&cbFullscreenUnfocused);
    CBResetSafariDiscoveryThrottle();
    assert([request(nil,NO,YES) containsString:@"bootstrap"]&&!onlyFullscreen);
    other=nil;witness=NO;
    run(tab,@"location.pathname='/watch'");
    cbLastEmptyDiscovery=NSProcessInfo.processInfo.systemUptime;
    assert([request(nil,NO,NO) containsString:@"bootstrap"]&&!scans&&boots==1);
    run(tab,@"location.pathname='/shorts/abcdef12345'");
    cbLastEmptyDiscovery=NSProcessInfo.processInfo.systemUptime;
    assert([request(nil,NO,NO) containsString:@"bootstrap"]&&!scans&&boots==1);
    assert(compiles==1);
    puts("PASS: cached discovery, fullscreen audit, non-watch probes, stale commands and ambiguous delivery");
}return 0;}
