#import "../mac/GatewayCore.h"
#import <unistd.h>
#import <sys/stat.h>
#define CHECK(x) do {if(!(x)){fprintf(stderr,"FAIL at line %d\n",__LINE__);return 1;}}while(0)
int main(int argc,const char **argv){@autoreleasepool{
 NSString *dir=[NSString stringWithUTF8String:argv[1]];NSString *f=[dir stringByAppendingPathComponent:@"fixture.json"];
 CHECK(DGConfigIssue(@{@"executable":@"/bin/sleep",@"arguments":@[@"60"]})==nil);
 for(NSDictionary *bad in @[@{},@{@"executable":@"sleep"},@{@"executable":@"/tmp"},@{@"executable":@"/bin/sleep",@"arguments":@[@1]},@{@"executable":@"/bin/sleep",@"working_directory":@"relative"},@{@"executable":@"/bin/sleep",@"unknown":@1},@{@"executable":@"/bin/sleep",@"environment":@{@"bad=key":@"value"}}]) CHECK(DGConfigIssue(bad)!=nil);
 [@"{}" writeToFile:f atomically:YES encoding:NSUTF8StringEncoding error:NULL];CHECK(DGReadJSON(f,2)!=nil);CHECK(DGReadJSON(f,1)==nil);
 NSString *link=[dir stringByAppendingPathComponent:@"link"];symlink(f.fileSystemRepresentation,link.fileSystemRepresentation);CHECK(DGReadJSON(link,100)==nil);
 NSString *fifo=[dir stringByAppendingPathComponent:@"pipe"];mkfifo(fifo.fileSystemRepresentation,0600);CHECK(DGReadJSON(fifo,100)==nil);
 CHECK([DGDeliverySummary(@{@"state":@"timeout"}) containsString:@"超时"]);CHECK([DGDeliverySummary(@{@"state":@"sent"}) containsString:@"不代表已读"]);CHECK([DGDeliverySummary(@{@"state":@"wechat_outcome_unknown"}) containsString:@"勿重复"]);CHECK([DGDeliverySummary(@{@"state":@"arbitrary-private-message"}) isEqual:@"暂无可确认的投递记录"]);
 CHECK([DGDeliverySummary(@{@"state":@"receipt_read_unavailable"}) containsString:@"无法读取"]);
 CHECK([DGDeliverySummary(@{@"state":@"read_unavailable"}) containsString:@"无法读取"]);
 CHECK([DGDeliverySummary(@{@"state":@"submit_outcome_unknown"}) containsString:@"是否已提交未知"]);
 CHECK(DGBackoff(1)==2&&DGBackoff(2)==4&&DGBackoff(5)==32&&DGBackoff(1000)==60);
 NSDate *now=[[NSISO8601DateFormatter new] dateFromString:@"2026-12-09T03:00:00Z"];
 NSString *private=@"https://private.invalid/person?token=PRIVATE-TOKEN";
 NSDictionary *fixture=@{@"state":@"sent",@"checkedAt":@"2026-12-09T02:59:00Z",@"message":@"PRIVATE-BODY",@"url":private,@"id":@"PRIVATE-ACCOUNT"};
 NSString *report=DGHealthReport(DGConfigStatusValid,DGWorkerStatusRunning,fixture,now);
 CHECK([report containsString:@"最近 24 小时"] && [report containsString:@"未联网检测"]);
 CHECK([report containsString:@"正在运行"] && [report containsString:@"通过本机校验"] && [report containsString:@"不代表已读"]);
 for(NSString *secret in @[private,@"PRIVATE-TOKEN",@"PRIVATE-BODY",@"PRIVATE-ACCOUNT",@"2026-12-09T02:59:00Z"])CHECK(![report containsString:secret]);
 CHECK([DGHealthReport(DGConfigStatusValid,DGWorkerStatusRunning,@{@"state":@"sent",@"checkedAt":@"2026-12-08T03:00:00Z"},now) containsString:@"已过时"]);
 CHECK([DGHealthReport(DGConfigStatusValid,DGWorkerStatusRunning,@{@"state":@"sent",@"checkedAt":@"2026-12-09T03:06:00Z"},now) containsString:@"时间未知或异常"]);
 CHECK([DGHealthReport(DGConfigStatusUnavailable,DGWorkerStatusRetrying,@{@"state":@"sent",@"checkedAt":private},now) containsString:@"无法核验"]);
 CHECK([DGHealthReport(DGConfigStatusMissing,DGWorkerStatusStopped,@{@"state":private},now) containsString:@"没有可核验的记录"]);
 CHECK([DGHealthReport(DGConfigStatusInvalid,DGWorkerStatusStopping,@{@"state":@"timeout"},now) containsString:@"等待 Dot 回复超时"]);
 CHECK([DGHealthReport(DGConfigStatusValid,DGWorkerStatusRunning,@{@"state":@"receipt_read_unavailable"},now) containsString:@"无法读取"]);
 CHECK([DGHealthReport(DGConfigStatusValid,DGWorkerStatusRunning,@{@"state":@"wechat_outcome_unknown"},now) containsString:@"勿重复"]);
 puts("PASS: config schema, bounded regular-file I/O, safe status mapping, health, data freshness, redaction, bounded retry backoff");return 0;
}}
