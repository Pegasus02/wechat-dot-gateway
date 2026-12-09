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
 puts("PASS: config schema, bounded regular-file I/O, safe status mapping, bounded retry backoff");return 0;
}}
