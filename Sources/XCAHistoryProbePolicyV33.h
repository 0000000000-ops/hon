#ifndef XCA_HISTORY_PROBE_POLICY_V33_H
#define XCA_HISTORY_PROBE_POLICY_V33_H
#include <stddef.h>

#define XCAH31_PAGES_PER_SLICE 32U

typedef enum {
    XCAHistoryRetryV33 = 0,
    XCAHistoryContinueV33 = 1,
    XCAHistoryBoundaryReachedV33 = 2,
    XCAHistoryEndedV33 = 3,
    XCAHistoryCursorStalledV33 = 4,
    XCAHistorySliceYieldV33 = 5
} XCAHistoryDecisionV33;

static inline XCAHistoryDecisionV33 XCAHistoryDecisionForPageV33(int accepted,
    int committed, int allIDsValid, size_t rows, int boundaryFound, size_t newIDs,
    int nextExists, int nextRepeated, size_t slicePages) {
    if (!accepted || !committed || !allIDsValid || rows > 128) return XCAHistoryRetryV33;
    if (boundaryFound) return XCAHistoryBoundaryReachedV33;
    if (!rows) return XCAHistoryEndedV33;
    if (!newIDs || !nextExists || nextRepeated) return XCAHistoryCursorStalledV33;
    return slicePages >= XCAH31_PAGES_PER_SLICE ? XCAHistorySliceYieldV33 : XCAHistoryContinueV33;
}

static inline size_t XCAHistoryMinimumPagesV33(size_t count) {
    return count / 20U + (count % 20U != 0);
}
#endif
