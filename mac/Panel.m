#import <Cocoa/Cocoa.h>
#import <sys/stat.h>
#import <unistd.h>
#import <signal.h>
#import <fcntl.h>
#import <sys/file.h>
static NSString *root(void){return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/WeChatGatewayPanel"];}
static NSDictionary *readJSON(NSString *p){NSData *d=[NSData dataWithContentsOfFile:p]; if(!d)return @{};id o=[NSJSONSerialization JSONObjectWithData:d options:0 error:nil];return [o isKindOfClass:NSDictionary.class]?o:@{};}
@interface Panel:NSObject<NSApplicationDelegate,NSWindowDelegate>
@property(strong) NSWindow *window;
@property(strong) NSTextField *state,*recent,*note;
@property(strong) NSButton *start,*stop,*progress;
@property(strong) NSPopUpButton *style;
@property(strong) NSTimer *timer;
@property(strong) NSStatusItem *statusItem;
@property(strong) NSMenuItem *statusState,*statusStart,*statusStop;

@property(copy) NSString *settingsRoot;
@property BOOL busy,testing,wantRunning,userStopped;
@property int lockFD;
@property(strong) NSTask *worker;
@property(strong) NSDate *retryAfter;
@property NSUInteger launchFailures;

@end
@implementation Panel
-(NSTextField*)text:(NSString*)s x:(int)x y:(int)y w:(int)w h:(int)h size:(int)f bold:(BOOL)b{NSTextField *v=[NSTextField wrappingLabelWithString:s];v.frame=NSMakeRect(x,y,w,h);v.font=b?[NSFont boldSystemFontOfSize:f]:[NSFont systemFontOfSize:f];[self.window.contentView addSubview:v];return v;}
-(NSButton*)button:(NSString*)s x:(int)x y:(int)y w:(int)w action:(SEL)a {NSButton *v=[NSButton buttonWithTitle:s target:self action:a];v.frame=NSMakeRect(x,y,w,32);[self.window.contentView addSubview:v];return v;}
-(void)show:(id)sender{[NSApp activateIgnoringOtherApps:YES];[self.window makeKeyAndOrderFront:nil];}
-(BOOL)applicationShouldHandleReopen:(NSApplication*)app hasVisibleWindows:(BOOL)has{[self show:nil];return YES;}
-(BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication*)sender{return NO;}
-(void)applicationDidFinishLaunching:(NSNotification*)n{[self build];[self setupStatus];self.busy=YES;self.start.enabled=self.stop.enabled=NO;self.state.stringValue=@"正在启动…";[self updateStatus];[self show:nil];dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{self.busy=NO;[self start:nil];[self refresh:nil];});self.timer=[NSTimer scheduledTimerWithTimeInterval:5 target:self selector:@selector(refresh:) userInfo:nil repeats:YES];}
-(NSMenuItem*)actionItem:(NSString*)title action:(SEL)action menu:(NSMenu*)menu {
 NSMenuItem *i=[menu addItemWithTitle:title action:action keyEquivalent:@""];i.target=self;return i;
}
-(void)setupStatus{
 self.statusItem=[[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
 NSMenu *menu=[NSMenu new];menu.autoenablesItems=NO;
 self.statusState=[menu addItemWithTitle:@"网关启动中" action:nil keyEquivalent:@""];self.statusState.enabled=NO;
 [self actionItem:@"打开网关面板" action:@selector(show:) menu:menu];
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
 self.statusState.title=self.busy?@"网关启动中":(on?@"网关在线":(self.wantRunning?@"网关离线，等待重试":@"网关已停止"));
 self.statusStart.enabled=!self.busy&&!on;
 self.statusStop.enabled=!self.busy&&(on||self.wantRunning);
 NSString *symbol=on?@"bubble.left.and.bubble.right.fill":@"bubble.left.and.bubble.right";
 NSImage *img=[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:@"微信 Dot 网关"];
 img.template=YES;
 self.statusItem.button.image=img;
 self.statusItem.button.title=img?@"":@"网关";
 self.statusItem.button.toolTip=[@"微信 Dot 网关 · " stringByAppendingString:self.statusState.title];
 self.statusItem.button.accessibilityLabel=self.statusItem.button.toolTip;
}
-(void)build{
 NSMenu *m=[NSMenu new]; NSMenuItem *app=[NSMenuItem new];[m addItem:app];NSMenu *sub=[NSMenu new];[sub addItemWithTitle:@"退出并停止网关" action:@selector(terminate:) keyEquivalent:@"q"];app.submenu=sub;NSApp.mainMenu=m;
 self.window=[[NSWindow alloc]initWithContentRect:NSMakeRect(0,0,560,408) styleMask:(NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable) backing:NSBackingStoreBuffered defer:NO];self.window.title=@"微信 Dot 网关";self.window.releasedWhenClosed=NO;self.window.delegate=self;[self.window center];
 [self text:@"微信直连" x:26 y:346 w:480 h:40 size:29 bold:YES];
 self.state=[self text:@"正在读取网关状态…" x:28 y:312 w:496 h:24 size:16 bold:YES];
 self.recent=[self text:@"" x:28 y:281 w:505 h:28 size:13 bold:NO];
 self.start=[self button:@"启动网关" x:24 y:244 w:106 action:@selector(start:)];self.stop=[self button:@"停止网关…" x:134 y:244 w:113 action:@selector(stop:)];
 [self button:@"刷新" x:445 y:244 w:84 action:@selector(refresh:)];
 NSBox *line=[NSBox new];line.boxType=NSBoxSeparator;line.frame=NSMakeRect(28,226,504,1);[self.window.contentView addSubview:line];
 [self text:@"微信回复设置" x:28 y:186 w:250 h:28 size:18 bold:YES];
 [self text:@"回复风格" x:28 y:143 w:116 h:23 size:14 bold:NO];
 self.style=[[NSPopUpButton alloc]initWithFrame:NSMakeRect(143,140,147,30) pullsDown:NO];[self.style addItemsWithTitles:@[@"默认",@"精简",@"详细"]];self.style.target=self;self.style.action=@selector(save:);[self.window.contentView addSubview:self.style];
 self.progress=[NSButton checkboxWithTitle:@"长任务先发一条等待提示" target:self action:@selector(save:)];self.progress.frame=NSMakeRect(27,101,358,27);[self.window.contentView addSubview:self.progress];
 self.note=[self text:@"设置自动保存，从下一条微信生效。" x:28 y:67 w:508 h:28 size:12 bold:NO];self.note.textColor=NSColor.secondaryLabelColor;
 NSTextField *foot=[self text:@"关窗口仍保持连接，可从菜单栏打开面板。退出 App 或选择「停止网关」才断开。" x:28 y:14 w:508 h:40 size:12 bold:NO];foot.textColor=NSColor.secondaryLabelColor;
 [self loadSettings];
}
-(NSString*)settingsPath{return [self.settingsRoot stringByAppendingPathComponent:@"panel-settings.json"];}
-(NSArray*)styles{return @[@"normal",@"concise",@"detailed"];}
-(void)loadSettings{NSDictionary *d=readJSON([self settingsPath]);NSUInteger i=[[self styles] indexOfObject:d[@"reply_style"]?:@"normal"];[self.style selectItemAtIndex:i==NSNotFound?0:i];id b=d[@"progress_notice"];self.progress.state=([b isKindOfClass:NSNumber.class]?![b boolValue]:NO)?NSControlStateValueOff:NSControlStateValueOn;}
-(void)save:(id)sender{
 NSMutableDictionary *d=[readJSON([self settingsPath]) mutableCopy];d[@"reply_style"]=[self styles][self.style.indexOfSelectedItem];d[@"progress_notice"]=@(self.progress.state==NSControlStateValueOn);
 NSData *bytes=[NSJSONSerialization dataWithJSONObject:d options:0 error:nil];
 if(bytes && [bytes writeToFile:[self settingsPath] options:NSDataWritingAtomic error:nil]){chmod(self.settingsPath.fileSystemRepresentation,0600);self.note.stringValue=@"已保存，从下一条微信生效。";}else{self.note.stringValue=@"保存失败，已恢复上次设置。";[self loadSettings];}
}
-(void)refresh:(id)sender{
 if(self.busy||self.testing)return;
 BOOL on=self.worker.isRunning;
 if(!on && self.wantRunning && self.worker){self.worker=nil;self.launchFailures++;self.retryAfter=[NSDate dateWithTimeIntervalSinceNow:MIN(60.0,5.0*self.launchFailures)];self.note.stringValue=@"网关进程已退出，窗口打开期间将自动重试。";}
 if(!on && self.wantRunning && self.retryAfter && [self.retryAfter timeIntervalSinceNow]<=0){[self spawnConfigured];on=self.worker.isRunning;}
 self.start.enabled=!on;self.stop.enabled=on||self.wantRunning;self.state.stringValue=on?@"●  网关进程运行中":(self.wantRunning?@"○  网关离线，等待重试":@"○  网关已停止");self.state.textColor=on?NSColor.systemGreenColor:NSColor.secondaryLabelColor;
 NSDictionary *d=readJSON([self.settingsRoot stringByAppendingPathComponent:@"wechat-daily-result.json"]);NSString *s=d[@"state"];NSDictionary *statuses=@{@"sent":@"微信已接收",@"timeout":@"等待回复超时",@"auth_needed":@"需要重新登录",@"unconfirmed":@"结果未确认",@"waiting_connection":@"等待重新连接",@"wechat_outcome_unknown":@"投递状态未知"};NSString *v=[s isKindOfClass:NSString.class]?statuses[s]:nil;
 NSString *ts=d[@"checkedAt"];NSString *time=@"";if([ts isKindOfClass:NSString.class]){NSISO8601DateFormatter *iso=[NSISO8601DateFormatter new];iso.formatOptions=NSISO8601DateFormatWithInternetDateTime|NSISO8601DateFormatWithFractionalSeconds;NSDate *dt=[iso dateFromString:ts];if(dt)time=[NSDateFormatter localizedStringFromDate:dt dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];}
 NSString *seconds=([s isEqual:@"sent"] && [d[@"seconds"] isKindOfClass:NSNumber.class])?[NSString stringWithFormat:@" · %.1f 秒",[d[@"seconds"] doubleValue]]:@"";
 [self updateStatus];
 self.recent.stringValue=v?[NSString stringWithFormat:@"最近处理：%@%@   %@",v,seconds,time]:@"最近处理：暂无可显示的投递记录";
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
 NSMutableDictionary *env=[NSProcessInfo.processInfo.environment mutableCopy];if(extra)[env addEntriesFromDictionary:extra];env[@"ZICHAO_PANEL_PARENT_PID"]=[NSString stringWithFormat:@"%d",getpid()];t.environment=env;
 NSFileHandle *null=[NSFileHandle fileHandleWithNullDevice];t.standardInput=null;t.standardOutput=null;t.standardError=null;
 if(![t launchAndReturnError:nil])return NO;self.worker=t;return YES;
}
-(void)spawnConfigured{
 self.retryAfter=nil;
 NSString *path=[self.settingsRoot stringByAppendingPathComponent:@"worker.json"];
 NSDictionary *config=readJSON(path);
 NSString *exe=config[@"executable"];NSArray *params=config[@"arguments"]?:@[];
 BOOL expected=[exe isKindOfClass:NSString.class] && [exe isAbsolutePath] && [NSFileManager.defaultManager isExecutableFileAtPath:exe] && [params isKindOfClass:NSArray.class] && params.count<=128;
 if(!expected){self.wantRunning=NO;self.note.stringValue=@"请在 WeChatGatewayPanel 目录的 worker.json 中配置网关程序。";return;}
 NSArray *args=[@[exe] arrayByAddingObjectsFromArray:params];
 if(![self spawnArgs:args cwd:config[@"working_directory"] env:config[@"environment"]]){self.launchFailures++;self.retryAfter=[NSDate dateWithTimeIntervalSinceNow:MIN(60.0,5.0*self.launchFailures)];self.note.stringValue=@"网关启动失败，App 运行期间会重试。";return;}
 self.note.stringValue=@"网关已启动；设置自动保存。";
}
-(void)start:(id)sender{
 if(self.worker.isRunning)return;
 if(self.lockFD<0){
 if(![NSFileManager.defaultManager createDirectoryAtPath:self.settingsRoot withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil]){self.note.stringValue=@"无法创建设置目录。";return;}
 NSString *path=[self.settingsRoot stringByAppendingPathComponent:@"panel-instance.lock"];int fd=open(path.fileSystemRepresentation,O_RDWR|O_CREAT|O_NOFOLLOW|O_CLOEXEC,0600);
 if(fd<0 || flock(fd,LOCK_EX|LOCK_NB)!=0){if(fd>=0)close(fd);self.note.stringValue=@"无法取得运行锁。请检查是否已有其他窗口在管理网关。";return;}self.lockFD=fd;
 }
 self.wantRunning=YES;self.launchFailures=0;self.retryAfter=nil;[self spawnConfigured];[self refresh:nil];
}
-(void)halt{
 self.wantRunning=NO;self.retryAfter=nil;NSTask *t=self.worker;
 if(t && t.running){[t terminate];for(int i=0;i<75 && t.running;i++)usleep(40000);
 if(t.running){kill(t.processIdentifier,SIGKILL);[t waitUntilExit];}}
 self.worker=nil;
}
-(void)stop:(id)sender{
 NSAlert *a=[NSAlert new];a.messageText=@"停止微信网关？";a.informativeText=@"正在处理的微信消息可能中断。可在此窗口再次启动。";[a addButtonWithTitle:@"取消"];[a addButtonWithTitle:@"停止网关"];if([a runModal]==NSAlertSecondButtonReturn){[self halt];[self refresh:nil];self.note.stringValue=@"已断开；点击启动网关即可重新连接。";}
}

-(void)applicationWillTerminate:(NSNotification*)n{[self.timer invalidate];[self halt];if(self.lockFD>=0){close(self.lockFD);self.lockFD=-1;}}

@end
int main(int argc,const char **argv){@autoreleasepool{
 umask(0077);
 [NSApplication sharedApplication];__attribute__((objc_precise_lifetime)) Panel *p=[Panel new];p.lockFD=-1;p.settingsRoot=root();
 if(argc==3 && !strcmp(argv[1],"--self-test")){p.testing=YES;p.settingsRoot=[NSString stringWithUTF8String:argv[2]];[p build];if(p.style.indexOfSelectedItem!=0||p.progress.state!=1)return 2;[p.style selectItemAtIndex:2];p.progress.state=0;[p save:nil];[p.style selectItemAtIndex:0];p.progress.state=1;[p loadSettings];if(p.style.indexOfSelectedItem!=2 || p.progress.state!=0)return 3;NSData *demo=[NSJSONSerialization dataWithJSONObject:@{@"executable":@"/bin/sleep",@"arguments":@[@"60"]} options:0 error:nil];
 if(![demo writeToFile:[p.settingsRoot stringByAppendingPathComponent:@"worker.json"] atomically:YES])return 8;
 [p spawnConfigured];if(!p.worker.running)return 4;pid_t supervised=p.worker.processIdentifier;
 [p setupStatus];if(!p.statusItem.menu||p.statusStart.enabled||!p.statusStop.enabled)return 6;
 [p.window close];if(!p.worker.running||[p applicationShouldTerminateAfterLastWindowClosed:NSApp])return 7;
 [p halt];[p updateStatus];if(kill(supervised,0)==0||p.worker.running||!p.statusStart.enabled||p.statusStop.enabled)return 5;
 puts("AppKit window, isolated settings save/reload, real disposable child start/stop: OK");return 0;}
 NSApp.delegate=p;[NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];[NSApp run];return 0;
}}
