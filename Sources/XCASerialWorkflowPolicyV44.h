#ifndef XCA_SERIAL_WORKFLOW_POLICY_V44_H
#define XCA_SERIAL_WORKFLOW_POLICY_V44_H

#include <math.h>
#include <stddef.h>
#include <string.h>
#include "XCATimingPolicyV48.h"

/* This gate protects the whole comment workflow, not individual API calls.
 * The caller selects the oldest pending comment; a read-only retry keeps that
 * position. Intake may continue while this gate is closed. */
static inline double XCASerialWorkflowRemainingV44(double monotonicNow,
        double notBefore) {
    if (!isfinite(monotonicNow) || !isfinite(notBefore) || monotonicNow < 0.0)
        return 1.0;
    return notBefore > monotonicNow ? notBefore - monotonicNow : 0.0;
}

static inline int XCASerialWorkflowMayStartV44(int enabled, int contextCurrent,
        int persisted, size_t activeJobs, int oldestPendingReady,
        double monotonicNow, double notBefore) {
    return enabled && contextCurrent && persisted && activeJobs == 0 &&
        oldestPendingReady && XCASerialWorkflowRemainingV44(monotonicNow, notBefore) == 0.0;
}

static inline double XCASerialWorkflowAfterTerminalV44(double monotonicNow) {
    return isfinite(monotonicNow) && monotonicNow >= 0.0 ? monotonicNow + 1.0 : INFINITY;
}

static inline double XCASerialWorkflowAfterTerminalWithIntervalV48(double monotonicNow, double interval) {
    return isfinite(monotonicNow) && monotonicNow >= 0.0 && XCATimingSecondsValidV48(interval) ?
        monotonicNow + interval : INFINITY;
}

static inline int XCASerialWorkflowReadMayRetryV44(size_t consecutiveFailures) {
    return consecutiveFailures < 5;
}

/* Already followed is a satisfied prerequisite. It never completes a comment
 * or removes its pending comment-card/text actions. */
static inline int XCASerialWorkflowFollowStateUsableV44(const char *state,
        int errorPresent, int targetMatched, int contextCurrent) {
    return !errorPresent && targetMatched && contextCurrent && state &&
        (strcmp(state, "none") == 0 || strcmp(state, "follows") == 0);
}

#endif
