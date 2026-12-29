#import "../src/state_validation.h"
#include <assert.h>
#include <stdio.h>
int main(void){@autoreleasepool{
    NSDictionary *valid=@{@"active":@YES,@"id":@"abc",@"documentToken":@"doc",@"fullscreenTarget":@NO,@"presentationRevision":@0,@"duration":@100,@"time":@20,@"rate":@1,@"paused":@NO,@"seeking":@NO,@"chapters":@[@{@"start":@0,@"title":@"Intro"},@{@"start":@40,@"title":@"Next"}],@"diagnostics":@{@"activeIndex":@0}};
    assert(tb_valid_state(valid));
    NSMutableDictionary *state=[valid mutableCopy];
    state[@"chapters"]=@[];state[@"diagnostics"]=@{@"activeIndex":NSNull.null};assert(tb_valid_state(state));
    assert(!tb_valid_state(NSNull.null));assert(!tb_valid_state(@[]));
    for(NSString *k in @[@"active",@"id",@"documentToken",@"fullscreenTarget",@"presentationRevision",@"duration",@"time",@"rate",@"paused",@"seeking",@"chapters",@"diagnostics"]){state=[valid mutableCopy];state[k]=NSNull.null;assert(!tb_valid_state(state));}
    for(id chapters in @[@[@"wrong"],@[@{@"start":@1,@"title":@"wrong"}],@[@{@"start":@0,@"title":NSNull.null}],@[@{@"start":@0,@"title":@"a"},@{@"start":@0,@"title":@"b"}],@[@{@"start":@0,@"title":@"a"},@{@"start":@100,@"title":@"b"}]]){state=[valid mutableCopy];state[@"chapters"]=chapters;assert(!tb_valid_state(state));}
    state=[valid mutableCopy];state[@"scrubbing"]=@YES;state[@"scrubTime"]=@70;assert(tb_valid_state(state));
    state[@"scrubTime"]=@101;assert(!tb_valid_state(state));state[@"scrubTime"]=NSNull.null;assert(!tb_valid_state(state));
    state=[valid mutableCopy];state[@"scrubSettling"]=@YES;state[@"scrubTime"]=@70;assert(tb_valid_state(state));state[@"scrubTime"]=@101;assert(!tb_valid_state(state));
    state=[valid mutableCopy];state[@"time"]=@101;assert(!tb_valid_state(state));
    state=[valid mutableCopy];state[@"duration"]=@(NAN);assert(!tb_valid_state(state));
    state=[valid mutableCopy];state[@"documentToken"]=@123;assert(!tb_valid_state(state));
    state=[valid mutableCopy];state[@"heatImage"]=[@"" stringByPaddingToLength:2*1024*1024+1 withString:@"a" startingAtIndex:0];assert(!tb_valid_state(state));
    state=[valid mutableCopy];state[@"presentationRevision"]=@(-1);assert(!tb_valid_state(state));
    NSMutableDictionary *seed=[valid mutableCopy];seed[@"metadataToken"]=@"m1";
    NSMutableDictionary *delta=[seed mutableCopy];[delta removeObjectForKey:@"chapters"];
    assert(tb_valid_state(tb_expand_state(delta,seed)));
    assert(tb_valid_state_reusing(tb_expand_state(delta,seed),seed));
    seed[@"buffered"]=@[@0,@48.5,@60,@100];
    assert(tb_valid_state(seed)&&!tb_expand_state(delta,seed)[@"buffered"]);
    delta[@"buffered"]=@[];
    assert(tb_valid_state_reusing(tb_expand_state(delta,seed),seed));
    NSMutableArray *many=[NSMutableArray array];
    for(int i=0;i<2048;i++){[many addObject:@(i/32.)];[many addObject:@((i+0.5)/32.)];}
    assert(tb_valid_buffered(many,100));
    [many addObjectsFromArray:@[@70,@90]];
    for(id invalid in @[NSNull.null,@{},@[@0],@[@0,@"2"],@[@NO,@10],@[@0,@YES],
                        @[@(NAN),@1],@[@0,@(INFINITY)],@[@(-1),@3],@[@2,@2],@[@3,@2],
                        @[@0,@101],@[@0,@55,@50,@80],many]){
        delta[@"buffered"]=invalid;
        assert(!tb_valid_state_reusing(tb_expand_state(delta,seed),seed));
    }
    [delta removeObjectForKey:@"buffered"];
    puts("PASS: bounded media ranges validated independently of reused chapter metadata");
    delta[@"duration"]=@30;
    assert(!tb_valid_state_reusing(tb_expand_state(delta,seed),seed));
    delta[@"duration"]=@100;delta[@"scrubbing"]=@YES;delta[@"scrubTime"]=@101;
    assert(!tb_valid_state_reusing(tb_expand_state(delta,seed),seed));
    delta[@"scrubTime"]=@50;
    delta[@"chapters"]=@[@{@"start":@5,@"title":@"Invalid first chapter"}];
    assert(!tb_valid_state_reusing(tb_expand_state(delta,seed),seed));
    [delta removeObjectForKey:@"chapters"];
    delta[@"documentToken"]=@"other";assert(tb_expand_state(delta,seed)==nil);
    delta[@"documentToken"]=@"doc";delta[@"metadataToken"]=@"m2";assert(tb_expand_state(delta,seed)==nil);
    NSArray *keys=@[@"id",@"documentToken",@"fullscreenTarget",@"presentationRevision",@"duration",@"time",@"rate",@"paused",@"seeking",@"chapters",@"diagnostics",@"heatImage",@"metadataToken",@"buffered"];
    NSArray *bad=@[NSNull.null,@[],@{},@"",@(NAN),@(-1),@"a"];
    for(unsigned i=0;i<4096;i++){@autoreleasepool{NSMutableDictionary *probe=[valid mutableCopy];probe[keys[i%keys.count]]=bad[(i/keys.count)%bad.count];(void)tb_valid_state(probe);}}
    puts("PASS: Foundation JSON validation assertions and 4096 shape mutations");
}return 0;}
