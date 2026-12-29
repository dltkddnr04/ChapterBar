#ifndef TB_STATE_VALIDATION_H
#define TB_STATE_VALIDATION_H
#import <Foundation/Foundation.h>
#include <math.h>
static inline BOOL tb_finite_number(id value) {
    return [value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]);
}
static inline BOOL tb_boolean_number(id value) {
    return tb_finite_number(value)&&([value doubleValue]==0||[value doubleValue]==1);
}
// Flat pairs of media seconds, bounded just like the TimeRanges reader.
static inline BOOL tb_valid_buffered(NSArray *ranges,double duration) {
    if(!ranges)return YES;
    if(![ranges isKindOfClass:NSArray.class]||ranges.count>2*2048||ranges.count%2)return NO;
    double previous=0;
    for(NSUInteger i=0;i<ranges.count;i+=2){
        NSNumber *a=ranges[i],*b=ranges[i+1];
        if(!tb_finite_number(a)||!tb_finite_number(b)||
           CFGetTypeID((__bridge CFTypeRef)a)==CFBooleanGetTypeID()||
           CFGetTypeID((__bridge CFTypeRef)b)==CFBooleanGetTypeID())return NO;
        double start=a.doubleValue,end=b.doubleValue;
        if(start<previous||start>=end||end>duration)return NO;
        previous=end;
    }
    return YES;
}
// The bridge is an untrusted JSON boundary. Reject invalid shape before using
// numeric selectors or indexed subscripting in the AppKit drawing code.
static inline BOOL tb_valid_state_reusing(id payload,NSDictionary *verified) {
    if(![payload isKindOfClass:NSDictionary.class])return NO;
    NSDictionary *s=payload;
    if(!tb_boolean_number(s[@"active"])||![s[@"active"] boolValue])return NO;
    if(![s[@"id"] isKindOfClass:NSString.class]||![s[@"id"] length]||[s[@"id"] length]>128)return NO;
    if(![s[@"documentToken"] isKindOfClass:NSString.class]||![s[@"documentToken"] length]||[s[@"documentToken"] length]>128)return NO;
    if(!tb_boolean_number(s[@"fullscreenTarget"])||!tb_finite_number(s[@"presentationRevision"]))return NO;
    if([s[@"presentationRevision"] doubleValue]<0||[s[@"presentationRevision"] doubleValue]>9007199254740991.0||floor([s[@"presentationRevision"] doubleValue])!=[s[@"presentationRevision"] doubleValue])return NO;
    for(NSString *k in @[@"heatToken",@"metadataToken",@"source",@"heatSource"])if(s[k]&&(![s[k] isKindOfClass:NSString.class]||[s[k] length]>256))return NO;
    if(s[@"heatImage"]&&(![s[@"heatImage"] isKindOfClass:NSString.class]||[s[@"heatImage"] length]>2*1024*1024))return NO;
    for(NSString *k in @[@"duration",@"time",@"rate",@"paused",@"seeking"])if(!tb_finite_number(s[k]))return NO;
    double d=[s[@"duration"] doubleValue],t=[s[@"time"] doubleValue];
    if(d<=0||d>1e12||t<0||t>d||fabs([s[@"rate"] doubleValue])>64)return NO;
    if(!tb_valid_buffered(s[@"buffered"],d))return NO;
    if(!tb_boolean_number(s[@"paused"])||!tb_boolean_number(s[@"seeking"]))return NO;
    if(s[@"scrubbing"]&&!tb_boolean_number(s[@"scrubbing"]))return NO;
    if(s[@"scrubSettling"]&&!tb_boolean_number(s[@"scrubSettling"]))return NO;
    if(s[@"advancing"]&&!tb_boolean_number(s[@"advancing"]))return NO;
    if(s[@"scrubSource"]&&![s[@"scrubSource"] isKindOfClass:NSString.class])return NO;
    if(([s[@"scrubbing"] boolValue]||[s[@"scrubSettling"] boolValue])&&(!tb_finite_number(s[@"scrubTime"])||[s[@"scrubTime"] doubleValue]<0||[s[@"scrubTime"] doubleValue]>d))return NO;
    id playback=s[@"playback"];
    if(playback&&playback!=NSNull.null){
        if(![playback isKindOfClass:NSDictionary.class]||![playback[@"request"] isKindOfClass:NSString.class]||[playback[@"request"] length]>128||
            !tb_boolean_number(playback[@"desiredPaused"])||![ @[@"pending",@"delivered",@"rejected"] containsObject:playback[@"status"]?:NSNull.null])return NO;
    }
    if(![s[@"chapters"] isKindOfClass:NSArray.class]||![s[@"diagnostics"] isKindOfClass:NSDictionary.class])return NO;
    if([s[@"chapters"] count]>2048)return NO;
    // Only tb_expand_state can supply this exact immutable array from a
    // previously verified reply. A matching token alone never skips validation.
    if(verified&&s[@"chapters"]==verified[@"chapters"]&&
       [s[@"duration"] isEqual:verified[@"duration"]]&&
       [s[@"documentToken"] isEqual:verified[@"documentToken"]]&&
       [s[@"id"] isEqual:verified[@"id"]]&&
       [s[@"metadataToken"] isEqual:verified[@"metadataToken"]])return YES;
    double previous=-1;
    for(id c in s[@"chapters"]){
        if(![c isKindOfClass:NSDictionary.class]||!tb_finite_number(c[@"start"])||![c[@"title"] isKindOfClass:NSString.class])return NO;
        if([c[@"title"] length]>2048)return NO;
        double start=[c[@"start"] doubleValue];
        if(start<0||start>=d||start<=previous||(previous<0&&start!=0))return NO;
        previous=start;
    }
    return YES;
}
static inline BOOL tb_valid_state(id payload) {
    return tb_valid_state_reusing(payload,nil);
}
// A delta may reuse metadata only from exactly the acknowledged document/video.
static inline NSDictionary *tb_expand_state(id payload,NSDictionary *previous){
    if(![payload isKindOfClass:NSDictionary.class])return nil;
    NSDictionary *s=payload;
    if(s[@"chapters"]!=nil)return s;
    NSString *token=[s[@"metadataToken"] isKindOfClass:NSString.class]?s[@"metadataToken"]:nil;
    if(!token.length||![token isEqual:previous[@"metadataToken"]]||![s[@"id"] isEqual:previous[@"id"]]||![s[@"documentToken"] isEqual:previous[@"documentToken"]]||![previous[@"chapters"] isKindOfClass:NSArray.class])return nil;
    NSMutableDictionary *expanded=[s mutableCopy];expanded[@"chapters"]=previous[@"chapters"];return expanded;
}
#endif
