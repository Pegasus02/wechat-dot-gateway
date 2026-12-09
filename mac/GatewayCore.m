#import "GatewayCore.h"
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>

// Restrict I/O to a bounded, regular, non-symlink file; diagnostics never display raw worker output.
NSDictionary *DGReadJSON(NSString *path, NSUInteger limit) {
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return nil;
    struct stat st;
    if (fstat(fd, &st) || !S_ISREG(st.st_mode) || st.st_size < 0 || (unsigned long long)st.st_size > limit) { close(fd); return nil; }
    NSMutableData *data = [NSMutableData dataWithLength:limit + 1];
    ssize_t count = 0;
    while ((NSUInteger)count < limit + 1) {
        ssize_t n = read(fd, (char *)data.mutableBytes + count, limit + 1 - count);
        if (n == 0) break;
        if (n < 0) { if (errno == EINTR) continue; close(fd); return nil; }
        count += n;
    }
    close(fd);
    if ((NSUInteger)count > limit) return nil;
    data.length = count;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    return [obj isKindOfClass:NSDictionary.class] ? obj : nil;
}
static BOOL word(id value) {
    return [value isKindOfClass:NSString.class] && [value length] <= 8192 &&
           [value rangeOfString:[NSString stringWithFormat:@"%C", (unichar)0]].location == NSNotFound;
}
NSString *DGConfigIssue(NSDictionary *c) {
    if (!c) return @"配置不是有效的 JSON 对象，或超过 64 KiB。";
    NSSet *keys = [NSSet setWithArray:@[@"executable",@"arguments",@"working_directory",@"environment"]];
    for (id k in c) if (![keys containsObject:k]) return @"配置含未识别的字段。请对照示例。";
    NSString *exe=c[@"executable"];
    if (!word(exe) || !exe.isAbsolutePath) return @"executable 必须是可执行文件的绝对路径。";
    BOOL dir=NO;
    if (![NSFileManager.defaultManager fileExistsAtPath:exe isDirectory:&dir] || dir || ![NSFileManager.defaultManager isExecutableFileAtPath:exe]) return @"找不到可执行程序，或文件不可执行。";
    id args=c[@"arguments"] ?: @[];
    if (![args isKindOfClass:NSArray.class] || [args count]>128) return @"arguments 必须是最多 128 项的字符串数组。";
    for (id arg in args) if (!word(arg)) return @"arguments 中有无效的参数。";
    id wd=c[@"working_directory"];
    if (wd && (!word(wd) || ![wd isAbsolutePath] || ![NSFileManager.defaultManager fileExistsAtPath:wd isDirectory:&dir] || !dir)) return @"working_directory 必须指向存在的绝对目录。";
    id env=c[@"environment"] ?: @{};
    if (![env isKindOfClass:NSDictionary.class] || [env count]>128) return @"environment 必须是字符串键值对象。";
    for(id k in env) if (!word(k) || ![k length] || [k containsString:@"="] || !word(env[k])) return @"environment 包含不支持的键或值。";
    return nil;
}
NSTimeInterval DGBackoff(NSUInteger n) { return MIN(60, 2 * (1 << MIN(n ? n - 1 : 0, 5))); }
static NSString *deliveryState(NSDictionary *result) {
    id key=result[@"state"];
    NSDictionary *states=@{@"sent":@"已交给微信（不代表已读）",@"timeout":@"等待 Dot 回复超时",@"auth_needed":@"需要重新登录",@"unconfirmed":@"处理结果未确认",@"waiting_connection":@"等待恢复连接",@"wechat_outcome_unknown":@"微信投递结果未知，请勿重复发送",@"receipt_read_unavailable":@"暂时无法读取 Dot 回复，请先在 ChatGPT 核对",@"read_unavailable":@"暂时无法读取 Dot 回复，请先在 ChatGPT 核对",@"submit_outcome_unknown":@"Dot 请求是否已提交未知，请勿重复发送",@"rate_limited":@"服务限流，未重复提交",@"media_invalid":@"附件格式未通过校验",@"media_rejected":@"附件不能转发",@"media_upload_failed":@"附件未上传"};
    return [key isKindOfClass:NSString.class] ? states[key] : nil;
}
static NSDate *deliveryDate(NSDictionary *result) {
    id stamp=result[@"checkedAt"];
    if (![stamp isKindOfClass:NSString.class] || [stamp length] > 64) return nil;
    NSISO8601DateFormatter *f=[NSISO8601DateFormatter new];
    f.formatOptions=NSISO8601DateFormatWithInternetDateTime|NSISO8601DateFormatWithFractionalSeconds;
    NSDate *date=[f dateFromString:stamp];
    if (!date) { f.formatOptions=NSISO8601DateFormatWithInternetDateTime; date=[f dateFromString:stamp]; }
    return date;
}
NSString *DGDeliverySummary(NSDictionary *result) {
    NSString *state=deliveryState(result);
    if (!state) return @"暂无可确认的投递记录";
    NSDate *date=deliveryDate(result);
    NSString *when=date ? [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle] : @"时间未知";
    return [NSString stringWithFormat:@"%@ · %@",state,when];
}
NSString *DGHealthReport(DGConfigStatus configStatus, DGWorkerStatus workerStatus,
                         NSDictionary *result, NSDate *now) {
    NSString *config=@"未知，无法核验";
    switch (configStatus) {
        case DGConfigStatusMissing: config=@"未配置 · 请导入本机配置"; break;
        case DGConfigStatusInvalid: config=@"配置无效 · 请重新检查"; break;
        case DGConfigStatusValid: config=@"通过本机校验（未验证登录）"; break;
        case DGConfigStatusUnavailable: break;
    }
    NSString *worker=@"未知";
    switch (workerStatus) {
        case DGWorkerStatusStopped: worker=@"当前面板未运行网关进程"; break;
        case DGWorkerStatusStarting: worker=@"启动中"; break;
        case DGWorkerStatusRunning: worker=@"正在运行（仅确认本机进程）"; break;
        case DGWorkerStatusRetrying: worker=@"异常退出或未能启动，等待后台重试"; break;
        case DGWorkerStatusStopping: worker=@"正在停止"; break;
    }
    NSString *last=@"未知 · 没有可核验的记录";
    NSString *state=deliveryState(result);
    if (state) {
        NSDate *date=deliveryDate(result);
        NSTimeInterval age=(date && now) ? [now timeIntervalSinceDate:date] : -INFINITY;
        NSString *freshness=age < -300 ? @"时间未知或异常，不能判断新旧" :
                              age >= 86400 ? @"已过时（至少 24 小时前）" :
                              @"最近 24 小时";
        last=[NSString stringWithFormat:@"%@ · %@",state,freshness];
    }
    return [NSString stringWithFormat:@"微信 Dot 网关 · 本机自查\n配置：%@\n网关进程：%@\n上一条投递：%@\n当前微信连通性：未知（未联网检测）",config,worker,last];
}
