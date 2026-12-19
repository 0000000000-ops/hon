#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Passive note context observer. It does not request note data, subscribe to
/// signals, or construct/send a card.
@interface XCANoteResolver : NSObject
+ (instancetype)shared;
- (void)installPassiveHooks;
- (void)observeObject:(id)object role:(NSString *)role;
- (nullable id)cachedOwnNoteForID:(NSString *)noteID accountID:(NSString *)accountID;
- (NSDictionary *)diagnosticsForNoteID:(NSString *)noteID accountID:(NSString *)accountID;
- (void)reset;
@end

NS_ASSUME_NONNULL_END
