#import "safari_transport.h"
#import "raw_apple_events.h"
#import "interaction.h"
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
static NSString *quote(NSString *s) { return [NSString stringWithFormat:@"\"%@\"",[[s stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"] stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""]]; }
// Safari's selected tab can differ from the video shown in a fullscreen Space.
// A focused visible fullscreen document is authoritative. A focusless one
// requires both a unique visible document and a native on-screen fullscreen
// Safari surface; never infer the active Space from fullscreen flags alone.
NSString *const fullscreenPredicate=@"!!(document.fullscreenElement||document.webkitFullscreenElement||document.webkitIsFullScreen||document.querySelector(location.pathname.startsWith('/shorts/')?'#shorts-player video.html5-main-video':'#movie_player video.html5-main-video')?.webkitDisplayingFullscreen)";
// CGWindowList's on-screen filter reflects the currently displayed Spaces.
// Geometry/PID/layer are available without reading window names or pixels.
// Refuse ambiguous multiple fullscreen surfaces instead of guessing a display.
static BOOL CBOnscreenSafariFullscreen(void){
    NSRunningApplication *front=NSWorkspace.sharedWorkspace.frontmostApplication;
    BOOL safariFront=[front.bundleIdentifier isEqualToString:@"com.apple.Safari"];
    BOOL finderFront=[front.bundleIdentifier isEqualToString:@"com.apple.finder"];
    if(!safariFront&&!finderFront)return NO;
    NSArray<NSRunningApplication *> *instances=[NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.Safari"];
    if(instances.count!=1)return NO;
    NSRunningApplication *app=instances.firstObject;
    if(app.terminated||app.hidden)return NO;
    CGDirectDisplayID displays[32];uint32_t count=0;
    if(CGGetActiveDisplayList(32,displays,&count)!=kCGErrorSuccess||!count)return NO;
    NSArray *windows=CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly|kCGWindowListExcludeDesktopElements,kCGNullWindowID));
    // The frontmost regular Safari surface on each display must occupy that
    // display. Ignore menu bars, popovers and tiny helper windows.
    BOOL covered[32]={0};unsigned matches=0;
    for(NSDictionary *info in windows){
        BOOL safariOwned=[info[(__bridge NSString *)kCGWindowOwnerPID] intValue]==app.processIdentifier;
        if(!safariOwned&&!finderFront)continue;
        NSInteger layer=[info[(__bridge NSString *)kCGWindowLayer] integerValue];
        if(layer<0||layer>=CGWindowLevelForKey(kCGMainMenuWindowLevelKey))continue;
        if([info[(__bridge NSString *)kCGWindowAlpha] doubleValue]<=0)continue;
        id bounds=info[(__bridge NSString *)kCGWindowBounds];CGRect r;
        if(![bounds isKindOfClass:NSDictionary.class]||!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)bounds,&r)||CGRectIsEmpty(r))continue;
        for(uint32_t i=0;i<count;i++){
            CGRect d=CGDisplayBounds(displays[i]);
            CGRect overlap=CGRectIntersection(r,d);
            if(covered[i]||CGRectIsNull(overlap)||CGRectIsEmpty(overlap))continue;
            // Inspect the full Z-order for the Finder exception. Substantial
            // regular windows in front of Safari block recovery.
            if(!safariOwned){
                if(CGRectGetWidth(overlap)>=64&&CGRectGetHeight(overlap)>=64)covered[i]=YES;
                continue;
            }
            if(CGRectGetWidth(overlap)<CGRectGetWidth(d)*.5||CGRectGetHeight(overlap)<CGRectGetHeight(d)*.5)continue;
            covered[i]=YES;
            if(fabs(CGRectGetMinX(r)-CGRectGetMinX(d))<=4&&fabs(CGRectGetMinY(r)-CGRectGetMinY(d))<=4&&fabs(CGRectGetMaxX(r)-CGRectGetMaxX(d))<=4&&fabs(CGRectGetMaxY(r)-CGRectGetMaxY(d))<=4)matches++;
        }
    }
    // In the exceptional Finder context, fail closed on multiple displays.
    return matches==1&&(!finderFront||count==1);
}
TBSafariContext CBCurrentSafariContext(void){
    NSString *front=NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier;
    BOOL safari=[front isEqualToString:@"com.apple.Safari"];
    BOOL finder=[front isEqualToString:@"com.apple.finder"];
    return tb_safari_context(safari,finder,finder&&CBOnscreenSafariFullscreen());
}
// This proof is used only immediately before unattended replacement.
// A visible watch page is conservatively busy, even during ads/loading.
// Any transport error or ambiguous window list fails closed.
BOOL CBVerifySafariIdle(TBSafariContext expected){
    TBSafariContext now=CBCurrentSafariContext();
    if(now!=expected)return NO;
    if(now==TB_SAFARI_NONE)return CBCurrentSafariContext()==expected;
    NSString *idleGuard=@"(()=>{if(location.hostname!=='www.youtube.com'||(location.pathname!=='/watch'&&!location.pathname.startsWith('/shorts/'))||document.hidden===true||document.visibilityState!=='visible')return 'idle';return 'busy';})()";
    NSString *fullscreenIdle=[NSString stringWithFormat:@"(()=>{if(!%@)return 'idle';return (%@);})()",fullscreenPredicate,idleGuard];
    // Safari may display a fullscreen Space distinct from its selected tab.
    // Inspect every watch candidate without installing or running page code.
    NSString *script=[NSString stringWithFormat:
        @"tell application \"Safari\"\n"
         "with timeout of 2 seconds\n"
         "set deadline to (current date) + 2\n"
         "if (count of windows) is 0 then return \"idle\"\n"
         "set ordinaryAllowed to %@\n"
         "set selectedURL to missing value\n"
         "if ordinaryAllowed then\n"
         "set selectedURL to URL of current tab of front window\n"
         "if selectedURL is not missing value then\n"
         "if selectedURL starts with \"https://www.youtube.com/watch\" or selectedURL starts with \"https://www.youtube.com/shorts/\" then\n"
         "if (do JavaScript %@ in current tab of front window) is not \"idle\" then return \"busy\"\n"
         "end if\n"
         "end if\n"
         "end if\n"
         "set winIDs to id of every window\n"
         "repeat with widRef in winIDs\n"
         "if (current date) > deadline then return \"uncertain\"\n"
         "set wid to contents of widRef\n"
         "set tabURLs to URL of every tab of window id wid\n"
         "repeat with ti from 1 to count of tabURLs\n"
         "if (current date) > deadline then return \"uncertain\"\n"
         "set u to item ti of tabURLs\n"
         "if u is not missing value then\n"
         "if u starts with \"https://www.youtube.com/watch\" or u starts with \"https://www.youtube.com/shorts/\" then\n"
         "if (do JavaScript %@ in tab ti of window id wid) is not \"idle\" then return \"busy\"\n"
         "end if\n"
         "end if\n"
         "end repeat\n"
         "end repeat\n"
         "if (current date) > deadline then return \"uncertain\"\n"
         "if ordinaryAllowed then\n"
         "if URL of current tab of front window is not selectedURL then return \"uncertain\"\n"
         "end if\n"
         "return \"idle\"\n"
         "end timeout\n"
         "end tell",now==TB_SAFARI_FOREGROUND?@"true":@"false",quote(idleGuard),quote(fullscreenIdle)];
    NSDictionary *err=nil;
    NSAppleEventDescriptor *reply=[[[NSAppleScript alloc] initWithSource:script] executeAndReturnError:&err];
    return !err&&[reply.stringValue isEqualToString:@"idle"]&&CBCurrentSafariContext()==expected;
}
static NSString *guardedJS(NSString *js,BOOL requireFullscreen,NSString *expectedDocument,BOOL allowUnfocused){
    NSString *prefix=[NSString stringWithFormat:@"(()=>{const fs=%@;const focused=document.hasFocus()&&document.visibilityState==='visible';if((document.hidden===true||document.visibilityState!=='visible')||fs!==%@||(fs&&!focused&&!%@))return '';",fullscreenPredicate,requireFullscreen?@"true":@"false",allowUnfocused?@"true":@"false"];
    if(expectedDocument){
        NSData *data=[NSJSONSerialization dataWithJSONObject:@[expectedDocument] options:0 error:nil];
        NSString *json=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if(!json)return @"'stale'";
        return [NSString stringWithFormat:@"%@if(window.__chapterBarDocumentToken!==%@ [0])return 'stale';return (%@);})()",prefix,json,js];
    }
    return [NSString stringWithFormat:@"%@const raw=(%@);if(raw==='__chapterbar_route_miss__')return raw;const state=typeof raw==='string'?JSON.parse(raw):raw;if(state.active){if(!window.__chapterBarDocumentToken)window.__chapterBarDocumentToken=window.crypto?.randomUUID?.()||Date.now().toString(36)+'-'+Math.random().toString(36).slice(2)+'-'+Math.random().toString(36).slice(2);state.documentToken=window.__chapterBarDocumentToken;state.fullscreenTarget=fs;state.pageFocused=focused;}return JSON.stringify(state);})()",prefix,js];
}
// All bridge calls execute on the same serial queue. Cache only the route;
// every direct request checks the document token and visibility. Fullscreen
// routes additionally require focus or a native/unique fullscreen witness;
// ordinary routes address only the current tab of Safari's front window.
static NSInteger cbFullscreenWindow=0,cbFullscreenTab=0;
static BOOL cbFullscreenUnfocused=NO;
static double cbLastEmptyDiscovery=0,cbLastFullscreenAudit=0;
void CBResetSafariDiscoveryThrottle(void){
    cbLastEmptyDiscovery=0;cbLastFullscreenAudit=0;
}
NSString *const cbRouteMiss=@"__chapterbar_route_miss__";
static OSType CBInstalledSafariTabCode(void){
    static OSType code;static dispatch_once_t once;
    dispatch_once(&once,^{
        NSURL *url=[NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:@"com.apple.Safari"];
        if(!url)return;
        NSURL *sdef=[url URLByAppendingPathComponent:@"Contents/Resources/Safari.sdef"];
        NSData *data=[NSData dataWithContentsOfURL:sdef];
        if(!data.length||data.length>1024*1024)return;
        NSXMLDocument *doc=[[NSXMLDocument alloc] initWithData:data options:NSXMLNodeLoadExternalEntitiesNever error:nil];
        NSArray *nodes=[doc nodesForXPath:@"//class[@name='tab']/@code" error:nil];
        if(nodes.count!=1)return;
        NSData *bytes=[[nodes.firstObject stringValue] dataUsingEncoding:NSASCIIStringEncoding];
        if(bytes.length!=4)return;
        const unsigned char *p=bytes.bytes;
        code=((OSType)p[0]<<24)|((OSType)p[1]<<16)|((OSType)p[2]<<8)|(OSType)p[3];
    });
    return code;
}
// Fixed handler source, with JS and route passed as Apple Event arguments.
// A failed compile is known to precede execution; an execution error is
// never replayed for commands. All callers remain on the serial bridge queue.
static NSAppleEventDescriptor *CBRunCachedFullscreen(NSString *js,int32_t windowID,int32_t tabIndex,BOOL command,NSDictionary **error,BOOL *compiled){
    static NSAppleScript *script;
    if(!script){
        NSString *source=@"on cbread(jsText, windowID, tabIndex, isCommand)\n"
            "tell application \"Safari\"\n"
            "with timeout of 2 seconds\n"
            "if (count of windows) is 0 then return \"__chapterbar_route_miss__\"\n"
            "try\n"
            "return do JavaScript jsText in tab tabIndex of window id windowID\n"
            "on error errMsg number errNum\n"
            "if not isCommand and (errNum is -1728 or errNum is -1719) then return \"__chapterbar_route_miss__\"\n"
            "error errMsg number errNum\n"
            "end try\n"
            "end timeout\n"
            "end tell\n"
            "end cbread";
        NSAppleScript *candidate=[[NSAppleScript alloc] initWithSource:source];
        if(![candidate compileAndReturnError:error]){*compiled=NO;return nil;}
        script=candidate;
    }
    *compiled=YES;
    NSAppleEventDescriptor *event=CBScriptHandlerEvent(@"cbread",@[
        [NSAppleEventDescriptor descriptorWithString:js],
        [NSAppleEventDescriptor descriptorWithInt32:windowID],
        [NSAppleEventDescriptor descriptorWithInt32:tabIndex],
        [NSAppleEventDescriptor descriptorWithBoolean:command]]);
    if(!event)return nil;
    return [script executeAppleEvent:event error:error];
}
static NSString *evalDirectJS(NSString *js,BOOL *failed,NSString *expectedDocument,NSString *routeDocument,BOOL fullscreen,BOOL residentReader){
    if(!routeDocument.length||(fullscreen&&(cbFullscreenWindow<=0||cbFullscreenTab<=0)))return cbRouteMiss;
    NSData *data=[NSJSONSerialization dataWithJSONObject:@[routeDocument] options:0 error:nil];
    NSString *json=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];if(!json)return cbRouteMiss;
    // The miss sentinel is emitted before the command executes. Never retry
    // an ambiguous Apple Event failure that may have performed a side effect.
    // A focusless cached route is read-only until a fresh full scan proves
    // uniqueness for a command. Focused direct commands keep the fast path.
    BOOL allowUnfocused=fullscreen&&!expectedDocument&&cbFullscreenUnfocused&&CBOnscreenSafariFullscreen();
    NSString *guard=[NSString stringWithFormat:@"(()=>{const fs=%@;if(fs!==%@||(document.hidden===true||document.visibilityState!=='visible')||(fs&&!document.hasFocus()&&!%@)||window.__chapterBarDocumentToken!==%@ [0]||%@)return '%@';return (%@);})()",fullscreenPredicate,fullscreen?@"true":@"false",allowUnfocused?@"true":@"false",json,residentReader?@"window.__chapterBarProtocol!==11||typeof window.__chapterBarStateReaderV5!=='function'":@"false",cbRouteMiss,guardedJS(js,fullscreen,expectedDocument,allowUnfocused)];
    // The ordinary-window raw route is exactly the F4-tested specifier.
    // Do not replay ambiguous errors; only the explicit pre-execution miss
    // sentinel can trigger the legacy route discovery.
    if(!fullscreen){
        NSString *error=nil,*result=CBRaw(guard,&error,expectedDocument?3.0:1.0);
        if(failed)*failed=error!=nil||result==nil;
        if(error)NSLog(@"Safari raw bridge: %@",error);
        return result;
    }
    // Raw fullscreen transport is opt-in pending live Safari verification.
    // Restrict it to reads; no ambiguous command can ever be replayed.
    if(!expectedDocument&&[NSProcessInfo.processInfo.arguments containsObject:@"--experimental-raw-fullscreen"]){
        static BOOL rawDisabled=NO;
        OSType code=CBInstalledSafariTabCode();
        if(code&&!rawDisabled){
            NSString *error=nil;
            NSString *result=CBRawFullscreen(guard,(int32_t)cbFullscreenWindow,(int32_t)cbFullscreenTab,code,&error,1.0);
            if(!error&&result!=nil){if(failed)*failed=NO;return result;}
            rawDisabled=YES;
            NSLog(@"Experimental fullscreen read disabled after transport failure: %@",error?:@"empty reply");
            if(failed)*failed=YES;return nil;
        }
    }
    // The handler path is also opt-in until tested against real fullscreen
    // windows. Keep the proven dynamic script as the default fallback.
    if([NSProcessInfo.processInfo.arguments containsObject:@"--experimental-cached-applescript"]){
        NSDictionary *error=nil;BOOL compiled=NO;
        NSAppleEventDescriptor *reply=CBRunCachedFullscreen(guard,(int32_t)cbFullscreenWindow,(int32_t)cbFullscreenTab,expectedDocument!=nil,&error,&compiled);
        if(compiled){
            if(failed)*failed=error!=nil||reply==nil;
            if(error)NSLog(@"Safari cached handler: %@",error);
            return reply.stringValue;
        }
        NSLog(@"Safari handler compilation failed, using existing transport: %@",error);
    }
    NSString *target=fullscreen?[NSString stringWithFormat:@"tab %ld of window id %ld",(long)cbFullscreenTab,(long)cbFullscreenWindow]:@"current tab of front window";
    NSString *script=[NSString stringWithFormat:@"tell application \"Safari\"\nwith timeout of 2 seconds\nif (count of windows) is 0 then return \"%@\"\ntry\nreturn do JavaScript %@ in %@\non error errMsg number errNum\n%@\nerror errMsg number errNum\nend try\nend timeout\nend tell",cbRouteMiss,quote(guard),target,expectedDocument?@"": [NSString stringWithFormat:@"if errNum is -1728 or errNum is -1719 then return \"%@\"",cbRouteMiss]];
    NSDictionary *err=nil;NSAppleEventDescriptor *d=[[[NSAppleScript alloc] initWithSource:script] executeAndReturnError:&err];
    if(failed)*failed=err!=nil;
    if(err)NSLog(@"Safari direct bridge: %@",err);
    return d.stringValue;
}
NSString *CBRunSafariCommand(CBBootstrap bootstrap,BOOL *failed,NSString *document,BOOL fullscreen,NSString *fastJS,NSString *continuingGesture){
    // A screen-sized Safari window can trigger a scan of every tab for
    // every sample. Only an already held drag in the focused, selected
    // document can continue without rediscovery. The normal direct guard
    // still checks visibility, presentation mode, document and protocol.
    // Bound reuse even while held: another display can enter fullscreen
    // without taking focus from this page. Space changes reset discovery.
    if(!fullscreen&&document.length&&fastJS.length&&continuingGesture.length&&
       !tb_route_audit_due(cbLastFullscreenAudit,NSProcessInfo.processInfo.systemUptime)){
        NSData *data=[NSJSONSerialization dataWithJSONObject:@[continuingGesture] options:0 error:nil];
        NSString *gesture=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if(gesture&&CBCurrentSafariContext()==TB_SAFARI_FOREGROUND){
            NSString *move=[NSString stringWithFormat:@"(()=>{const s=window.__chapterBarNativeScrubV1;if(!document.hasFocus()||!s?.down||s.gesture!==%@ [0]||!s.player||s.player!==document.querySelector(s.shorts?'#shorts-player':'#movie_player')||s.video!==s.player.querySelector('video.html5-main-video')||!s.player?.contains(s.bar)||window.__chapterBarBrowserScrubV1?.active)return '%@';return (%@);})()",gesture,cbRouteMiss,fastJS];
            BOOL error=NO;
            NSString *reply=evalDirectJS(move,&error,document,document,NO,YES);
            // A timeout could follow a delivered event. Never replay it.
            if(!tb_rediscover_route(true,[reply isEqualToString:cbRouteMiss],error)){
                if(failed)*failed=error;
                return reply;
            }
        }
    }
    return evalJSWithDiscoveryPriority(bootstrap,failed,document,document,fullscreen,fastJS,NO);
}
// Keep the bridge payload out of AppleScript source. Compiling three
// escaped copies on every empty-window scan dominated discovery CPU.
static NSString *const CBDiscoverySource=
        @"on cbdiscover(cbProbeText, cbFocusedText, cbVisibleText, cbOnlyFullscreen, cbOrdinaryText)\n"
         "tell application \"Safari\"\n"
         "with timeout of 2 seconds\n"
         "if (count of windows) is 0 then return \"\"\n"
         "set chosenWindow to 0\n"
         "set chosenIndex to 0\n"
         "set visibleWindow to 0\n"
         "set visibleIndex to 0\n"
         "set visibleCount to 0\n"
         "set scanDeadline to (current date) + 2\n"
         "set winIDs to id of every window\n"
         "repeat with widRef in winIDs\n"
         "if (current date) > scanDeadline then return \"\"\n"
         "set wid to contents of widRef\n"
         "try\n"
         "set tabURLs to URL of every tab of window id wid\n"
         "repeat with ti from 1 to count of tabURLs\n"
         "if (current date) > scanDeadline then return \"\"\n"
         "set u to item ti of tabURLs\n"
         "if u is not missing value then\n"
         "if u starts with \"https://www.youtube.com/watch\" or u starts with \"https://www.youtube.com/shorts/\" then\n"
         "try\n"
         "set q to do JavaScript cbProbeText in tab ti of window id wid\n"
         "if q is \"focused\" then\n"
         "if chosenIndex is not 0 then return \"\"\n"
         "set chosenWindow to wid\n"
         "set chosenIndex to ti as integer\n"
         "else if q is \"visible\" then\n"
         "set visibleCount to visibleCount + 1\n"
         "set visibleWindow to wid\n"
         "set visibleIndex to ti as integer\n"
         "end if\n"
         "on error errMsg number errNum\n"
         "if errNum is not -1728 and errNum is not -1719 then error errMsg number errNum\n"
         "end try\n"
         "end if\n"
         "end if\n"
         "end repeat\n"
         "on error errMsg number errNum\n"
         "if errNum is not -1728 and errNum is not -1719 then error errMsg number errNum\n"
         "end try\n"
         "end repeat\n"
         "if (current date) > scanDeadline then return \"\"\n"
         "if chosenIndex is not 0 then\n"
         "set responseText to do JavaScript cbFocusedText in tab chosenIndex of window id chosenWindow\n"
         "return {chosenWindow, chosenIndex, responseText, false}\n"
         "end if\n"
         "if visibleCount > 1 then return \"\"\n"
         "if visibleCount is 1 then\n"
         "set responseText to do JavaScript cbVisibleText in tab visibleIndex of window id visibleWindow\n"
         "return {visibleWindow, visibleIndex, responseText, true}\n"
         "end if\n"
         "if cbOnlyFullscreen then return \"\"\n"
         "set responseText to do JavaScript cbOrdinaryText in current tab of front window\n"
         "return {0, 0, responseText, false}\n"
         "end timeout\n"
         "end tell\n"
         "end cbdiscover";

