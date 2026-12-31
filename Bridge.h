#import <Foundation/Foundation.h>
NSDictionary *snapshot(void);
NSString *probe(void);
/// After probe(): 0 not on the bus, 1 on the bus without an answer, 2 answered.
int linkState(void);
/// GET_PORT_STATUS byte of the last probe(), or -1.
int portStatus(void);
int submit(NSString *file, NSString *title, NSDictionary *options);
NSString *action(int job, int code);
NSString *lastError(void);
