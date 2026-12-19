#ifndef XCA_ACK_GRACE_POLICY_V41_H
#define XCA_ACK_GRACE_POLICY_V41_H

static inline int XCAAckPreferIncomingV41(int hasPrevious, int previousConfirmed,
        int incomingFailure, int incomingConfirmed) {
    return !hasPrevious || incomingFailure || incomingConfirmed || !previousConfirmed;
}

static inline int XCAAckTimeoutMayFinishV41(int transportConfirmed, int failurePending,
        int settling) {
    return !transportConfirmed && !failurePending && !settling;
}

static inline int XCAAckGraceMayExpireV41(int busy, int sameGeneration, int sameSequence,
        int failurePending, int samePhase, int sameUUID) {
    return busy && sameGeneration && sameSequence && failurePending && samePhase && sameUUID;
}

#endif
