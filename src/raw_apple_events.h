#ifndef CB_RAW_APPLE_EVENTS_H
#define CB_RAW_APPLE_EVENTS_H
#import <Foundation/Foundation.h>
#import <ApplicationServices/ApplicationServices.h>
static NSAppleEventDescriptor *CBSpecifier(OSType wanted,OSType form,NSAppleEventDescriptor *selector,NSAppleEventDescriptor *container){
    NSAppleEventDescriptor *r=[NSAppleEventDescriptor recordDescriptor];
    [r setDescriptor:[NSAppleEventDescriptor descriptorWithTypeCode:wanted] forKeyword:'want'];
    [r setDescriptor:[NSAppleEventDescriptor descriptorWithEnumCode:form] forKeyword:'form'];
    [r setDescriptor:selector forKeyword:'seld'];
    [r setDescriptor:container forKeyword:'from'];
    return [r coerceToDescriptorType:'obj '];
}
static NSString *CBRawTarget(NSString *js,NSAppleEventDescriptor *tab,NSString **error,NSTimeInterval timeout){
    if(!tab){if(error)*error=@"Failed to construct Safari object specifier";return nil;}
    NSAppleEventDescriptor *target=[NSAppleEventDescriptor descriptorWithBundleIdentifier:@"com.apple.Safari"];
    if(!target){if(error)*error=@"Failed to construct Safari target";return nil;}
    NSAppleEventDescriptor *event=[NSAppleEventDescriptor appleEventWithEventClass:'sfri' eventID:'dojs' targetDescriptor:target returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
    [event setParamDescriptor:[NSAppleEventDescriptor descriptorWithString:js] forKeyword:keyDirectObject];
    [event setParamDescriptor:tab forKeyword:'dcnm'];
    NSError *e=nil;
    NSAppleEventDescriptor *reply=[event sendEventWithOptions:NSAppleEventSendWaitForReply timeout:timeout error:&e];
    if(e){if(error)*error=e.description;return nil;}
    int32_t code=[[reply paramDescriptorForKeyword:keyErrorNumber] int32Value];
    if(code){if(error)*error=[NSString stringWithFormat:@"Safari AE %d: %@",code,[reply paramDescriptorForKeyword:keyErrorString].stringValue?:@""];return nil;}
    return [reply paramDescriptorForKeyword:keyDirectObject].stringValue;
}
static NSString *CBRaw(NSString *js,NSString **error,NSTimeInterval timeout){
    NSAppleEventDescriptor *win=CBSpecifier('cwin','indx',[NSAppleEventDescriptor descriptorWithInt32:1],[NSAppleEventDescriptor nullDescriptor]);
    NSAppleEventDescriptor *tab=win?CBSpecifier('prop','prop',[NSAppleEventDescriptor descriptorWithTypeCode:'cTab'],win):nil;
    return CBRawTarget(js,tab,error,timeout);
}
static NSString *CBRawFullscreen(NSString *js,int32_t windowID,int32_t tabIndex,OSType tabCode,NSString **error,NSTimeInterval timeout){
    if(windowID<=0||tabIndex<=0||!tabCode){if(error)*error=@"Invalid fullscreen specifier";return nil;}
    NSAppleEventDescriptor *win=CBSpecifier('cwin','ID  ',[NSAppleEventDescriptor descriptorWithInt32:windowID],[NSAppleEventDescriptor nullDescriptor]);
    NSAppleEventDescriptor *tab=win?CBSpecifier(tabCode,'indx',[NSAppleEventDescriptor descriptorWithInt32:tabIndex],win):nil;
    return CBRawTarget(js,tab,error,timeout);
}
// Invoke a compiled local AppleScript handler with data arguments, not source.
static inline NSAppleEventDescriptor *CBScriptHandlerEvent(NSString *name,NSArray<NSAppleEventDescriptor *> *arguments){
    NSAppleEventDescriptor *event=[NSAppleEventDescriptor appleEventWithEventClass:'ascr' eventID:'psbr' targetDescriptor:nil returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
    [event setParamDescriptor:[NSAppleEventDescriptor descriptorWithString:name] forKeyword:'snam'];
    NSAppleEventDescriptor *args=[NSAppleEventDescriptor listDescriptor];
    NSInteger index=1;
    for(NSAppleEventDescriptor *argument in arguments)[args insertDescriptor:argument atIndex:index++];
    [event setParamDescriptor:args forKeyword:keyDirectObject];
    return event;
}
#endif
