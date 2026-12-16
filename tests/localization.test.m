#import <Foundation/Foundation.h>
#include <assert.h>
#include <stdio.h>

static NSDictionary *readTable(NSString *folder,NSString *name){
    NSString *path=[folder stringByAppendingPathComponent:name];
    NSString *source=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    return [source propertyListFromStringsFileFormat];
}
int main(void){@autoreleasepool{
    NSBundle *bundle=NSBundle.mainBundle;
    NSString *expected=NSProcessInfo.processInfo.environment[@"CB_TEST_LANGUAGE"];
    assert([bundle.preferredLocalizations.firstObject isEqualToString:expected]);
    NSString *folder=[bundle.resourcePath stringByAppendingPathComponent:[expected stringByAppendingString:@".lproj"]];
    NSDictionary *table=readTable(folder,@"Localizable.strings");
    NSDictionary *info=readTable(folder,@"InfoPlist.strings");
    assert(table.count>0&&info.count>0);
    NSString *base=[bundle.resourcePath stringByAppendingPathComponent:@"en.lproj"];
    NSDictionary *english=readTable(base,@"Localizable.strings");
    assert(table.count==english.count);
    for(NSString *key in table){
        assert(english[key]&&[table[key] length]);
        NSString *value=[bundle localizedStringForKey:key value:@"__MISSING__" table:nil];
        assert([value isEqualToString:table[key]]);
    }
    for(NSString *key in info)assert([[bundle objectForInfoDictionaryKey:key] isEqualToString:info[key]]);
    printf("PASS: %s bundle, %lu strings and localized permission text\n",expected.UTF8String,(unsigned long)table.count);
}return 0;}
