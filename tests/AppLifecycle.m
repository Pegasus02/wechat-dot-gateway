#define main GatewayProductionMain
#import "Panel.m"
#undef main
#import <math.h>

@interface QAHarness : Panel
@property(copy) NSString *out;
@end
@implementation QAHarness
-(void)show:(id)sender{} // Do not take focus or expose any real user's windows.
-(void)applicationDidFinishLaunching:(NSNotification*)n {
 [super applicationDidFinishLaunching:n];
 self.window.excludedFromWindowsMenu=YES;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
   [self refresh:nil];
   if(!self.worker.running || !self.statusStop.enabled || self.statusStart.enabled)exit(31);
   if(![self.recent.stringValue containsString:@"微信"] || ![self.state.stringValue containsString:@"进程"])exit(32);
   NSString *state=[self.settingsRoot stringByAppendingPathComponent:@"wechat-daily-result.json"];
   NSDictionary *summary=DGReadJSON(state,8192);
   if(![summary[@"state"] isEqual:@"sent"] || ![self.recent.stringValue containsString:@"已交给微信"])exit(33);
   // Independent instance cannot take the same worker lock or start a second process.
   Panel *other=[Panel new];other.settingsRoot=self.settingsRoot;other.lockFD=-1;other.testing=YES;[other start:nil];
   if(other.worker.running || other.lockFD>=0)exit(34);
   [self.window.contentView layoutSubtreeIfNeeded];
   if(self.window.frame.size.width<400)exit(35);
   pid_t child=self.worker.processIdentifier;
   [self.window close];
   if(!self.worker.running||[self applicationShouldTerminateAfterLastWindowClosed:NSApp])exit(36);
   [[NSString stringWithFormat:@"%d",child] writeToFile:self.out atomically:YES encoding:NSUTF8StringEncoding error:NULL];
   // Trigger the real NSApplicationShouldTerminate -> async stop -> termination callback.
   [NSApp performSelector:@selector(terminate:) withObject:self afterDelay:0.0];
 });
}
@end
int main(int argc,char**argv){@autoreleasepool{
 if(argc!=3)return 3;
 [NSApplication sharedApplication];[NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
 __attribute__((objc_precise_lifetime)) QAHarness *p=[QAHarness new];p.testing=YES;p.lockFD=-1;p.settingsRoot=[NSString stringWithUTF8String:argv[1]];p.out=[NSString stringWithUTF8String:argv[2]];
 NSApp.delegate=p;[NSApp run];return 0;
}}
