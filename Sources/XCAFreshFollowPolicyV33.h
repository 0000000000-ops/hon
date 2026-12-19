#ifndef XCA_FRESH_FOLLOW_POLICY_V33_H
#define XCA_FRESH_FOLLOW_POLICY_V33_H

#include <string.h>
#include "XCAFollowRelationshipPolicyV46.h"

typedef enum {
    XCAFreshFollowUnknownV33 = 0,
    XCAFreshFollowNoneV33 = 1,
    XCAFreshFollowFollowsV33 = 2,
    XCAFreshFollowConflictV33 = 3
} XCAFreshFollowValueV33;

static inline XCAFreshFollowValueV33 XCAFreshFollowCandidateV33(
        const char *expected, const char *returned, const char *state,
        int identityConflict, int stateConflict) {
    if (!expected || !*expected || !returned || !*returned || !state ||
        identityConflict || stateConflict || strcmp(expected, returned))
        return XCAFreshFollowUnknownV33;
    if (XCAFollowRelationNeedsFollowV46(state)) return XCAFreshFollowNoneV33;
    if (XCAFollowRelationAlreadyFollowingV46(state)) return XCAFreshFollowFollowsV33;
    return XCAFreshFollowUnknownV33;
}

static inline XCAFreshFollowValueV33 XCAFreshFollowMergeV33(
        XCAFreshFollowValueV33 previous, XCAFreshFollowValueV33 incoming) {
    if (previous == XCAFreshFollowConflictV33 || incoming == XCAFreshFollowConflictV33)
        return XCAFreshFollowConflictV33;
    if (incoming == XCAFreshFollowUnknownV33) return previous;
    if (previous == XCAFreshFollowUnknownV33 || previous == incoming) return incoming;
    return XCAFreshFollowConflictV33;
}

static inline int XCAFreshFollowMayResolveV33(int sameContext, int signalCompleted,
        int errorPresent, XCAFreshFollowValueV33 value) {
    return sameContext && signalCompleted && !errorPresent &&
        (value == XCAFreshFollowNoneV33 || value == XCAFreshFollowFollowsV33);
}

#endif
