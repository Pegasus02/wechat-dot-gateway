#import <Cocoa/Cocoa.h>
#import "GatewayCore.h"
#import <sys/stat.h>
#import <unistd.h>
#import <signal.h>
#import <fcntl.h>
#import <sys/file.h>
static NSString *root(void){return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/WeChatGatewayPanel"];}
static NSDictionary *readJSON(NSString *p){return DGReadJSON(p,65536) ?: @{};}
@interface Panel:NSObject<NSApplicationDelegate,NSWindowDelegate>
@property(strong) NSWindow *window;
@property(strong) NSTextField *state,*recent,*note;
@property(strong) NSButton *start,*stop,*progress;
@property(strong) NSPopUpButton *style;
@property(strong) NSTimer *timer;
@property(strong) NSStatusItem *statusItem;
@property(strong) NSMenuItem *statusState,*statusStart,*statusStop;

@property(copy) NSString *settingsRoot;
@property BOOL busy,testing,wantRunning,quitting,stopping;
@property(copy) NSString *configError;
@property(strong) NSDate *startedAt;
@property int lockFD;
@property(strong) NSTask *worker;
@property(strong) NSDate *retryAfter;
@property NSUInteger launchFailures;

@end
@implementation Panel
-(void)show:(id)sender{[NSApp activateIgnoringOtherApps:YES];[self.window makeKeyAndOrderFront:nil];}
-(BOOL)applicationShouldHandleReopen:(NSApplication*)app hasVisibleWindows:(BOOL)has{[self show:nil];return YES;}
-(BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication*)sender{return NO;}
-(void)applicationDidFinishLaunching:(NSNotification*)n{
 [self build];[self setupStatus];[self show:nil];
 [self start:nil];[self refresh:nil];
 self.timer=[NSTimer scheduledTimerWithTimeInterval:3 target:self selector:@selector(refresh:) userInfo:nil repeats:YES];
}
-(NSMenuItem*)actionItem:(NSString*)title action:(SEL)action menu:(NSMenu*)menu {
 NSMenuItem *i=[menu addItemWithTitle:title action:action keyEquivalent:@""];i.target=self;return i;
}
-(void)setupStatus{
 self.statusItem=[[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
 NSMenu *menu=[NSMenu new];menu.autoenablesItems=NO;
 self.statusState=[menu addItemWithTitle:@"网关启动中" action:nil keyEquivalent:@""];self.statusState.enabled=NO;
 [self actionItem:@"打开网关面板" action:@selector(show:) menu:menu];
 [self actionItem:@"网关自查…" action:@selector(showHealth:) menu:menu];
 [self actionItem:@"打开配置文件夹" action:@selector(reveal:) menu:menu];
 [menu addItem:NSMenuItem.separatorItem];
 self.statusStart=[self actionItem:@"启动网关" action:@selector(start:) menu:menu];
 self.statusStop=[self actionItem:@"停止网关…" action:@selector(stop:) menu:menu];
 [menu addItem:NSMenuItem.separatorItem];
 [self actionItem:@"退出 App 并断开" action:@selector(quit:) menu:menu];
 self.statusItem.menu=menu;
 [self updateStatus];
}
-(void)quit:(id)sender{[NSApp terminate:sender];}
-(void)updateStatus{
 BOOL on=self.worker.isRunning;
 self.statusState.title=self.stopping?@"正在停止进程":(self.busy?@"正在准备":(on?@"进程运行中":(self.configError?@"需要配置":(self.wantRunning?@"等待重试":@"已停止"))));
 self.statusStart.enabled=!self.stopping&&!self.busy&&!on;
 self.statusStop.enabled=!self.stopping&&!self.busy&&(on||self.wantRunning);
 NSString *symbol=on?@"bubble.left.and.bubble.right.fill":@"bubble.left.and.bubble.right";
 NSImage *img=[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:@"微信 Dot 网关"];
 img.template=YES;
 self.statusItem.button.image=img;
 self.statusItem.button.title=img?@"":@"网关";
 self.statusItem.button.toolTip=[@"微信 Dot 网关 · " stringByAppendingString:self.statusState.title];
 self.statusItem.button.accessibilityLabel=self.statusItem.button.toolTip;
}
-(NSTextField*)label:(NSString*)text size:(CGFloat)size weight:(NSFontWeight)weight{
 NSTextField *l=[NSTextField wrappingLabelWithString:text];l.font=[NSFont systemFontOfSize:size weight:weight];return l;
}
-(NSStackView*)stack:(NSArray<NSView*>*)items horizontal:(BOOL)horizontal {
 NSStackView *stack=[NSStackView stackViewWithViews:items];
 stack.orientation=horizontal?NSUserInterfaceLayoutOrientationHorizontal:NSUserInterfaceLayoutOrientationVertical;
 stack.alignment=horizontal?NSLayoutAttributeCenterY:NSLayoutAttributeLeading;stack.spacing=9;return stack;
}
-(NSButton*)action:(NSString*)text sel:(SEL)sel {return [NSButton buttonWithTitle:text target:self action:sel];}
-(BOOL)ensureDirectory{
 return [NSFileManager.defaultManager createDirectoryAtPath:self.settingsRoot withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:NULL];
}
-(NSString*)workerPath{return [self.settingsRoot stringByAppendingPathComponent:@"worker.json"];}
-(void)reveal:(id)sender{if([self ensureDirectory]) [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:self.settingsRoot isDirectory:YES]];}
-(DGConfigStatus)healthConfigStatus {
 // A private build can override this probe to inspect its existing local configuration source.
 NSString *path=self.workerPath;
 struct stat entry;
 if (lstat(path.fileSystemRepresentation,&entry) != 0)
     return errno == ENOENT ? DGConfigStatusMissing : DGConfigStatusUnavailable;
 NSDictionary *cfg=DGReadJSON(path,65536);
 return DGConfigIssue(cfg) ? DGConfigStatusInvalid : DGConfigStatusValid;
}
-(NSString*)healthReport {
 DGWorkerStatus state=self.stopping?DGWorkerStatusStopping:(self.busy?DGWorkerStatusStarting:
     (self.worker.isRunning?DGWorkerStatusRunning:(self.wantRunning?DGWorkerStatusRetrying:DGWorkerStatusStopped)));
 NSString *statusFile=[self.settingsRoot stringByAppendingPathComponent:@"wechat-daily-result.json"];
 return DGHealthReport([self healthConfigStatus],state,DGReadJSON(statusFile,8192),[NSDate date]);
}
-(BOOL)copyHealth:(NSString*)report pasteboard:(NSPasteboard*)pb {
 if (!report.length) return NO;
 [pb clearContents];
 return [pb setString:report forType:NSPasteboardTypeString];
}
-(void)showHealth:(id)sender {
 if (self.window.attachedSheet) return;
 // Only inspect local state. Calling refresh: here could restart the worker.
 NSString *report=[self healthReport];
 [self show:nil];
 NSAlert *alert=[NSAlert new];alert.messageText=@"网关自查";
 alert.informativeText=[report substringFromIndex:[report rangeOfString:@"\n"].location+1];
 [alert addButtonWithTitle:@"完成"];
 [alert addButtonWithTitle:@"复制脱敏报告"];
 [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response){
   if (response!=NSAlertSecondButtonReturn) return;
   BOOL copied=[self copyHealth:report pasteboard:NSPasteboard.generalPasteboard];
   self.note.stringValue=copied?@"脱敏报告已复制，未上传。":@"复制失败，请重试。";
 }];
}
-(void)chooseConfig:(id)sender {
 if(self.worker.running || self.wantRunning || self.stopping){self.note.stringValue=@"请先停止网关，再更换配置。";return;}
 NSOpenPanel *dialog=[NSOpenPanel openPanel];dialog.canChooseFiles=YES;dialog.canChooseDirectories=NO;dialog.allowsMultipleSelection=NO;dialog.allowedFileTypes=@[@"json"];dialog.prompt=@"检查配置";
 [dialog beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response){
  if(response!=NSModalResponseOK)return;
  NSDictionary *cfg=DGReadJSON(dialog.URL.path,65536);NSString *issue=DGConfigIssue(cfg);
  if(issue){self.note.stringValue=issue;return;}
  NSAlert *alert=[NSAlert new]; alert.messageText=@"使用这份本地配置？";
  alert.informativeText=[NSString stringWithFormat:@"将替换当前网关配置。只导入你信任的程序；不会立即启动。\n可执行程序：%@\n参数数量：%lu",cfg[@"executable"],(unsigned long)[cfg[@"arguments"] count]];[alert addButtonWithTitle:@"使用配置"];[alert addButtonWithTitle:@"取消"];
  [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r){
    if(r!=NSAlertFirstButtonReturn)return;
    NSData *json=[NSJSONSerialization dataWithJSONObject:cfg options:0 error:NULL];
    if(![self ensureDirectory] || ![json writeToFile:self.workerPath options:NSDataWritingAtomic error:NULL]){self.note.stringValue=@"配置保存失败。";return;}
    self.configError=nil;self.note.stringValue=@"配置已验证。点击「启动」后才运行。";[self refresh:nil];
  }];
 }];
}
-(void)build{
 NSMenu *m=[NSMenu new];NSMenuItem *app=[NSMenuItem new];[m addItem:app];NSMenu *am=[NSMenu new];[am addItemWithTitle:@"退出并断开" action:@selector(terminate:) keyEquivalent:@"q"];app.submenu=am;NSApp.mainMenu=m;
 self.window=[[NSWindow alloc]initWithContentRect:NSMakeRect(0,0,560,415) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];self.window.minSize=NSMakeSize(495,432);self.window.title=@"微信 Dot 网关";self.window.releasedWhenClosed=NO;self.window.delegate=self;[self.window center];
 self.state=[self label:@"正在检查本机进程…" size:17 weight:NSFontWeightSemibold];
 self.recent=[self label:@"" size:13 weight:NSFontWeightRegular];
 self.start=[self action:@"启动" sel:@selector(start:)];self.stop=[self action:@"停止…" sel:@selector(stop:)];
 NSStackView *buttons=[self stack:@[self.start,self.stop,[self action:@"刷新" sel:@selector(refresh:)],[self action:@"网关自查…" sel:@selector(showHealth:)]] horizontal:YES];
 self.style=[[NSPopUpButton alloc]initWithFrame:NSZeroRect pullsDown:NO];[self.style addItemsWithTitles:@[@"默认",@"精简",@"详细"]];self.style.target=self;self.style.action=@selector(save:);
 self.progress=[NSButton checkboxWithTitle:@"长任务先发等待提示" target:self action:@selector(save:)];
 self.note=[self label:@"设置保存在本机，后端支持时生效。" size:12 weight:NSFontWeightRegular];self.note.textColor=NSColor.secondaryLabelColor;
 NSTextField *foot=[self label:@"关闭窗口后仍可在菜单栏管理。停止或退出才会断开。" size:12 weight:NSFontWeightRegular];foot.textColor=NSColor.secondaryLabelColor;
 NSTextField *intro=[self label:@"微信 ↔ ChatGPT Dot" size:25 weight:NSFontWeightBold];
 NSBox *line=[NSBox new];line.boxType=NSBoxSeparator;
 NSImageView *brand=[NSImageView imageViewWithImage:NSApp.applicationIconImage];brand.imageScaling=NSImageScaleProportionallyUpOrDown;[NSLayoutConstraint activateConstraints:@[[brand.widthAnchor constraintEqualToConstant:46],[brand.heightAnchor constraintEqualToConstant:46]]];
 NSStackView *heading=[self stack:@[brand,[self stack:@[intro,[self label:@"本地网关控制台" size:12 weight:NSFontWeightRegular]] horizontal:NO]] horizontal:YES];heading.spacing=12;
 NSStackView *all=[self stack:@[heading,self.state,self.recent,buttons,line,[self label:@"连接配置" size:15 weight:NSFontWeightSemibold],[self stack:@[[self action:@"导入配置…" sel:@selector(chooseConfig:)],[self action:@"打开配置文件夹" sel:@selector(reveal:)]] horizontal:YES],[self label:@"回复偏好" size:15 weight:NSFontWeightSemibold],[self stack:@[[self label:@"风格" size:13 weight:NSFontWeightRegular],self.style,self.progress] horizontal:YES],self.note,foot] horizontal:NO];all.spacing=12;all.translatesAutoresizingMaskIntoConstraints=NO;[self.window.contentView addSubview:all];
 NSView *content=self.window.contentView;
 [NSLayoutConstraint activateConstraints:@[[all.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:24],[all.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-24],[all.topAnchor constraintEqualToAnchor:content.topAnchor constant:20],[all.bottomAnchor constraintLessThanOrEqualToAnchor:content.bottomAnchor constant:-16],[line.widthAnchor constraintEqualToAnchor:all.widthAnchor]]];
 [self loadSettings];
}
-(NSString*)settingsPath{return [self.settingsRoot stringByAppendingPathComponent:@"panel-settings.json"];}
-(NSArray*)styles{return @[@"normal",@"concise",@"detailed"];}
-(void)loadSettings{NSDictionary *d=readJSON([self settingsPath]);NSUInteger i=[[self styles] indexOfObject:d[@"reply_style"]?:@"normal"];[self.style selectItemAtIndex:i==NSNotFound?0:i];id b=d[@"progress_notice"];self.progress.state=([b isKindOfClass:NSNumber.class]?![b boolValue]:NO)?NSControlStateValueOff:NSControlStateValueOn;}
-(void)save:(id)sender{
 NSMutableDictionary *d=[readJSON([self settingsPath]) mutableCopy];d[@"reply_style"]=[self styles][self.style.indexOfSelectedItem];d[@"progress_notice"]=@(self.progress.state==NSControlStateValueOn);
 [self ensureDirectory];
 NSData *bytes=[NSJSONSerialization dataWithJSONObject:d options:0 error:NULL];
 if(bytes && [bytes writeToFile:[self settingsPath] options:NSDataWritingAtomic error:NULL]){chmod(self.settingsPath.fileSystemRepresentation,0600);self.note.stringValue=@"已保存，支持这些设置的后端会在后续消息中使用。";}else{self.note.stringValue=@"保存失败，已恢复上次设置。";[self loadSettings];}
}
-(void)refresh:(id)sender{
 if(self.busy||self.stopping)return;
 BOOL on=self.worker.isRunning;
 if(!on && self.wantRunning && self.worker){int code=self.worker.terminationStatus;self.worker=nil;if(self.startedAt && -self.startedAt.timeIntervalSinceNow>=120)self.launchFailures=0;self.launchFailures++;self.retryAfter=[NSDate dateWithTimeIntervalSinceNow:DGBackoff(self.launchFailures)];self.note.stringValue=[NSString stringWithFormat:@"进程已退出（%d），后台将在 %.0f 秒后重试。",code,DGBackoff(self.launchFailures)];}
 if(!on && self.wantRunning && self.retryAfter && [self.retryAfter timeIntervalSinceNow]<=0){[self spawnConfigured];on=self.worker.isRunning;}
 self.start.enabled=!on;self.stop.enabled=on||self.wantRunning;
 self.state.stringValue=on?@"进程运行中 · 不代表微信已连接":(self.configError?@"尚未就绪 · 检查连接配置":(self.wantRunning?@"正在等待重试":@"进程已停止"));
 self.state.textColor=on?NSColor.labelColor:(self.configError?NSColor.systemOrangeColor:NSColor.secondaryLabelColor);
 NSDictionary *d=DGReadJSON([self.settingsRoot stringByAppendingPathComponent:@"wechat-daily-result.json"],8192);
 self.recent.stringValue=[@"最近投递：" stringByAppendingString:DGDeliverySummary(d)];
 [self updateStatus];
}
-(BOOL)spawnArgs:(NSArray *)args cwd:(NSString*)wd env:(NSDictionary*)extra {
 if(self.worker.isRunning)return YES;
 if(![args isKindOfClass:NSArray.class] || !args.count || ![args[0] isKindOfClass:NSString.class] || ![args[0] isAbsolutePath]) return NO;
 for(id a in args)if(![a isKindOfClass:NSString.class])return NO;
 if(wd && (![wd isKindOfClass:NSString.class]||![wd isAbsolutePath]))return NO;
 if(extra && ![extra isKindOfClass:NSDictionary.class])return NO;
 for(id k in extra)if(![k isKindOfClass:NSString.class]||![extra[k] isKindOfClass:NSString.class])return NO;
 NSTask *t=[NSTask new];t.executableURL=[NSURL fileURLWithPath:args[0]];
 t.arguments=[args subarrayWithRange:NSMakeRange(1,args.count-1)];
 if(wd)t.currentDirectoryURL=[NSURL fileURLWithPath:wd isDirectory:YES];
 NSMutableDictionary *env=[NSMutableDictionary dictionary];NSDictionary *parent=NSProcessInfo.processInfo.environment;
 for(NSString *key in @[@"HOME",@"PATH",@"TMPDIR",@"USER",@"LOGNAME",@"LANG",@"LC_ALL",@"LC_CTYPE"]) if(parent[key])env[key]=parent[key];
 if(extra)[env addEntriesFromDictionary:extra];env[@"DOT_GATEWAY_STATE_DIR"]=self.settingsRoot;env[@"ZICHAO_PANEL_PARENT_PID"]=[NSString stringWithFormat:@"%d",getpid()];t.environment=env;
 NSFileHandle *null=[NSFileHandle fileHandleWithNullDevice];t.standardInput=null;t.standardOutput=null;t.standardError=null;
 if(![t launchAndReturnError:nil])return NO;self.worker=t;self.startedAt=[NSDate date];return YES;
}
-(void)spawnConfigured{
 self.retryAfter=nil;
 NSString *path=self.workerPath;
 NSDictionary *config=DGReadJSON(path,65536);self.configError=[NSFileManager.defaultManager fileExistsAtPath:path]?DGConfigIssue(config):@"还没有后端配置。请导入可信的 worker.json，或先试用仓库的离线示例。";
 if(self.configError){self.wantRunning=NO;self.note.stringValue=self.configError;return;}
 NSString *exe=config[@"executable"];NSArray *params=config[@"arguments"]?:@[];
 NSArray *args=[@[exe] arrayByAddingObjectsFromArray:params];
 if(![self spawnArgs:args cwd:config[@"working_directory"] env:config[@"environment"]]){self.launchFailures++;self.retryAfter=[NSDate dateWithTimeIntervalSinceNow:DGBackoff(self.launchFailures)];self.note.stringValue=@"网关启动失败，App 运行期间会重试。";return;}
 self.note.stringValue=@"网关已启动；设置自动保存。";
}
-(void)start:(id)sender{
 if(self.worker.isRunning||self.stopping)return;
 if(self.lockFD<0){
 if(![NSFileManager.defaultManager createDirectoryAtPath:self.settingsRoot withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:NULL]){self.note.stringValue=@"无法创建设置目录。";return;}
 NSString *path=[self.settingsRoot stringByAppendingPathComponent:@"panel-instance.lock"];int fd=open(path.fileSystemRepresentation,O_RDWR|O_CREAT|O_NOFOLLOW|O_CLOEXEC,0600);
 if(fd<0 || flock(fd,LOCK_EX|LOCK_NB)!=0){if(fd>=0)close(fd);self.note.stringValue=@"无法取得运行锁。请检查是否已有其他窗口在管理网关。";return;}self.lockFD=fd;
 }
 self.wantRunning=YES;self.launchFailures=0;self.configError=nil;self.retryAfter=nil;[self spawnConfigured];[self refresh:nil];
}
-(void)stopAsync:(void (^)(void))done {
 if(self.stopping)return;
 self.stopping=YES;self.wantRunning=NO;self.retryAfter=nil;
 self.state.stringValue=@"正在停止进程…";self.start.enabled=self.stop.enabled=NO;[self updateStatus];
 NSTask *task=self.worker;self.worker=nil;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  if(task.running){[task terminate];for(int i=0;i<75 && task.running;i++)usleep(40000);if(task.running){kill(task.processIdentifier,SIGKILL);[task waitUntilExit];}}
  dispatch_async(dispatch_get_main_queue(),^{self.stopping=NO;[self refresh:nil];if(done)done();if(self.quitting)[NSApp replyToApplicationShouldTerminate:YES];});
 });
}
-(void)stop:(id)sender{
 NSAlert *a=[NSAlert new];a.messageText=@"停止微信网关？";a.informativeText=@"正在处理的消息可能中断。";[a addButtonWithTitle:@"取消"];[a addButtonWithTitle:@"停止"];
 if([a runModal]==NSAlertSecondButtonReturn)[self stopAsync:^{self.note.stringValue=@"手动停止，不会自动重启。";}];
}
-(NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication*)application{
 if(!self.worker.running && !self.stopping)return NSTerminateNow;
 self.quitting=YES;if(!self.stopping)[self stopAsync:nil];return NSTerminateLater;
}
-(void)applicationWillTerminate:(NSNotification*)n{[self.timer invalidate];if(self.lockFD>=0){close(self.lockFD);self.lockFD=-1;}}

