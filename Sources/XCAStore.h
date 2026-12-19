#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
extern NSString * const XCAStoreDidChangeNotification;

@interface XCAStore : NSObject
+ (instancetype)shared;
@property(nonatomic,readonly) BOOL autoAnalysisEnabled;
@property(nonatomic,readonly,copy) NSArray<NSString *> *templates;
@property(nonatomic,readonly,copy) NSArray<NSDictionary *> *comments;
@property(nonatomic,readonly,copy) NSArray<NSDictionary *> *events;
- (void)setAutoAnalysisEnabled:(BOOL)enabled;
- (BOOL)saveTemplates:(NSArray<NSString *> *)templates error:(NSError **)error;
- (nullable NSString *)randomTemplate;
- (void)appendEvent:(NSString *)kind detail:(NSDictionary *)detail;
// Only verified comments on the current account's note enter the reply list.
- (BOOL)recordComment:(NSDictionary *)comment currentAccountID:(NSString *)accountID;
- (void)markCommentID:(NSString *)commentID status:(NSString *)status;
- (nullable NSURL *)exportArchiveWithError:(NSError **)error;
- (BOOL)importArchiveAtURL:(NSURL *)url error:(NSError **)error;
- (void)clearEvents;
@end
NS_ASSUME_NONNULL_END
