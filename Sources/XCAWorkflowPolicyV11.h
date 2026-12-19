#ifndef XCA_WORKFLOW_POLICY_V11_H
#define XCA_WORKFLOW_POLICY_V11_H

#include <stdbool.h>
#include <stdint.h>
#include <math.h>

static inline bool XCAWorkflowArrivalFresh(double capturedAt, double startedAt, double now) {
    return isfinite(capturedAt) && isfinite(startedAt) && isfinite(now) &&
           startedAt > 0 && capturedAt >= startedAt && capturedAt <= now + 300.0;
}

static inline bool XCAWorkflowCommentFresh(double commentAt, double startedAt, double now) {
    /* Native rows use whole seconds. The push capture still must pass the
     * fractional start boundary, so a new push in that second is retained. */
    return isfinite(commentAt) && isfinite(startedAt) && isfinite(now) &&
           startedAt > 0 && commentAt >= floor(startedAt) && commentAt <= now + 300.0;
}

static inline uint64_t XCAWorkflowNextGeneration(uint64_t current) {
    return current == UINT64_MAX ? current : current + 1;
}

static inline bool XCAWorkflowHasPendingGeneration(uint64_t current, uint64_t processed) {
    return current > processed;
}

static inline uint64_t XCAWorkflowCommitGeneration(uint64_t processed, uint64_t loaded, uint64_t current) {
    /* Only acknowledge the generation captured before opening the list.
     * Arrivals during reading/sending survive for the next list load. */
    uint64_t acknowledged = loaded <= current ? loaded : current;
    return acknowledged > processed ? acknowledged : processed;
}

static inline bool XCAWorkflowCallbackCurrent(uint64_t callbackEpoch, uint64_t activeEpoch, bool enabled) {
    return enabled && callbackEpoch == activeEpoch;
}

#endif
