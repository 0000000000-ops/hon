#ifndef XCA_NATIVE_CANDIDATE_POLICY_V16_H
#define XCA_NATIVE_CANDIDATE_POLICY_V16_H

#include <stdbool.h>
#include <stddef.h>
#include "XCAWorkflowPolicyV11.h"

static inline bool XCANativeCandidateEligible(bool eligible, bool identityComplete,
    bool selfUser, double timestamp, double runStart, double now) {
    return eligible && identityComplete && !selfUser &&
        XCAWorkflowCommentFresh(timestamp, runStart, now);
}

static inline bool XCANativeCandidateScopeAllowed(bool runCurrent, bool accountCurrent,
    bool foreground, bool knownUser, bool selfUser, size_t candidatesForUser) {
    return runCurrent && accountCurrent && foreground && knownUser && !selfUser &&
        candidatesForUser > 0;
}

/* Later target binding cannot rewrite an earlier observational association. */
static inline bool XCANativeCandidateTargetMatched(bool targetBoundAtCall,
    bool exactBoundTripleInCandidates, bool observedUserMatchesBoundUser) {
    return targetBoundAtCall && exactBoundTripleInCandidates && observedUserMatchesBoundUser;
}

#endif
