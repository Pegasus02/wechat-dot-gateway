#import <Foundation/Foundation.h>
NSDictionary *DGReadJSON(NSString *path, NSUInteger limit);
NSString *DGConfigIssue(NSDictionary *config);
NSString *DGDeliverySummary(NSDictionary *result);
NSTimeInterval DGBackoff(NSUInteger failures);
