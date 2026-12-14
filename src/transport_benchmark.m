#import "transport_benchmark.h"
#import <QuartzCore/QuartzCore.h>
#import <ApplicationServices/ApplicationServices.h>
#include <math.h>
#include <stdlib.h>
#include <sys/resource.h>

static NSString *CBJSON(id v){
    NSData *data=[NSJSONSerialization dataWithJSONObject:v options:0 error:nil];
    return data?[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]:nil;
}
static NSString *CBQuote(NSString *s){
    return [NSString stringWithFormat:@"\"%@\"",[[s stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"] stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""]];
}
static NSDictionary *CBDecode(NSString *s){
    if(!s.length)return nil;
    id v=[NSJSONSerialization JSONObjectWithData:[s dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    return [v isKindOfClass:NSDictionary.class]?v:nil;
}
static NSString *CBRecompile(NSString *js,NSString **error){
    // The same tab specifier and timeout as the compiled and raw paths.
    NSString *source=[NSString stringWithFormat:@"tell application \"Safari\"\nwith timeout of 5 seconds\nreturn do JavaScript %@ in current tab of front window\nend timeout\nend tell",CBQuote(js)];
    NSDictionary *e=nil;
    NSAppleEventDescriptor *d=[[[NSAppleScript alloc] initWithSource:source] executeAndReturnError:&e];
    if(e&&error)*error=e.description;return d.stringValue;
}
static NSString *CBCompiled(NSAppleScript *script,NSString *js,NSString **error){
    NSAppleEventDescriptor *event=[NSAppleEventDescriptor appleEventWithEventClass:'ascr' eventID:'psbr' targetDescriptor:nil returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
    [event setParamDescriptor:[NSAppleEventDescriptor descriptorWithString:@"cbeval"] forKeyword:'snam'];
    NSAppleEventDescriptor *args=[NSAppleEventDescriptor listDescriptor];
    [args insertDescriptor:[NSAppleEventDescriptor descriptorWithString:js] atIndex:1];
    [event setParamDescriptor:args forKeyword:keyDirectObject];
    NSDictionary *e=nil;NSAppleEventDescriptor *d=[script executeAppleEvent:event error:&e];
    if(e&&error)*error=e.description;return d.stringValue;
}
static NSAppleEventDescriptor *CBSpecifier(OSType wanted,OSType form,NSAppleEventDescriptor *selector,NSAppleEventDescriptor *container){
    NSAppleEventDescriptor *r=[NSAppleEventDescriptor recordDescriptor];
    [r setDescriptor:[NSAppleEventDescriptor descriptorWithTypeCode:wanted] forKeyword:'want'];
    [r setDescriptor:[NSAppleEventDescriptor descriptorWithEnumCode:form] forKeyword:'form'];
    [r setDescriptor:selector forKeyword:'seld'];
    [r setDescriptor:container forKeyword:'from'];
    return [r coerceToDescriptorType:'obj '];
}
static NSString *CBRaw(NSString *js,NSString **error){
    NSAppleEventDescriptor *target=[NSAppleEventDescriptor descriptorWithBundleIdentifier:@"com.apple.Safari"];
    NSAppleEventDescriptor *win=CBSpecifier('cwin','indx',[NSAppleEventDescriptor descriptorWithInt32:1],[NSAppleEventDescriptor nullDescriptor]);
    NSAppleEventDescriptor *tab=CBSpecifier('prop','prop',[NSAppleEventDescriptor descriptorWithTypeCode:'cTab'],win);
    if(!target||!win||!tab){if(error)*error=@"Failed to construct Safari object specifier";return nil;}
    NSAppleEventDescriptor *event=[NSAppleEventDescriptor appleEventWithEventClass:'sfri' eventID:'dojs' targetDescriptor:target returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
    [event setParamDescriptor:[NSAppleEventDescriptor descriptorWithString:js] forKeyword:keyDirectObject];
    [event setParamDescriptor:tab forKeyword:'dcnm'];
    NSError *e=nil;
    NSAppleEventDescriptor *reply=[event sendEventWithOptions:NSAppleEventSendWaitForReply timeout:5 error:&e];
    if(e){if(error)*error=e.description;return nil;}
    int32_t code=[[reply paramDescriptorForKeyword:keyErrorNumber] int32Value];
    if(code){if(error)*error=[NSString stringWithFormat:@"Safari AE %d: %@",code,[reply paramDescriptorForKeyword:keyErrorString].stringValue?:@""];return nil;}
    return [reply paramDescriptorForKeyword:keyDirectObject].stringValue;
}
static double CBCPU(void){struct rusage r={0};getrusage(RUSAGE_SELF,&r);return r.ru_utime.tv_sec+r.ru_utime.tv_usec/1e6+r.ru_stime.tv_sec+r.ru_stime.tv_usec/1e6;}
static int CBCmp(const void *a,const void *b){double x=*(const double *)a,y=*(const double *)b;return (x>y)-(x<y);}
#define CB_STEPS 120
typedef struct {double cycle[CB_STEPS],rtt[CB_STEPS*2],js[CB_STEPS*2];NSUInteger cycles,requests;double elapsed,cpu;} CBResults;
static NSString *CBStats(double *values,NSUInteger n){
    if(!n)return @"—";
    double sum=0;for(NSUInteger i=0;i<n;i++)sum+=values[i];
    qsort(values,n,sizeof(double),CBCmp);
    return [NSString stringWithFormat:@"avg %.2f / P50 %.2f / P95 %.2f / P99 %.2f ms",sum/n,values[(NSUInteger)ceil(.5*n)-1],values[(NSUInteger)ceil(.95*n)-1],values[(NSUInteger)ceil(.99*n)-1]];
}
NSString *CBRunTransportBenchmark(NSString *stateJS,NSString *scrubJS,NSString *pageJS,NSString *videoID,NSString *documentToken,NSString *knownHeat,BOOL (^shouldContinue)(void),void (^progress)(NSString *)){
    NSMutableString *report=[NSMutableString stringWithString:@"ChapterBar Transport Lab — automatic benchmark\n120 identical coordinates / mode · single-flight · no background polling\nNormal Safari window, paused YouTube · RTT includes script creation/dispatch/reply; JS time excludes transport\n"];
    NSString *nonce=NSUUID.UUID.UUIDString,*error=nil;
    NSString *args=CBJSON(@[documentToken,videoID,nonce,knownHeat?:@""]);
    if(!args||!shouldContinue())return [report stringByAppendingString:@"ABORT: no verified foreground video"];
    NSString *setup=[NSString stringWithFormat:@"(()=>{if(window.__chapterBarDocumentToken!==%@[0])return 'stale';(%@);return (%@)((%@),window.__chapterBarStateReaderV3,...%@);})()",args,stateJS,pageJS,scrubJS,args];
    NSDictionary *initial=CBDecode(CBRecompile(setup,&error));
    if(![initial[@"ok"] boolValue])return [report stringByAppendingFormat:@"ABORT: %@\n",initial[@"error"]?:error?:@"initialization failed (focus, video, or permission)"];
    double duration=[initial[@"duration"] doubleValue];
    NSString *prefix=[NSString stringWithFormat:@"(()=>{const b=window.__cbTransportBench;if(!b||b.nonce!==%@[2])return 'stale';return b.run(",args];
    NSString *(^request)(NSString *,double,NSString *)=^NSString *(NSString *op,double x,NSString *g){
        return [NSString stringWithFormat:@"%@...%@);})()",prefix,CBJSON(@[op,@(x),g?:@""])];
    };
    NSDictionary *compileError=nil;
    NSAppleScript *compiled=[[NSAppleScript alloc] initWithSource:@"on cbeval(jsText)\ntell application \"Safari\"\nwith timeout of 5 seconds\nreturn do JavaScript jsText in current tab of front window\nend timeout\nend tell\nend cbeval"];
    double compileStart=CACurrentMediaTime();BOOL compiledOK=[compiled compileAndReturnError:&compileError];double compileMs=(CACurrentMediaTime()-compileStart)*1000;
    [report appendFormat:@"Precompile setup: %.2f ms (%@)\n",compileMs,compiledOK?@"OK":compileError.description];
    NSArray *names=@[@"F1 · NSAppleScript recompile / split",@"F2 · NSAppleScript precompiled / split",@"F3 · Raw Apple Events / split",@"F4 · Raw Apple Events / combined"];
    for(NSUInteger mode=0;mode<names.count;mode++){
        if(!shouldContinue()){[report appendString:@"ABORT: cancelled or Safari lost foreground\n"];break;}
        progress(names[mode]);[report appendFormat:@"\n%@\n",names[mode]];
        if(mode==1&&!compiledOK){[report appendString:@"UNAVAILABLE: precompile failed\n"];continue;}
        NSString *(^send)(NSString *,NSString **)=^NSString *(NSString *js,NSString **err){
            if(mode==0)return CBRecompile(js,err);
            if(mode==1)return CBCompiled(compiled,js,err);
            return CBRaw(js,err);
        };
        error=nil;
        NSDictionary *probe=CBDecode(send(request(@"probe",0,@""),&error));
        if(![probe[@"ok"] boolValue]||![probe[@"probe"] isEqual:nonce]){
            [report appendFormat:@"UNAVAILABLE: preflight failed: %@\n",error?:probe[@"error"]?:@"reply or document mismatch"];
            continue;
        }
        NSString *gesture=NSUUID.UUID.UUIDString;
        // Same ordered coordinates for every mode; the warm-up uses its own
        // gesture. Restrict to the middle of the video, not chapter edges.
        NSString *warm=NSUUID.UUID.UUIDString;
        BOOL bad=NO;
        for(int i=0;i<5&&shouldContinue();i++){
            NSDictionary *x=CBDecode(send(request(@"combined",duration*(.3+.02*i),warm),&error));
            if(![x[@"ok"] boolValue]){bad=YES;break;}
        }
        CBRecompile(request(@"end",0,@""),NULL);
        if(bad){[report appendFormat:@"FAILED warm-up: %@\n",error?:@"player rejected preview"];continue;}
        [NSThread sleepForTimeInterval:.35];
        CBResults r={0};double began=CACurrentMediaTime(),cpu=CBCPU();
        for(NSUInteger i=0;i<CB_STEPS;i++){@autoreleasepool{
            if(!shouldContinue()){error=@"cancelled or Safari lost foreground";break;}
            // Two identical triangular sweeps, no fixed 60Hz pacing.
            double phase=(double)(i%60)/59.0,triangle=1-fabs(2*phase-1),x=duration*(.20+.60*triangle);
            double cycleStart=CACurrentMediaTime();
            NSArray *ops=mode==3?@[@"combined"]:@[@"command",@"state"];
            BOOL ok=YES;
            for(NSString *op in ops){
                double start=CACurrentMediaTime();NSDictionary *v=CBDecode(send(request(op,x,gesture),&error));
                double ms=(CACurrentMediaTime()-start)*1000;
                if(![v[@"ok"] boolValue]||([op isEqual:@"command"]||[op isEqual:@"combined"]? ![v[@"result"] isEqual:@"ok"]:NO)||(![op isEqual:@"command"]&&![v[@"state"] isKindOfClass:NSDictionary.class])){
                    if(!error)error=v[@"error"]?:@"invalid or rejected response";ok=NO;break;
                }
                r.rtt[r.requests]=ms;r.js[r.requests]=[v[@"jsMs"] doubleValue];r.requests++;
            }
            if(!ok)break;
            r.cycle[r.cycles++]=(CACurrentMediaTime()-cycleStart)*1000;
        }}
        r.elapsed=CACurrentMediaTime()-began;r.cpu=CBCPU()-cpu;
        CBRecompile(request(@"end",0,@""),NULL);
        [report appendFormat:@"Coordinates: %lu/%d · successful requests: %lu · elapsed %.3fs\n",(unsigned long)r.cycles,CB_STEPS,(unsigned long)r.requests,r.elapsed];
        [report appendFormat:@"Complete cycles %.2fHz · requests %.2fHz · app CPU %.1f%%\n",r.cycles/fmax(.001,r.elapsed),r.requests/fmax(.001,r.elapsed),100*r.cpu/fmax(.001,r.elapsed)];
        [report appendFormat:@"Cycle: %@\nRequest RTT: %@\nPage JS: %@\n",CBStats(r.cycle,r.cycles),CBStats(r.rtt,r.requests),CBStats(r.js,r.requests)];
        if(r.cycles<CB_STEPS)[report appendFormat:@"INCOMPLETE — not comparable: %@\n",error?:@"stopped"];
        [NSThread sleepForTimeInterval:.35];
    }
    error=nil;NSDictionary *done=CBDecode(CBRecompile(request(@"finish",0,@""),&error));
    [report appendFormat:@"\nCleanup: %@\n", [done[@"ok"] boolValue]?@"original paused position restoration requested":@"could not confirm restoration (focus or page may have changed)"];
    [report appendString:@"Fixed order; no physical Touch Bar input or display latency measurement. Safari CPU excluded.\n"];
    return report;
}
