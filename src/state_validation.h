#ifndef TB_STATE_VALIDATION_H
#define TB_STATE_VALIDATION_H
#import <Foundation/Foundation.h>
#include <math.h>
static inline BOOL tb_finite_number(id value) {
    return [value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]);
}
// The bridge is an untrusted JSON boundary. Reject invalid shape before using
// numeric selectors or indexed subscripting in the AppKit drawing code.
static inline BOOL tb_valid_state(id payload) {
    if(![payload isKindOfClass:NSDictionary.class])return NO;
    NSDictionary *s=payload;
    if(!tb_finite_number(s[@"active"])||![s[@"active"] boolValue])return NO;
    if(![s[@"id"] isKindOfClass:NSString.class]||![s[@"id"] length])return NO;
    for(NSString *k in @[@"duration",@"time",@"rate",@"paused",@"seeking"])if(!tb_finite_number(s[k]))return NO;
    double d=[s[@"duration"] doubleValue],t=[s[@"time"] doubleValue];
    if(d<=0||d>1e12||t<0||t>d)return NO;
    if(s[@"scrubbing"]&&!tb_finite_number(s[@"scrubbing"]))return NO;
    if(s[@"scrubSettling"]&&!tb_finite_number(s[@"scrubSettling"]))return NO;
    if(s[@"advancing"]&&!tb_finite_number(s[@"advancing"]))return NO;
    if(s[@"scrubSource"]&&![s[@"scrubSource"] isKindOfClass:NSString.class])return NO;
    if(([s[@"scrubbing"] boolValue]||[s[@"scrubSettling"] boolValue])&&(!tb_finite_number(s[@"scrubTime"])||[s[@"scrubTime"] doubleValue]<0||[s[@"scrubTime"] doubleValue]>d))return NO;
    if(![s[@"chapters"] isKindOfClass:NSArray.class]||![s[@"diagnostics"] isKindOfClass:NSDictionary.class])return NO;
    double previous=-1;
    for(id c in s[@"chapters"]){
        if(![c isKindOfClass:NSDictionary.class]||!tb_finite_number(c[@"start"])||![c[@"title"] isKindOfClass:NSString.class])return NO;
        double start=[c[@"start"] doubleValue];
        if(start<0||start>=d||start<=previous||(previous<0&&start!=0))return NO;
        previous=start;
    }
    return YES;
}
#endif
