#import "app_controller.h"
#import "update_task.h"
#import <QuartzCore/QuartzCore.h>
#import <unistd.h>
@implementation Delegate (Update)
- (NSString *)versionLabel {
    NSString *version=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return version.length?[NSString stringWithFormat:@"ChapterBar v%@",version]:@"ChapterBar";
}
- (void)updateNotice:(NSString *)title detail:(NSString *)detail {
    [NSApp activateIgnoringOtherApps:YES];
    NSAlert *alert=[NSAlert new];alert.messageText=title;alert.informativeText=detail?:@"";
    [alert addButtonWithTitle:@"확인"];[alert runModal];
}
- (void)setUpdateBusy:(BOOL)busy title:(NSString *)title {
    self.updating=busy;self.updateMenuItem.title=title?:@"업데이트 확인…";
    self.updateMenuItem.action=busy?NULL:@selector(checkUpdate:);
    self.updateMenuItem.enabled=!busy;
}
- (void)checkUpdate:(id)sender {
    if(self.updating)return;
    NSString *script=[NSBundle.mainBundle pathForResource:@"update" ofType:@"sh"];
    NSString *current=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    NSString *app=NSBundle.mainBundle.bundlePath;
    if(!script.length||!current.length){[self updateNotice:@"업데이트 확인 실패" detail:@"설치 파일을 다시 확인해 주세요."];return;}
    [self setUpdateBusy:YES title:@"업데이트 확인 중…"];
    runUpdateTask(script,@[@"check"],^(int status,NSString *output){
        NSRegularExpression *version=[NSRegularExpression regularExpressionWithPattern:@"^[0-9]+\\.[0-9]+\\.[0-9]+$" options:0 error:nil];
        if(status!=0||![version numberOfMatchesInString:output options:0 range:NSMakeRange(0,output.length)]){
            [self setUpdateBusy:NO title:nil];[self updateNotice:@"업데이트 확인 실패" detail:output];return;
        }
        if([output compare:current options:NSNumericSearch]!=NSOrderedDescending){
            [self setUpdateBusy:NO title:nil];[self updateNotice:@"현재 최신 버전입니다" detail:[self versionLabel]];return;
        }
        [NSApp activateIgnoringOtherApps:YES];
        NSAlert *alert=[NSAlert new];alert.messageText=[NSString stringWithFormat:@"ChapterBar v%@ 업데이트",output];
        alert.informativeText=[NSString stringWithFormat:@"v%@ → v%@\n앱을 자동으로 재시작합니다.",current,output];
        [alert addButtonWithTitle:@"업데이트"];[alert addButtonWithTitle:@"취소"];
        if([alert runModal]!=NSAlertFirstButtonReturn){[self setUpdateBusy:NO title:nil];return;}
        [self setUpdateBusy:YES title:@"다운로드 및 검증 중…"];
        runUpdateTask(script,@[@"prepare",app,current,output],^(int result,NSString *stage){
            NSString *parent=app.stringByDeletingLastPathComponent;
            NSString *expected=[parent stringByAppendingPathComponent:@".chapterbar-update."];
            NSString *helper=[stage stringByAppendingPathComponent:@"update.sh"];
            if(result!=0||![stage hasPrefix:expected]||![NSFileManager.defaultManager fileExistsAtPath:helper]){
                [self setUpdateBusy:NO title:nil];[self updateNotice:@"업데이트 준비 실패" detail:stage];return;
            }
            // The copied helper is outside the app bundle and survives its replacement.
            NSTask *task=[NSTask new];task.launchPath=@"/bin/bash";
            task.arguments=@[helper,@"apply",app,current,output,[NSString stringWithFormat:@"%d",NSProcessInfo.processInfo.processIdentifier]];
            NSString *log=[stage stringByAppendingPathComponent:@"update.log"];
            [NSFileManager.defaultManager createFileAtPath:log contents:nil attributes:@{NSFilePosixPermissions:@0600}];
            NSFileHandle *handle=[NSFileHandle fileHandleForWritingAtPath:log];
            if(handle){task.standardOutput=handle;task.standardError=handle;}
            NSError *error=nil;
            if(![task launchAndReturnError:&error]){
                [handle closeFile];[self setUpdateBusy:NO title:nil];[self updateNotice:@"업데이트 시작 실패" detail:error.localizedDescription];return;
            }
            [handle closeFile];
            [self setUpdateBusy:YES title:@"업데이트 적용 준비 중…"];
            NSString *receipt=[stage stringByAppendingPathComponent:@"apply-ready"];
            NSString *expectedReceipt=[NSString stringWithFormat:@"%d\n%@\n",getpid(),output];
            double deadline=CACurrentMediaTime()+15;
            [NSTimer scheduledTimerWithTimeInterval:.1 repeats:YES block:^(NSTimer *timer){
                NSString *value=[NSString stringWithContentsOfFile:receipt encoding:NSUTF8StringEncoding error:nil];
                if(task.running&&[value isEqualToString:expectedReceipt]){
                    [timer invalidate];[NSApp terminate:nil];return;
                }
                if(!task.running||CACurrentMediaTime()>=deadline){
                    [timer invalidate];if(task.running)[task terminate];
                    [self setUpdateBusy:NO title:nil];
                    [self updateNotice:@"업데이트 적용 준비 실패" detail:[NSString stringWithFormat:@"기존 앱은 종료하지 않았습니다.\n%@",log]];
                }
            }];
        });
    });
}
@end
