#import <Foundation/Foundation.h>
#import <SafariServices/SafariServices.h>
@interface CBExtensionHandler : NSObject <NSExtensionRequestHandling>
@end
@implementation CBExtensionHandler
- (void)beginRequestWithExtensionContext:(NSExtensionContext *)context{
    NSExtensionItem *response=[NSExtensionItem new];
    response.userInfo=@{SFExtensionMessageKey:@{@"protocol":@2}};
    [context completeRequestReturningItems:@[response] completionHandler:nil];
}
@end
