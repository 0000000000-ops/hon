#ifndef XCA_MESSAGE_PAGING_POLICY_V33_H
#define XCA_MESSAGE_PAGING_POLICY_V33_H

/* A callback scope and a different server page are separate evidence. */
static inline int XCAMP30ScopeAllowed(int enabled, int active, int onMain,
        int observerReading, int probing, int knownOrigin, int runMatches,
        int accountMatches, int timeMatches) {
    return enabled && active && onMain && !observerReading && !probing &&
        knownOrigin && runMatches && accountMatches && timeMatches;
}

static inline int XCAMP30DistinctHistoryEvidence(int nativeLoadMore, int routeVerified,
        int http200, int serverSuccess, int parametersChanged, unsigned long previousRows,
        unsigned long currentRows, unsigned long newRows, int truncated) {
    return nativeLoadMore && routeVerified && http200 && serverSuccess && parametersChanged &&
        previousRows > 0 && currentRows > 0 && newRows > 0 && !truncated;
}

static inline int XCAMP30WindowWithoutOverlap(unsigned long previousRows,
        unsigned long currentRows, unsigned long overlapRows) {
    return previousRows > 0 && currentRows > 0 && overlapRows == 0;
}

static inline int XCAMP30KeepObservation(unsigned long currentCount, unsigned long limit) {
    return limit > 0 && currentCount >= limit;
}
#endif
