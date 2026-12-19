#import "XCACandidateQueue.h"
#import "XCACandidatePolicyV13.h"

static NSString *XCAQueueIdentity(id value) {
    if (![value isKindOfClass:NSString.class] || [(NSString *)value length] > 192) return @"";
    NSString *identity = value;
    if ([identity rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) return @"";
    if ([identity rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return @"";
    return identity;
}

static BOOL XCAQueueBool(id value) {
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

static XCACandidateFacts XCAQueuePolicyFacts(NSDictionary *facts) {
    NSString *accountID = XCAQueueIdentity(facts[@"accountID"]);
    NSString *userID = XCAQueueIdentity(facts[@"userID"]);
    NSString *commentID = XCAQueueIdentity(facts[@"commentID"]);
    NSString *noteID = XCAQueueIdentity(facts[@"noteID"]);
    id timestamp = facts[@"timestamp"];
    return (XCACandidateFacts){
        accountID.UTF8String, userID.UTF8String, commentID.UTF8String, noteID.UTF8String,
        [timestamp isKindOfClass:NSNumber.class] ? [timestamp doubleValue] : 0,
        XCAQueueBool(facts[@"timestampAvailable"]),
        XCAQueueBool(facts[@"eligible"]) && [facts[@"classification"] isEqual:@"eligible"],
        XCAQueueBool(facts[@"ownershipVerified"]),
        XCAQueueBool(facts[@"firstLevelVerified"]),
        XCAQueueBool(facts[@"referencePresent"]) || XCAQueueBool(facts[@"renderedReferencePresent"])
    };
}

@interface XCACandidateQueue ()
@property (nonatomic, copy, readwrite) NSString *accountID;
@property (nonatomic, readwrite) NSTimeInterval startedAt;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *byUser;
@end

@implementation XCACandidateQueue

- (instancetype)initWithAccountID:(NSString *)accountID startedAt:(NSTimeInterval)startedAt {
    self = [super init];
    if (self) {
        _accountID = [XCAQueueIdentity(accountID) copy];
        // Native interaction timestamps have second precision.
        _startedAt = floor(startedAt);
        _byUser = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSDictionary *)observeFacts:(NSDictionary *)facts {
    @synchronized (self) {
        NSDictionary *incomingFacts = [facts isKindOfClass:NSDictionary.class] ? [facts copy] : @{};
        NSString *userID = XCAQueueIdentity(incomingFacts[@"userID"]);
        NSDictionary *existingFacts = self.byUser[userID];
        XCACandidateFacts incoming = XCAQueuePolicyFacts(incomingFacts);
        XCACandidateFacts existing = XCAQueuePolicyFacts(existingFacts ?: @{});
        XCACandidateDecision decision = XCACandidateDecide(&incoming, existingFacts ? &existing : NULL,
                                                          self.accountID.UTF8String, self.startedAt,
                                                          NSDate.date.timeIntervalSince1970);
        decision = XCACandidateApplyCapacity(decision, self.byUser.count);
        if (decision.disposition == XCACandidateAccepted || decision.disposition == XCACandidateReplaced) {
            self.byUser[userID] = incomingFacts;
        }
        return @{
            @"disposition": [NSString stringWithUTF8String:XCACandidateDispositionName(decision.disposition)],
            @"reason": [NSString stringWithUTF8String:XCACandidateReasonName(decision.reason)],
            @"accountID": self.accountID,
            @"userID": userID,
            @"commentID": XCAQueueIdentity(incomingFacts[@"commentID"]),
            @"noteID": XCAQueueIdentity(incomingFacts[@"noteID"]),
            @"candidateCount": @(self.byUser.count),
            @"candidateCapacity": @(XCA_CANDIDATE_MAX_DISTINCT_USERS),
            @"startedAt": @(self.startedAt)
        };
    }
}

- (NSArray<NSDictionary *> *)candidates {
    @synchronized (self) {
        return [self.byUser.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *left, NSDictionary *right) {
            XCACandidateFacts lhs = XCAQueuePolicyFacts(left);
            XCACandidateFacts rhs = XCAQueuePolicyFacts(right);
            int comparison = XCACandidateCompare(&lhs, &rhs);
            return comparison > 0 ? NSOrderedAscending : comparison < 0 ? NSOrderedDescending : NSOrderedSame;
        }];
    }
}

@end
