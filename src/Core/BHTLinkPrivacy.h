#import <Foundation/Foundation.h>

BOOL IsWebURL(NSURL* url);
BOOL IsTrackingParameter(NSString* name, NSString* host);
NSURL* URLByStrippingTrackingParameters(NSURL* url);
