#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// classification is eligible, excluded, or unknown. No raw enum is sufficient.
FOUNDATION_EXPORT NSDictionary *XCAClassifyInteractionV11(id _Nullable raw,
                                                         id _Nullable cellModel,
                                                         NSString *accountID);
FOUNDATION_EXPORT id _Nullable XCAMapInteractionCommentV11(id raw);

NS_ASSUME_NONNULL_END
