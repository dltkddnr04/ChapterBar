#import "safari_transport.h"
#import "raw_apple_events.h"
#import "interaction.h"
static NSString *quote(NSString *s) { return [NSString stringWithFormat:@"\"%@\"",[[s stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"] stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""]]; }
// Safari's selected tab can differ from the video shown in a fullscreen Space.
// Only an actually focused, visible fullscreen watch document overrides it.
NSString *const fullscreenPredicate=@"!!(document.fullscreenElement||document.webkitFullscreenElement||document.webkitIsFullScreen||document.querySelector('video.html5-main-video')?.webkitDisplayingFullscreen)";
static NSString *guardedJS(NSString *js,BOOL requireFullscreen,NSString *expectedDocument){
    NSString *prefix=[NSString stringWithFormat:@"(()=>{const fs=%@;const focused=document.hasFocus()&&document.visibilityState==='visible';if(document.visibilityState!=='visible'||(fs&&!focused)||(%@&&!fs))return '';",fullscreenPredicate,requireFullscreen?@"true":@"false"];
    if(expectedDocument){
        NSData *data=[NSJSONSerialization dataWithJSONObject:@[expectedDocument] options:0 error:nil];
        NSString *json=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if(!json)return @"'stale'";
        return [NSString stringWithFormat:@"%@if((fs&&!focused)||window.__chapterBarDocumentToken!==%@ [0])return 'stale';return (%@);})()",prefix,json,js];
    }
    return [NSString stringWithFormat:@"%@const raw=(%@);if(raw==='__chapterbar_route_miss__')return raw;const state=JSON.parse(raw);if(state.active){if(!window.__chapterBarDocumentToken)window.__chapterBarDocumentToken=window.crypto?.randomUUID?.()||Date.now().toString(36)+'-'+Math.random().toString(36).slice(2)+'-'+Math.random().toString(36).slice(2);state.documentToken=window.__chapterBarDocumentToken;state.fullscreenTarget=fs;state.pageFocused=focused;}return JSON.stringify(state);})()",prefix,js];
}
// All bridge calls execute on the same serial queue. Cache only the route;
// every direct request checks the document token and visibility. Fullscreen
// routes additionally require document focus; ordinary routes address only
// Safari's current tab of its front window, not keyboard focus.
static NSInteger cbFullscreenWindow=0,cbFullscreenTab=0;
static double cbLastEmptyDiscovery=0;
NSString *const cbRouteMiss=@"__chapterbar_route_miss__";
static NSString *evalDirectJS(NSString *js,BOOL *failed,NSString *expectedDocument,NSString *routeDocument,BOOL fullscreen,BOOL residentReader){
    if(!routeDocument.length||(fullscreen&&(cbFullscreenWindow<=0||cbFullscreenTab<=0)))return cbRouteMiss;
    NSData *data=[NSJSONSerialization dataWithJSONObject:@[routeDocument] options:0 error:nil];
    NSString *json=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];if(!json)return cbRouteMiss;
    // The miss sentinel is emitted before the command executes. Never retry
    // an ambiguous Apple Event failure that may have performed a side effect.
    NSString *guard=[NSString stringWithFormat:@"(()=>{const fs=%@;if(fs!==%@||document.visibilityState!=='visible'||(fs&&!document.hasFocus())||window.__chapterBarDocumentToken!==%@ [0]||%@)return '%@';return (%@);})()",fullscreenPredicate,fullscreen?@"true":@"false",json,residentReader?@"window.__chapterBarProtocol!==11||typeof window.__chapterBarStateReaderV5!=='function'":@"false",cbRouteMiss,guardedJS(js,fullscreen,expectedDocument)];
    // The ordinary-window raw route is exactly the F4-tested specifier.
    // Do not replay ambiguous errors; only the explicit pre-execution miss
    // sentinel can trigger the legacy route discovery.
    if(!fullscreen){
        NSString *error=nil,*result=CBRaw(guard,&error,expectedDocument?3.0:2.0);
        if(failed)*failed=error!=nil||result==nil;
        if(error)NSLog(@"Safari raw bridge: %@",error);
        return result;
    }
    NSString *target=fullscreen?[NSString stringWithFormat:@"tab %ld of window id %ld",(long)cbFullscreenTab,(long)cbFullscreenWindow]:@"current tab of front window";
    NSString *script=[NSString stringWithFormat:@"tell application \"Safari\"\nwith timeout of 2 seconds\nif (count of windows) is 0 then return \"%@\"\ntry\nreturn do JavaScript %@ in %@\non error errMsg number errNum\n%@\nerror errMsg number errNum\nend try\nend timeout\nend tell",cbRouteMiss,quote(guard),target,expectedDocument?@"": [NSString stringWithFormat:@"if errNum is -1728 or errNum is -1719 then return \"%@\"",cbRouteMiss]];
    NSDictionary *err=nil;NSAppleEventDescriptor *d=[[[NSAppleScript alloc] initWithSource:script] executeAndReturnError:&err];
    if(failed)*failed=err!=nil;
    if(err)NSLog(@"Safari direct bridge: %@",err);
    return d.stringValue;
}
NSString *evalJS(CBBootstrap bootstrap,BOOL *failed,NSString *expectedDocument,NSString *routeDocument,BOOL fullscreen,NSString *fastJS) {
    double started=NSProcessInfo.processInfo.systemUptime;
    if(routeDocument.length){
        BOOL directFailed=NO;
        NSString *result=evalDirectJS(fastJS?:bootstrap(),&directFailed,expectedDocument,routeDocument,fullscreen,fastJS!=nil);
        // Read-only recovery may rediscover after any transport failure.
        // Commands still never replay after an ambiguous failure.
        if(!tb_rediscover_route(expectedDocument!=nil,[result isEqualToString:cbRouteMiss],directFailed)){
            if(failed)*failed=directFailed;return result;
        }
        cbFullscreenWindow=0;cbFullscreenTab=0;
        if(directFailed&&NSProcessInfo.processInfo.systemUptime-started>=1.5){if(failed)*failed=YES;return nil;}
    }
    NSString *js=bootstrap();
    if(!js.length){if(failed)*failed=YES;return nil;}
    NSString *ordinaryCandidate=nil;
    if(!expectedDocument){
        NSString *ordinary=[NSString stringWithFormat:@"(()=>{if(%@||document.visibilityState!=='visible'||location.hostname!=='www.youtube.com'||location.pathname!=='/watch')return '%@';return (%@);})()",fullscreenPredicate,cbRouteMiss,guardedJS(js,NO,nil)];
        NSString *error=nil,*result=CBRaw(ordinary,&error,2.0);
        if(!error&&result.length&&![result isEqualToString:cbRouteMiss]){
            NSData *data=[result dataUsingEncoding:NSUTF8StringEncoding];id payload=data.length<=4*1024*1024?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
            if([payload isKindOfClass:NSDictionary.class]&&[payload[@"active"] isEqual:@YES]){
                if([payload[@"pageFocused"] boolValue]){cbFullscreenWindow=0;cbFullscreenTab=0;cbLastEmptyDiscovery=0;if(failed)*failed=NO;return result;}
                // Safari chrome (or a just-activated window) can own keyboard
                // focus. A visible selected watch tab is still a valid target.
                // First give a genuinely focused fullscreen Space precedence.
                ordinaryCandidate=result;
            }
        }
        // No selected video: scan for a focused fullscreen tab at most once
        // per second while no previous target is cached. Ordinary tab probes
        // remain responsive at the normal discovery cadence.
        if(error&&NSProcessInfo.processInfo.systemUptime-started>=1.5){if(failed)*failed=YES;return nil;}
        if(!routeDocument.length&&!error){
            double now=NSProcessInfo.processInfo.systemUptime;
            if(now-cbLastEmptyDiscovery<.8){if(failed)*failed=NO;return ordinaryCandidate?:@"";}
            cbLastEmptyDiscovery=now;
        }
    }
    NSString *probe=[NSString stringWithFormat:@"(()=>location.hostname==='www.youtube.com'&&location.pathname==='/watch'&&%@&&document.hasFocus()&&document.visibilityState==='visible'?'focused':'other')()",fullscreenPredicate];
    NSString *script=[NSString stringWithFormat:
        @"tell application \"Safari\"\n"
         "with timeout of 2 seconds\n"
         "if (count of windows) is 0 then return \"\"\n"
         "set chosenWindow to 0\n"
         "set chosenIndex to 0\n"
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
         "if u starts with \"https://www.youtube.com/watch\" then\n"
         "try\n"
         "set q to do JavaScript %@ in tab ti of window id wid\n"
         "if q is \"focused\" then\n"
         "if chosenIndex is not 0 then return \"\"\n"
         "set chosenWindow to wid\n"
         "set chosenIndex to ti as integer\n"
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
         "set responseText to do JavaScript %@ in tab chosenIndex of window id chosenWindow\n"
         "return {chosenWindow, chosenIndex, responseText}\n"
         "end if\n"
         "set responseText to do JavaScript %@ in current tab of front window\n"
         "return {0, 0, responseText}\n"
         "end timeout\n"
         "end tell",quote(probe),quote(guardedJS(js,YES,expectedDocument)),quote(guardedJS(js,NO,expectedDocument))];
    NSDictionary *err=nil; NSAppleEventDescriptor *d=[[[NSAppleScript alloc] initWithSource:script] executeAndReturnError:&err];
    if(failed)*failed=err!=nil;
    if(err) NSLog(@"Safari bridge: %@",err);
    if(d.numberOfItems==3){
        cbFullscreenWindow=[d descriptorAtIndex:1].int32Value;cbFullscreenTab=[d descriptorAtIndex:2].int32Value;
        return [d descriptorAtIndex:3].stringValue;
    }
    cbFullscreenWindow=0;cbFullscreenTab=0;return d.stringValue;
}
