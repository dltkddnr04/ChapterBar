#import <Foundation/Foundation.h>
typedef void (^UpdateResult)(int,NSString *);
void runUpdateTask(NSString *script,NSArray<NSString *> *arguments,UpdateResult completion);
