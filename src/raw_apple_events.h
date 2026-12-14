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
static NSString *CBRaw(NSString *js,NSString **error,NSTimeInterval timeout){
    NSAppleEventDescriptor *target=[NSAppleEventDescriptor descriptorWithBundleIdentifier:@"com.apple.Safari"];
    NSAppleEventDescriptor *win=CBSpecifier('cwin','indx',[NSAppleEventDescriptor descriptorWithInt32:1],[NSAppleEventDescriptor nullDescriptor]);
    NSAppleEventDescriptor *tab=CBSpecifier('prop','prop',[NSAppleEventDescriptor descriptorWithTypeCode:'cTab'],win);
    if(!target||!win||!tab){if(error)*error=@"Failed to construct Safari object specifier";return nil;}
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
#endif
