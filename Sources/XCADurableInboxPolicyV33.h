#ifndef XCA_DURABLE_INBOX_POLICY_V33_H
#define XCA_DURABLE_INBOX_POLICY_V33_H

#include <math.h>
#include <stddef.h>

static inline int XCAD29LegacyBooleanConvertible(int isNumber, int isBoolean, double value) {
    return isNumber && !isBoolean && isfinite(value) && (value == 0.0 || value == 1.0);
}

typedef enum {
    XCAD28Historical = 0,
    XCAD28PendingAnalysis = 1,
    XCAD28FreshnessUnresolved = 2,
    XCAD28StructureExcluded = 3
} XCAD28Disposition;

static inline int XCAD28ValidBatch(double value) {
    return isfinite(value) && value >= 1 && value <= 20 && floor(value) == value;
}

static inline double XCAD44NewAccountCutoff(double enableAt, double now, int epochAlreadyBound) {
    // A newly enabled account owns arrivals from the saved switch time, even
    // when native readiness delays its first read. An unarmed account switch
    // within an already-bound epoch retains the later account-isolation cutoff.
    return epochAlreadyBound && now > enableAt ? now : enableAt;
}

static inline XCAD28Disposition XCAD28Classify(int ownRoot, double timestamp,
                                              double cutoff, double observedAt) {
    if (!ownRoot) return XCAD28StructureExcluded;
    if (!isfinite(timestamp) || timestamp <= 0 || !isfinite(cutoff) || cutoff <= 0 ||
        !isfinite(observedAt) || observedAt < cutoff || timestamp > observedAt + 2)
        return XCAD28FreshnessUnresolved;
    if (timestamp < floor(cutoff)) return XCAD28Historical;
    if (timestamp <= cutoff) return XCAD28FreshnessUnresolved;
    return XCAD28PendingAnalysis;
}

static inline int XCAD28CoverageUnknown(int priorWindow, size_t overlap,
                                       size_t observedRows, int truncated) {
    return truncated || (priorWindow && observedRows > 0 && overlap == 0);
}

static inline int XCAD28MayAdvanceCheckpoint(int persisted, int retainedAllRows,
                                            int truncated, double observedAt,
                                            double checkpointAt) {
    return persisted && retainedAllRows && !truncated && isfinite(observedAt) &&
        observedAt > 0 && observedAt >= checkpointAt;
}

static inline int XCAD28CanInsert(size_t count, size_t capacity, int existing) {
    return existing || count < capacity;
}

static inline int XCAD28RequestMayAdvance(double requestAt, double lastRequestAt) {
    return isfinite(requestAt) && requestAt > 0 && isfinite(lastRequestAt) &&
        lastRequestAt >= 0 && requestAt >= lastRequestAt;
}

static inline int XCAD28ReadResolvesArrival(double requestAt, double lastArrivalAt) {
    return isfinite(requestAt) && requestAt > 0 && isfinite(lastArrivalAt) &&
        lastArrivalAt >= 0 && requestAt >= lastArrivalAt;
}

#endif
