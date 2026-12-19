#ifndef XCA_FAILURE_LOG_POLICY_V36_H
#define XCA_FAILURE_LOG_POLICY_V36_H

#include <string.h>

static inline int XCAF36Equal(const char *value, const char *expected) {
    return value && !strcmp(value, expected);
}

static inline int XCAF36StoredFailureBelongsToProduction(const char *pluginVersion, int failureLogOnly) {
    return failureLogOnly || XCAF36Equal(pluginVersion, "V36") || XCAF36Equal(pluginVersion, "V37");
}

static inline int XCAF36FailureMayRecord(const char *kind, const char *status, const char *reason,
        int skipped, int successful, int persistentReadFailure, int terminalFailure,
        int storageFailure) {
    if (!kind || !reason || !reason[0] || skipped || successful) return 0;
    if (XCAF36Equal(reason, "already_followed_skip_entire_chain") ||
        XCAF36Equal(reason, "queue_disabled_no_retry") ||
        XCAF36Equal(reason, "new_execution_epoch_no_retry") ||
        XCAF36Equal(status, "completed") || XCAF36Equal(status, "skipped")) return 0;
    if (XCAF36Equal(kind, "native_test_follow_state_retry_scheduled_v35")) return 0;
    if (storageFailure || persistentReadFailure || terminalFailure) return 1;
    return XCAF36Equal(kind, "native_test_candidate_rejected_v33") ||
        XCAF36Equal(kind, "native_test_queue_restore_unresolved_v33") ||
        XCAF36Equal(kind, "native_test_queue_capacity_rejected_v33") ||
        XCAF36Equal(kind, "automation_read_gap_failure") ||
        XCAF36Equal(kind, "automation_execution_ledger_unavailable_v36") ||
        XCAF36Equal(kind, "automation_inbox_compaction_failed_v36") ||
        XCAF36Equal(kind, "automation_failure_v36");
}

#endif