NSString *evalJSWithDiscoveryPriority(CBBootstrap bootstrap,BOOL *failed,NSString *expectedDocument,NSString *routeDocument,BOOL fullscreen,NSString *fastJS,BOOL transitioning) {
    double started=NSProcessInfo.processInfo.systemUptime;
    TBSafariContext context=CBCurrentSafariContext();
    if(context==TB_SAFARI_NONE||(expectedDocument&&!tb_safari_target_allowed(context,fullscreen))){
        if(failed)*failed=NO;return cbRouteMiss;
    }
    BOOL fullscreenOnly=context==TB_SAFARI_FULLSCREEN_ONLY;
    // A selected-tab fast path cannot prove that a separate fullscreen Space
    // is not now active. Re-audit periodically on reads and before a command
    // if the native window server reports a fullscreen Safari surface.
    BOOL audit=NO;
    if(routeDocument.length&&!fullscreen&&(expectedDocument||tb_route_audit_due(cbLastFullscreenAudit,started))){
        cbLastFullscreenAudit=started;audit=CBOnscreenSafariFullscreen();
    }
    if(routeDocument.length&&!audit&&(!fullscreenOnly||(fullscreen&&!expectedDocument))){
        if(CBCurrentSafariContext()!=context){if(failed)*failed=NO;return @"";}
        BOOL directFailed=NO;
        NSString *result=evalDirectJS(fastJS?:bootstrap(),&directFailed,expectedDocument,routeDocument,fullscreen,fastJS!=nil);
        // Read-only recovery may rediscover after any transport failure.
        // Commands still never replay after an ambiguous failure.
        if(!tb_rediscover_route(expectedDocument!=nil,[result isEqualToString:cbRouteMiss],directFailed)){
            if(failed)*failed=directFailed;return result;
        }
        cbFullscreenWindow=0;cbFullscreenTab=0;cbFullscreenUnfocused=NO;
        if(directFailed&&NSProcessInfo.processInfo.systemUptime-started>=.9){if(failed)*failed=YES;return nil;}
    }
    // A native fullscreen witness requires the full target search, but
    // doesn't imply that the verified page lost its resident scripts.
    // Avoid embedding three copies of the whole bridge in that search.
    BOOL residentAudit=audit&&fastJS.length;
    // A non-watch tab needs only a location check. When a full scan is
    // due, still check independent fullscreen tabs but don't send the
    // bridge to the ordinary page a second time through AppleScript.
    BOOL nonWatchTab=NO;
    if(!routeDocument.length&&!expectedDocument&&!fullscreenOnly&&!transitioning&&cbLastEmptyDiscovery>0){
        NSString *error=nil;
        NSString *eligible=CBRaw(@"location.hostname==='www.youtube.com'&&(location.pathname==='/watch'||location.pathname.startsWith('/shorts/'))?'watch':'other'",&error,1.0);
        if(!error&&[eligible isEqualToString:@"other"]){
            double now=NSProcessInfo.processInfo.systemUptime;
            if(now-cbLastEmptyDiscovery<tb_fullscreen_scan_interval(NO,NO,NO)){
                if(failed)*failed=NO;return @"";
            }
            cbLastEmptyDiscovery=now;
            nonWatchTab=YES;
        }
        if(error&&NSProcessInfo.processInfo.systemUptime-started>=.9){if(failed)*failed=YES;return nil;}
    }
    // Finder eligibility and a positive audit already have a witness from
    // this invocation. No result is reused across requests.
    BOOL nativeFullscreen=fullscreenOnly||audit||CBOnscreenSafariFullscreen();
    NSString *js;
    if(residentAudit){
        NSData *data=[NSJSONSerialization dataWithJSONObject:@[routeDocument] options:0 error:nil];
        NSString *document=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if(!document){if(failed)*failed=YES;return nil;}
        NSString *auditGuard=[NSString stringWithFormat:@"(()=>{if(window.__chapterBarDocumentToken!==%@ [0]||window.__chapterBarProtocol!==11||typeof window.__chapterBarStateReaderV5!=='function')return '%@';return (%@);})()",document,cbRouteMiss,fastJS];
        js=auditGuard;
    }else js=bootstrap();
    if(!js.length){if(failed)*failed=YES;return nil;}
    NSString *ordinaryCandidate=nil;
    // A positive audit must run the candidate scan anyway. It also reads
    // the ordinary tab if no fullscreen page wins, so read exactly once.
    if(!expectedDocument&&!fullscreenOnly&&!audit&&!nonWatchTab){
        NSString *ordinary=[NSString stringWithFormat:@"(()=>{if(%@||(document.hidden===true||document.visibilityState!=='visible')||location.hostname!=='www.youtube.com'||(location.pathname!=='/watch'&&!location.pathname.startsWith('/shorts/')))return '%@';return (%@);})()",fullscreenPredicate,cbRouteMiss,guardedJS(js,NO,nil,NO)];
        NSString *error=nil,*result=CBRaw(ordinary,&error,1.0);
        if(!error&&result.length&&![result isEqualToString:cbRouteMiss]){
            NSData *data=[result dataUsingEncoding:NSUTF8StringEncoding];id payload=data.length<=4*1024*1024?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
            if([payload isKindOfClass:NSDictionary.class]&&[payload[@"active"] isEqual:@YES]){
                if(!nativeFullscreen&&[payload[@"pageFocused"] boolValue]){cbFullscreenWindow=0;cbFullscreenTab=0;cbFullscreenUnfocused=NO;cbLastEmptyDiscovery=0;if(failed)*failed=NO;return result;}
                // Safari chrome (or a just-activated window) can own keyboard
                // focus. A visible selected watch tab is still a valid target.
                // First give a genuinely focused fullscreen Space precedence.
                ordinaryCandidate=result;
            }
        }
        // No selected video: scan for a visible fullscreen tab at most once
        // per second while no previous target is cached. Ordinary tab probes
        // remain responsive at the normal discovery cadence.
        if(error&&NSProcessInfo.processInfo.systemUptime-started>=.9){if(failed)*failed=YES;return nil;}
        if(!routeDocument.length&&!error){
            double now=NSProcessInfo.processInfo.systemUptime;
            if(now-cbLastEmptyDiscovery<tb_fullscreen_scan_interval(NO,nativeFullscreen,transitioning)){if(failed)*failed=NO;return nativeFullscreen?@"":(ordinaryCandidate?:@"");}
            cbLastEmptyDiscovery=now;
        }
    }
    if(fullscreenOnly&&!expectedDocument&&!routeDocument.length){
        double now=NSProcessInfo.processInfo.systemUptime;
        if(now-cbLastEmptyDiscovery<tb_fullscreen_scan_interval(YES,nativeFullscreen,transitioning)){if(failed)*failed=NO;return @"";}
        cbLastEmptyDiscovery=now;
    }
    NSString *probe=[NSString stringWithFormat:@"(()=>{if(location.hostname!=='www.youtube.com'||(location.pathname!=='/watch'&&!location.pathname.startsWith('/shorts/'))||!%@||(document.hidden===true||document.visibilityState!=='visible'))return 'other';return document.hasFocus()?'focused':(%@?'visible':'other');})()",fullscreenPredicate,nativeFullscreen?@"true":@"false"];
    BOOL onlyFullscreen=fullscreenOnly||(expectedDocument&&fullscreen)||nonWatchTab;
    NSAppleEventDescriptor *event=CBScriptHandlerEvent(@"cbdiscover",@[
        [NSAppleEventDescriptor descriptorWithString:probe],
        [NSAppleEventDescriptor descriptorWithString:guardedJS(js,YES,expectedDocument,NO)],
        [NSAppleEventDescriptor descriptorWithString:guardedJS(js,YES,expectedDocument,YES)],
        [NSAppleEventDescriptor descriptorWithBoolean:onlyFullscreen],
        [NSAppleEventDescriptor descriptorWithString:onlyFullscreen?@"":guardedJS(js,NO,expectedDocument,NO)]]);
    // Only the program is cached. The handler's local variables, candidate
    // list and all focus/identity checks are fresh on every invocation.
    static NSAppleScript *discovery;
    NSDictionary *err=nil;
    if(!discovery){
        NSAppleScript *candidate=[[NSAppleScript alloc] initWithSource:CBDiscoverySource];
        if([candidate compileAndReturnError:&err])discovery=candidate;
    }
    if(!event||!discovery){if(failed)*failed=YES;return nil;}
    // Recheck native eligibility immediately before the discovery/command AE.
    if(CBCurrentSafariContext()!=context){if(failed)*failed=NO;return @"";}
    NSAppleEventDescriptor *d=[discovery executeAppleEvent:event error:&err];
    if(failed)*failed=err!=nil;
    if(err) NSLog(@"Safari bridge: %@",err);
    if(d.numberOfItems==4){
        NSInteger window=[d descriptorAtIndex:1].int32Value,tab=[d descriptorAtIndex:2].int32Value;
        NSString *result=[d descriptorAtIndex:3].stringValue;
        BOOL unfocused=[d descriptorAtIndex:4].booleanValue;
        if(residentAudit&&!err&&[result isEqualToString:cbRouteMiss]){
            // Only the pre-execution sentinel authorizes installation.
            if(!expectedDocument)cbLastEmptyDiscovery=0;
            return evalJSWithDiscoveryPriority(bootstrap,failed,expectedDocument,nil,fullscreen,nil,transitioning);
        }
        cbFullscreenWindow=window;cbFullscreenTab=tab;cbFullscreenUnfocused=unfocused;
        if(window&&result.length){
            cbLastEmptyDiscovery=0;
            if(unfocused)NSLog(@"Safari fullscreen recovered without page focus (unique visible tab, on-screen surface)");
        }
        return result;
    }
    cbFullscreenWindow=0;cbFullscreenTab=0;cbFullscreenUnfocused=NO;return d.stringValue;
}
