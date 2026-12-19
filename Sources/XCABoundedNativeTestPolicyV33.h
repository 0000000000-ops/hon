#ifndef XCA_BOUNDED_NATIVE_TEST_POLICY_V33_H
#define XCA_BOUNDED_NATIVE_TEST_POLICY_V33_H

#include <math.h>
#include <stddef.h>
#include <string.h>

/* Arrival dispatch is deliberately uncapped.  The inbox owns persistence and
 * the queue serializes only jobs for the same target user. */
static inline int XCAV35NativeDispatchAllowed(int enabled, int contextCurrent,
        int durableReceipt, int sameUserActive) {
    return enabled && contextCurrent && durableReceipt && !sameUserActive;
}
static inline int XCAV35NativeMayReofferUnpersistedIntent(int queuedIntentPersisted,
        int started, int mutationOrTerminalRecorded, int malformedJournal) {
    return !queuedIntentPersisted && !started && !mutationOrTerminalRecorded && !malformedJournal;
}
static inline int XCAV35NativeReadRetryAllowed(int enabled, int contextCurrent,
        int queuedIntentPersisted, int mutationInvoked) {
    return enabled && contextCurrent && queuedIntentPersisted && !mutationInvoked;
}
static inline double XCAV35NativeReadRetryDelay(size_t failureCount) {
    if (!failureCount) return 0.0;
    return failureCount >= 5 ? 30.0 : (double)(1u << failureCount);
}
static inline int XCAV33NativeFreshCandidate(double timestamp, double cutoff, double now,
        int committed, int eligible, int ownRoot, int sameAccount, int sameEpoch, int identityComplete) {
    return committed && eligible && ownRoot && sameAccount && sameEpoch && identityComplete &&
        isfinite(timestamp) && isfinite(cutoff) && isfinite(now) && cutoff > 0 &&
        timestamp > cutoff && timestamp <= now + 30.0;
}
static inline int XCAV33NativeMayRestore(const char *phase, int sameAccount, int sameEpoch,
        int sameCutoff, int rawRowIdentityValidated) {
    return phase && strcmp(phase, "queued") == 0 && sameAccount && sameEpoch && sameCutoff && rawRowIdentityValidated;
}
static inline int XCAV33NativeFollowReadPermitsMutation(const char *state, int errorPresent,
        int targetMatched, int contextCurrent) {
    return !errorPresent && targetMatched && contextCurrent && state && strcmp(state, "none") == 0;
}

#endif
