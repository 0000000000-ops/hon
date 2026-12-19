#ifndef XCA_WORKFLOW_RECOVERY_POLICY_V44_H
#define XCA_WORKFLOW_RECOVERY_POLICY_V44_H
#include <stdbool.h>
#include <string.h>

typedef enum {
    XCARecoveryNeedsReviewV44 = 0,
    XCARecoveryStartV44,
    XCARecoveryCardV44,
    XCARecoveryTextV44,
    XCARecoveryCompleteV44
} XCARecoveryDecisionV44;

typedef struct {
    const char *phase; // Last durable intent/checkpoint, never a UI status.
    bool payloadComplete;
    bool followConfirmed;
    bool followAttempted;
    bool cardIntent, cardAttempted, cardSubmitted, cardVerified;
    bool textIntent, textAttempted, textSubmitted, textVerified;
} XCARecoveryInputV44;

static inline bool XCARecoveryPhaseV44(const char *phase, const char *expected) {
    return phase && strcmp(phase, expected) == 0;
}

// Native submission is not an exactly-once transaction with SQLite. Never
// resubmit across that uncertainty window. Only resume an uninvoked phase.
static inline XCARecoveryDecisionV44 XCAWorkflowRecoveryV44(XCARecoveryInputV44 v) {
    if (v.followConfirmed && v.cardVerified && v.textVerified) return XCARecoveryCompleteV44;
    if (!v.payloadComplete) return XCARecoveryNeedsReviewV44;
    if (v.textIntent || v.textAttempted || v.textSubmitted || v.textVerified ||
        XCARecoveryPhaseV44(v.phase, "text_intent") || XCARecoveryPhaseV44(v.phase, "text_submitted"))
        return XCARecoveryNeedsReviewV44;
    if (v.followConfirmed && v.cardVerified) return XCARecoveryTextV44;
    if (v.cardIntent || v.cardAttempted || v.cardSubmitted || v.cardVerified ||
        XCARecoveryPhaseV44(v.phase, "card_intent") || XCARecoveryPhaseV44(v.phase, "card_submitted"))
        return XCARecoveryNeedsReviewV44;
    if (v.followConfirmed) return XCARecoveryCardV44;
    if (v.followAttempted || XCARecoveryPhaseV44(v.phase, "follow_intent")) return XCARecoveryNeedsReviewV44;
    if (XCARecoveryPhaseV44(v.phase, "queued") || XCARecoveryPhaseV44(v.phase, "claimed")) return XCARecoveryStartV44;
    return XCARecoveryNeedsReviewV44;
}
#endif
