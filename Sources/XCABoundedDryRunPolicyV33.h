#ifndef XCA_BOUNDED_DRY_RUN_POLICY_V33_H
#define XCA_BOUNDED_DRY_RUN_POLICY_V33_H

#include <math.h>
#include <stddef.h>

typedef enum {
    XCAV33DryRunQueued = 0,
    XCAV33DryRunFollow = 1,
    XCAV33DryRunChat = 2,
    XCAV33DryRunCard = 3,
    XCAV33DryRunText = 4,
    XCAV33DryRunCompleted = 5,
    XCAV33DryRunFailed = 6
} XCAV33DryRunStage;

static inline int XCAV33DryRunLimitValid(double limit, int isBoolean) {
    return !isBoolean && isfinite(limit) && floor(limit) == limit && limit >= 1 && limit <= 20;
}

static inline size_t XCAV33DryRunAvailableSlots(size_t active, size_t limit, int enabled) {
    return enabled && limit >= 1 && limit <= 20 && active < limit ? limit - active : 0;
}

static inline XCAV33DryRunStage XCAV33DryRunNextStage(XCAV33DryRunStage stage,
                                                    int simulatedFailure) {
    if (stage >= XCAV33DryRunFollow && stage <= XCAV33DryRunText && simulatedFailure)
        return XCAV33DryRunFailed;
    if (stage >= XCAV33DryRunQueued && stage <= XCAV33DryRunText)
        return (XCAV33DryRunStage)(stage + 1);
    return stage;
}

static inline int XCAV33DryRunCandidateAllowed(int enabled, int accountMatched,
        int epochMatched, int pendingAnalysis, int eligibleAfterCutoff,
        int completeIdentity, int ownRoot, int selfComment, int previouslyInvoked) {
    return enabled && accountMatched && epochMatched && pendingAnalysis &&
        eligibleAfterCutoff && completeIdentity && ownRoot && !selfComment && !previouslyInvoked;
}

#endif