@end
int main(int argc,const char **argv){@autoreleasepool{
 umask(0077);
 [NSApplication sharedApplication];__attribute__((objc_precise_lifetime)) Panel *p=[Panel new];p.lockFD=-1;p.settingsRoot=root();
 if(argc==4 && !strcmp(argv[1],"--preview")){
  // Render only this synthetic window; no screen recording, local configuration, or live worker.
  p.settingsRoot=[NSString stringWithUTF8String:argv[2]];
  [p build];p.window.appearance=[NSAppearance appearanceNamed:NSAppearanceNameAqua];p.state.stringValue=@"进程运行中 · 不代表微信已连接";
  p.recent.stringValue=@"最近投递：已交给微信（不代表已读） · 14:30";
  p.note.stringValue=@"离线演示 · 示例状态不含真实聊天记录。";p.start.enabled=NO;
  NSView *view=p.window.contentView;[view layoutSubtreeIfNeeded];[view displayIfNeeded];
  NSBitmapImageRep *rep=[view bitmapImageRepForCachingDisplayInRect:view.bounds];if(!rep)return 21;
  [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
  CGColorSpaceRef color=CGColorSpaceCreateDeviceRGB();
  size_t w=rep.pixelsWide,h=rep.pixelsHigh;
  CGContextRef ctx=CGBitmapContextCreate(NULL,w,h,8,w*4,color,(CGBitmapInfo)kCGImageAlphaNoneSkipLast);
  CGColorSpaceRelease(color);if(!ctx)return 23;
  CGContextSetRGBFillColor(ctx,0.975,0.975,0.98,1);CGContextFillRect(ctx,CGRectMake(0,0,w,h));CGContextDrawImage(ctx,CGRectMake(0,0,w,h),rep.CGImage);
  CGImageRef flat=CGBitmapContextCreateImage(ctx);CGContextRelease(ctx);
  NSBitmapImageRep *out=[[NSBitmapImageRep alloc]initWithCGImage:flat];CGImageRelease(flat);
  NSData *png=[out representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
  return [png writeToFile:[NSString stringWithUTF8String:argv[3]] atomically:YES]?0:22;
 }
 if(argc==3 && !strcmp(argv[1],"--self-test")){p.testing=YES;p.settingsRoot=[NSString stringWithUTF8String:argv[2]];
 NSError *dirError=nil;NSArray *fixture=[NSFileManager.defaultManager contentsOfDirectoryAtPath:p.settingsRoot error:&dirError];
 struct stat dst;if(dirError||!fixture||fixture.count||lstat(p.settingsRoot.fileSystemRepresentation,&dst)||!S_ISDIR(dst.st_mode)||dst.st_uid!=getuid())return 14;
 [p build];if(p.style.indexOfSelectedItem!=0||p.progress.state!=1)return 2;[p.style selectItemAtIndex:2];p.progress.state=0;[p save:nil];[p.style selectItemAtIndex:0];p.progress.state=1;[p loadSettings];if(p.style.indexOfSelectedItem!=2 || p.progress.state!=0)return 3;NSData *demo=[NSJSONSerialization dataWithJSONObject:@{@"executable":@"/bin/sleep",@"arguments":@[@"60"]} options:0 error:NULL];
 if(![demo writeToFile:[p.settingsRoot stringByAppendingPathComponent:@"worker.json"] atomically:YES])return 8;
 [p spawnConfigured];if(!p.worker.running)return 4;pid_t supervised=p.worker.processIdentifier;
 [p setupStatus];if(!p.statusItem.menu||p.statusStart.enabled||!p.statusStop.enabled)return 6;
 NSData *result=[NSJSONSerialization dataWithJSONObject:@{@"state":@"sent",@"checkedAt":@"2000-01-01T00:00:00Z",@"raw":@"PRIVATE-BODY-DO-NOT-LEAK"} options:0 error:NULL];
 [result writeToFile:[p.settingsRoot stringByAppendingPathComponent:@"wechat-daily-result.json"] atomically:YES];
 NSString *report=[p healthReport];
 if(![report containsString:@"已过时"]||![report containsString:@"通过本机校验"]||[report containsString:@"PRIVATE-BODY"]||[report containsString:p.settingsRoot])return 15;
 NSPasteboard *board=[NSPasteboard pasteboardWithUniqueName];BOOL copied=[p copyHealth:report pasteboard:board]&&[[board stringForType:NSPasteboardTypeString] isEqual:report];[board releaseGlobally];if(!copied)return 16;
 NSMenuItem *healthItem=[p.statusItem.menu itemWithTitle:@"网关自查…"];
 if(!healthItem || ![NSApp sendAction:healthItem.action to:healthItem.target from:healthItem])return 17;
 if(!p.window.attachedSheet || !p.worker.running || p.worker.processIdentifier!=supervised)return 18;
 [p.window endSheet:p.window.attachedSheet returnCode:NSAlertFirstButtonReturn];
 [p.window close];if(!p.worker.running||[p applicationShouldTerminateAfterLastWindowClosed:NSApp])return 7;
 __block BOOL finished=NO;[p stopAsync:^{finished=YES;}];
 NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:5];
 while(!finished&&deadline.timeIntervalSinceNow>0){[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];}
 [p updateStatus];if(!finished||kill(supervised,0)==0||p.worker.running||!p.statusStart.enabled||p.statusStop.enabled)return 5;
 NSString *bad=[p.settingsRoot stringByAppendingPathComponent:@"not-a-dir"];
 [@"bad" writeToFile:bad atomically:YES encoding:NSUTF8StringEncoding error:NULL];
 NSData *malformed=[@"{" dataUsingEncoding:NSUTF8StringEncoding];[malformed writeToFile:p.workerPath atomically:YES];
 [p start:nil];if(p.worker.running||p.wantRunning||!p.configError||!p.state.stringValue.length)return 9;
 // Test a rejected config, a crash/retry state, no automatic duplicate child, and a later stoppable worker.
 NSData *crash=[NSJSONSerialization dataWithJSONObject:@{@"executable":@"/usr/bin/false"} options:0 error:NULL];
 [crash writeToFile:p.workerPath atomically:YES];[p start:nil];[p.worker waitUntilExit];[p refresh:nil];
 if(!p.retryAfter||!p.wantRunning||p.worker||p.start.enabled==NO)return 10;
 [demo writeToFile:p.workerPath atomically:YES];p.retryAfter=[NSDate dateWithTimeIntervalSinceNow:-1];[p refresh:nil];if(!p.worker.running)return 11;
 int child=p.worker.processIdentifier;[p start:nil];if(child!=p.worker.processIdentifier)return 12;
 finished=NO;[p stopAsync:^{finished=YES;}];deadline=[NSDate dateWithTimeIntervalSinceNow:5];while(!finished&&deadline.timeIntervalSinceNow>0)[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
 if(!finished||p.wantRunning||p.worker)return 13;
 puts("PASS: AppKit settings, menu, close-to-background, asynchronous stop, invalid configuration, crash backoff, retry, single worker, explicit stop, read-only diagnostic through menu and isolated copy");return 0;}
 NSApp.delegate=p;[NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];[NSApp run];return 0;
}}
