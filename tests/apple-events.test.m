#import "../src/raw_apple_events.h"
#include <assert.h>
#include <stdio.h>
int main(void){@autoreleasepool{
    // Local handler: no Safari, Automation consent or side effects required.
    NSDictionary *error=nil;
    NSAppleScript *script=[[NSAppleScript alloc] initWithSource:@"on cbtest(txt, n)\nreturn txt & (n as text)\nend cbtest"];
    assert([script compileAndReturnError:&error]);
    for(int i=1;i<=10;i++){
        NSAppleEventDescriptor *event=CBScriptHandlerEvent(@"cbtest",@[[NSAppleEventDescriptor descriptorWithString:@"test"],[NSAppleEventDescriptor descriptorWithInt32:i]]);
        NSAppleEventDescriptor *reply=[script executeAppleEvent:event error:&error];
        assert(([reply.stringValue isEqualToString:[NSString stringWithFormat:@"test%d",i]]));
    }
    NSAppleEventDescriptor *window=CBSpecifier('cwin','ID  ',[NSAppleEventDescriptor descriptorWithInt32:42],[NSAppleEventDescriptor nullDescriptor]);
    assert(window&&window.descriptorType=='obj ');
    NSAppleEventDescriptor *tab=CBSpecifier('tab ','indx',[NSAppleEventDescriptor descriptorWithInt32:3],window);
    assert(tab&&tab.descriptorType=='obj ');
    puts("PASS: compiled local handler argument transport and indexed window specifier");
}return 0;}
