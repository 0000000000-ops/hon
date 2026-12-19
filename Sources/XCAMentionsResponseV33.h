#ifndef XCA_MENTIONS_RESPONSE_V33_H
#define XCA_MENTIONS_RESPONSE_V33_H

typedef enum {
    XCAM27ResponseRejected = 0,
    XCAM27ExplicitServerSuccess = 1,
    XCAM27NativeDecodedMessages = 2
} XCAM27ResponseAcceptance;

static inline XCAM27ResponseAcceptance XCAM27AcceptResponse(int messagesArray, int schemaConflict,
        int headersPresent, int explicitFailure, int explicitSuccess,
        int nativeScopeVerified, int httpRouteVerified, int http200, int errorPresent) {
    if (!messagesArray || schemaConflict || explicitFailure || errorPresent ||
        (!nativeScopeVerified && !httpRouteVerified) || (httpRouteVerified && !http200))
        return XCAM27ResponseRejected;
    if (explicitSuccess) return XCAM27ExplicitServerSuccess;
    return !headersPresent && nativeScopeVerified ? XCAM27NativeDecodedMessages : XCAM27ResponseRejected;
}

static inline int XCAM27NoOverlapCoverageUnknown(int distinctResponse, int baselineResponse,
        unsigned long currentRows, unsigned long previousRows, unsigned long overlapRows) {
    return distinctResponse && !baselineResponse && currentRows > 0 && previousRows > 0 && overlapRows == 0;
}
static inline int XCAM27WindowFilled(unsigned long sourceRows, unsigned long requestedSize) {
    return requestedSize >= 1 && requestedSize <= 50 && sourceRows >= requestedSize;
}

#ifdef __OBJC__
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>

static inline BOOL XCAM27FiniteNumber(id value) {
    return [value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]);
}
static inline BOOL XCAM27CodeZero(id value) {
    return XCAM27FiniteNumber(value) &&
        CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() && [value doubleValue] == 0;
}

static inline NSArray *XCAMentionsMessagesV33(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *root = value;
    NSDictionary *data = [root[@"data"] isKindOfClass:NSDictionary.class] ? root[@"data"] : @{};
    id rootMessages = root[@"messages"], nestedMessages = data[@"messages"];
    BOOL rootArray = [rootMessages isKindOfClass:NSArray.class];
    BOOL nestedArray = [nestedMessages isKindOfClass:NSArray.class];
    if ((rootMessages && !rootArray) || (nestedMessages && !nestedArray) ||
        (rootArray && nestedArray && ![rootMessages isEqual:nestedMessages])) return nil;
    return nestedArray ? nestedMessages : (rootArray ? rootMessages : nil);
}

/* Host-decoded messages are evidence of a native result, not HTTP/server success. */
static inline NSDictionary *XCAMentionsDescribeResponseV33(id value) {
    NSDictionary *root = [value isKindOfClass:NSDictionary.class] ? value : @{};
    NSDictionary *data = [root[@"data"] isKindOfClass:NSDictionary.class] ? root[@"data"] : @{};
    id rootMessages = root[@"messages"], nestedMessages = data[@"messages"];
    BOOL rootArray = [rootMessages isKindOfClass:NSArray.class];
    BOOL nestedArray = [nestedMessages isKindOfClass:NSArray.class];
    BOOL conflict = (rootMessages && !rootArray) || (nestedMessages && !nestedArray) ||
        (rootArray && nestedArray && ![rootMessages isEqual:nestedMessages]);
    NSArray *messages = XCAMentionsMessagesV33(value);
    BOOL successPresent = root[@"success"] != nil || data[@"success"] != nil;
    BOOL codePresent = root[@"code"] != nil || data[@"code"] != nil;
    BOOL explicitSuccess = NO, explicitFailure = NO;
    for (NSDictionary *container in @[root, data]) {
        id success = container[@"success"], code = container[@"code"];
        if (success) {
            BOOL valid = XCAM27FiniteNumber(success) && [success boolValue];
            explicitSuccess |= valid; explicitFailure |= !valid;
        }
        if (code) {
            BOOL valid = XCAM27CodeZero(code);
            explicitSuccess |= valid; explicitFailure |= !valid;
        }
    }
    NSString *shape = conflict ? @"conflicting_or_malformed_messages" :
        (rootArray && nestedArray ? @"matching_root_and_data_messages" :
         (nestedArray ? @"data_messages" : (rootArray ? @"root_messages" : @"messages_missing")));
    return @{@"dictionaryReturned":@([value isKindOfClass:NSDictionary.class]),
        @"responseShape":shape, @"messagesArrayPresent":@(messages != nil),
        @"rootMessagesArrayPresent":@(rootArray), @"nestedMessagesArrayPresent":@(nestedArray),
        @"schemaConflict":@(conflict), @"retainedMessageCount":@(messages.count),
        @"successFieldPresent":@(successPresent), @"codeFieldPresent":@(codePresent),
        @"explicitServerSuccessObserved":@(explicitSuccess && !explicitFailure),
        @"explicitFailureObserved":@(explicitFailure),
        @"decodedMessagesOnly":@(messages != nil && !successPresent && !codePresent),
        @"HTTPStatusObserved":@NO, @"rawValueExported":@NO};
}
#endif
#endif
