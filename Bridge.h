#import <Foundation/Foundation.h>
NSDictionary *snapshot(void);
NSString *probe(void);
int submit(NSString *file, NSString *title, NSDictionary *options);
NSString *action(int job, int code);
NSString *lastError(void);
