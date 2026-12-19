#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// A batch holds one eligible comment per commenter, across all owned notes.
@interface XCACandidateQueue : NSObject
@property (nonatomic, copy, readonly) NSString *accountID;
@property (nonatomic, readonly) NSTimeInterval startedAt;
@property (nonatomic, copy, readonly) NSArray<NSDictionary *> *candidates;
- (instancetype)initWithAccountID:(NSString *)accountID startedAt:(NSTimeInterval)startedAt;
- (NSDictionary *)observeFacts:(NSDictionary *)facts;
@end

NS_ASSUME_NONNULL_END
