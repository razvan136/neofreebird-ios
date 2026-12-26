#import "BHTLinkPrivacy.h"

BOOL IsWebURL(NSURL* url) {
    NSString* scheme = url.scheme.lowercaseString;
    return [scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"];
}

BOOL IsTrackingParameter(NSString* name, NSString* host) {
    static NSSet<NSString*>* names;
    static NSSet<NSString*>* shareIDHosts;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        names = [NSSet setWithArray:@[
            @"fbclid", @"gclid", @"gclsrc", @"dclid", @"gbraid", @"wbraid", @"msclkid",
            @"twclid", @"ttclid", @"li_fat_id", @"igshid", @"igsh", @"mc_cid", @"mc_eid",
            @"_hsenc", @"_hsmi", @"mkt_tok", @"yclid", @"ref_src"
        ]];
        // si is a per-share tracking ID on these hosts but can mean anything
        // elsewhere.
        shareIDHosts = [NSSet setWithArray:@[
            @"youtube.com", @"m.youtube.com", @"music.youtube.com", @"youtu.be",
            @"open.spotify.com"
        ]];
    });

    NSString* lowercaseName = name.lowercaseString;
    if ([lowercaseName hasPrefix:@"utm_"] || [names containsObject:lowercaseName]) {
        return YES;
    }

    NSString* lowercaseHost = host.lowercaseString;
    if ([lowercaseHost hasPrefix:@"www."]) {
        lowercaseHost = [lowercaseHost substringFromIndex:4];
    }
    return [lowercaseName isEqualToString:@"si"] && [shareIDHosts containsObject:lowercaseHost];
}

NSURL* URLByStrippingTrackingParameters(NSURL* url) {
    if (!IsWebURL(url)) {
        return url;
    }

    NSURLComponents* components = [NSURLComponents componentsWithURL:url
                                             resolvingAgainstBaseURL:NO];
    // The percent-encoded accessors leave the remaining parameters byte-for-byte
    // as they were.
    NSArray<NSURLQueryItem*>* items = components.percentEncodedQueryItems;
    if (items.count == 0) {
        return url;
    }

    NSMutableArray<NSURLQueryItem*>* keptItems = [NSMutableArray arrayWithCapacity:items.count];
    for (NSURLQueryItem* item in items) {
        if (!IsTrackingParameter(item.name.stringByRemovingPercentEncoding ?: item.name,
                                 components.host)) {
            [keptItems addObject:item];
        }
    }
    if (keptItems.count == items.count) {
        return url;
    }

    components.percentEncodedQueryItems = keptItems.count > 0 ? keptItems : nil;
    return components.URL ?: url;
}
