#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/*
 * Read-only diagnostics for objects that are already present in the host
 * process.  The probe never performs a KVC lookup, sends an unlisted
 * selector, follows a user, sends a message, or navigates a view controller.
 * `role` is one of the small allow-listed roles implemented by XCAProbe.m.
 */
FOUNDATION_EXPORT NSDictionary *XCAProbeObject(id _Nullable object, NSString *role);

NS_ASSUME_NONNULL_END
