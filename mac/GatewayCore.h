#import <Foundation/Foundation.h>
NSDictionary *DGReadJSON(NSString *path, NSUInteger limit);
NSString *DGConfigIssue(NSDictionary *config);
NSString *DGDeliverySummary(NSDictionary *result);
NSTimeInterval DGBackoff(NSUInteger failures);
typedef NS_ENUM(NSUInteger, DGConfigStatus) {
    DGConfigStatusMissing, DGConfigStatusInvalid, DGConfigStatusValid, DGConfigStatusUnavailable
};
typedef NS_ENUM(NSUInteger, DGWorkerStatus) {
    DGWorkerStatusStopped, DGWorkerStatusStarting, DGWorkerStatusRunning,
    DGWorkerStatusRetrying, DGWorkerStatusStopping
};
NSString *DGHealthReport(DGConfigStatus configStatus, DGWorkerStatus workerStatus,
                         NSDictionary *result, NSDate *now);
