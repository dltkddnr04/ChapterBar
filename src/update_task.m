#import "update_task.h"
void runUpdateTask(NSString *script,NSArray<NSString *> *arguments,UpdateResult completion){
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        @autoreleasepool {
            NSTask *task=[NSTask new];task.launchPath=@"/bin/bash";
            task.arguments=[@[script] arrayByAddingObjectsFromArray:arguments];
            NSPipe *pipe=[NSPipe pipe];task.standardOutput=pipe;task.standardError=pipe;
            NSError *error=nil;
            if(![task launchAndReturnError:&error]){
                dispatch_async(dispatch_get_main_queue(),^{completion(-1,error.localizedDescription?:NSLocalizedString(@"Couldn’t start the task.", nil));});return;
            }
            [pipe.fileHandleForWriting closeFile];
            NSData *data=[pipe.fileHandleForReading readDataToEndOfFile];
            [task waitUntilExit];
            NSString *raw=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            NSString *output=[(raw?:@"") stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            int result=task.terminationStatus;
            dispatch_async(dispatch_get_main_queue(),^{completion(result,output);});
        }
    });
}
