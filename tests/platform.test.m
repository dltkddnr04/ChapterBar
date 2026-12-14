#import "../src/platform.h"
#include <assert.h>
@interface Fake:NSObject
@property int calls;
- (void)one:(id)arg;
- (void)two:(id)a other:(id)b;
- (void)three:(id)a placement:(NSInteger)p other:(id)b;
- (id)object;
- (void)bad:(NSInteger)x;
- (void)throws:(id)x;
@end
@implementation Fake
- (void)one:(id)arg{(void)arg;self.calls++;}
- (void)two:(id)a other:(id)b{(void)a;(void)b;self.calls++;}
- (void)three:(id)a placement:(NSInteger)p other:(id)b{(void)a;(void)b;assert(p==0);self.calls++;}
- (id)object{return @"value";}
- (void)bad:(NSInteger)x{(void)x;self.calls++;}
- (void)throws:(id)x{(void)x;@throw [NSException exceptionWithName:@"Test" reason:@"fault injection" userInfo:nil];}
@end
int main(void){@autoreleasepool{
    Fake *f=[Fake new];
    assert(CBVoidCall(f,@selector(one:),@[@"a"]));
    assert(CBVoidCall(f,@selector(two:other:),@[@"a",NSNull.null]));
    assert(CBModalPlacement(f,@selector(three:placement:other:),@"a",nil));
    assert([CBObjectCall(f,@selector(object)) isEqual:@"value"]);
    assert(!CBVoidCall(f,@selector(bad:),@[@"a"]));
    assert(!CBVoidCall(f,@selector(one:),@[]));
    assert(!CBVoidCall(f,@selector(throws:),@[@"a"]));
    assert(!CBModalPlacement(f,@selector(two:other:),@"a",nil));
    assert(f.calls==3);
    puts("PASS: private API signature and exception fault injection");
}return 0;}
