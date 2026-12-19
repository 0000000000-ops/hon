#ifndef XCA_INBOX_COMPACTION_POLICY_V36_H
#define XCA_INBOX_COMPACTION_POLICY_V36_H

#include <string.h>

static inline int XCAI36CompactionMayRemove(const char *status, int identityResolved,
        int checkpointSaved, int latestWindowOrBoundary, int durableExecutionReceipt) {
    if (!status || !identityResolved || !checkpointSaved || latestWindowOrBoundary) return 0;
    if (!strcmp(status, "pending_analysis")) return durableExecutionReceipt;
    return !strcmp(status, "historical") || !strcmp(status, "baseline_known") ||
        !strcmp(status, "structure_excluded");
}

#endif
