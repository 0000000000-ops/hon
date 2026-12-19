#ifndef XCA_CANDIDATE_POLICY_V13_H
#define XCA_CANDIDATE_POLICY_V13_H

#include <math.h>
#include <stddef.h>
#include <string.h>

#define XCA_CANDIDATE_MAX_DISTINCT_USERS 256u

typedef struct {
    const char *accountID;
    const char *userID;
    const char *commentID;
    const char *noteID;
    double timestamp;
    int timestampAvailable;
    int eligible;
    int ownershipVerified;
    int firstLevelVerified;
    int referencePresent;
} XCACandidateFacts;

typedef enum {
    XCACandidateAccepted,
    XCACandidateReplaced,
    XCACandidateDuplicate,
    XCACandidateExcluded,
    XCACandidateStale,
    XCACandidateMissing,
    XCACandidateConflict,
    XCACandidateCapacity
} XCACandidateDisposition;

typedef enum {
    XCACandidateReasonNewUser,
    XCACandidateReasonNewerComment,
    XCACandidateReasonSameComment,
    XCACandidateReasonOlderComment,
    XCACandidateReasonNotEligible,
    XCACandidateReasonSelf,
    XCACandidateReasonHistorical,
    XCACandidateReasonFutureTimestamp,
    XCACandidateReasonIdentityMissing,
    XCACandidateReasonTimestampMissing,
    XCACandidateReasonAccountMismatch,
    XCACandidateReasonCommentNoteConflict,
    XCACandidateReasonCapacity
} XCACandidateReason;

typedef struct {
    XCACandidateDisposition disposition;
    XCACandidateReason reason;
} XCACandidateDecision;

static inline int XCACandidateIdentityValid(const char *value) {
    if (!value || !*value) return 0;
    for (const unsigned char *p = (const unsigned char *)value; *p; p++) {
        if (*p <= 32 || *p == 127) return 0;
    }
    return 1;
}

// Positive means left is processed first. Identity ties never depend on arrival order.
static inline int XCACandidateCompare(const XCACandidateFacts *left,
                                      const XCACandidateFacts *right) {
    if (left->timestamp != right->timestamp) return left->timestamp > right->timestamp ? 1 : -1;
    int comparison = strcmp(left->commentID, right->commentID);
    if (comparison) return comparison > 0 ? 1 : -1;
    comparison = strcmp(left->noteID, right->noteID);
    if (comparison) return comparison > 0 ? 1 : -1;
    comparison = strcmp(left->userID, right->userID);
    return comparison > 0 ? 1 : comparison < 0 ? -1 : 0;
}

static inline XCACandidateDecision XCACandidateDecide(const XCACandidateFacts *incoming,
                                                      const XCACandidateFacts *existing,
                                                      const char *accountID,
                                                      double startedAt,
                                                      double now) {
    if (!incoming || !XCACandidateIdentityValid(accountID) ||
        !XCACandidateIdentityValid(incoming->accountID) ||
        !XCACandidateIdentityValid(incoming->userID) ||
        !XCACandidateIdentityValid(incoming->commentID) ||
        !XCACandidateIdentityValid(incoming->noteID)) {
        return (XCACandidateDecision){XCACandidateMissing, XCACandidateReasonIdentityMissing};
    }
    if (strcmp(incoming->accountID, accountID)) {
        return (XCACandidateDecision){XCACandidateConflict, XCACandidateReasonAccountMismatch};
    }
    if (!strcmp(incoming->userID, accountID)) {
        return (XCACandidateDecision){XCACandidateExcluded, XCACandidateReasonSelf};
    }
    if (!incoming->eligible || !incoming->ownershipVerified ||
        !incoming->firstLevelVerified || incoming->referencePresent) {
        return (XCACandidateDecision){XCACandidateExcluded, XCACandidateReasonNotEligible};
    }
    if (!incoming->timestampAvailable || !isfinite(incoming->timestamp) ||
        incoming->timestamp <= 0 || !isfinite(startedAt) || startedAt <= 0 || !isfinite(now)) {
        return (XCACandidateDecision){XCACandidateMissing, XCACandidateReasonTimestampMissing};
    }
    // Device and server clocks may differ slightly; larger offsets require calibration.
    if (incoming->timestamp > now + 5.0) {
        return (XCACandidateDecision){XCACandidateStale, XCACandidateReasonFutureTimestamp};
    }
    if (incoming->timestamp < startedAt) {
        return (XCACandidateDecision){XCACandidateStale, XCACandidateReasonHistorical};
    }
    if (!existing) return (XCACandidateDecision){XCACandidateAccepted, XCACandidateReasonNewUser};
    if (!strcmp(incoming->commentID, existing->commentID)) {
        if (strcmp(incoming->noteID, existing->noteID)) {
            return (XCACandidateDecision){XCACandidateConflict, XCACandidateReasonCommentNoteConflict};
        }
        return (XCACandidateDecision){XCACandidateDuplicate, XCACandidateReasonSameComment};
    }
    if (XCACandidateCompare(incoming, existing) > 0) {
        return (XCACandidateDecision){XCACandidateReplaced, XCACandidateReasonNewerComment};
    }
    return (XCACandidateDecision){XCACandidateDuplicate, XCACandidateReasonOlderComment};
}

static inline XCACandidateDecision XCACandidateApplyCapacity(XCACandidateDecision decision,
                                                             size_t distinctUserCount) {
    if (decision.disposition == XCACandidateAccepted && distinctUserCount >= XCA_CANDIDATE_MAX_DISTINCT_USERS) {
        return (XCACandidateDecision){XCACandidateCapacity, XCACandidateReasonCapacity};
    }
    return decision;
}

static inline const char *XCACandidateDispositionName(XCACandidateDisposition value) {
    switch (value) {
        case XCACandidateAccepted: return "accepted";
        case XCACandidateReplaced: return "replaced";
        case XCACandidateDuplicate: return "duplicate";
        case XCACandidateExcluded: return "excluded";
        case XCACandidateStale: return "stale";
        case XCACandidateMissing: return "missing";
        case XCACandidateConflict: return "conflict";
        case XCACandidateCapacity: return "capacity";
    }
    return "conflict";
}

static inline const char *XCACandidateReasonName(XCACandidateReason value) {
    switch (value) {
        case XCACandidateReasonNewUser: return "new_eligible_commenter";
        case XCACandidateReasonNewerComment: return "newest_comment_for_same_user";
        case XCACandidateReasonSameComment: return "same_comment_already_observed";
        case XCACandidateReasonOlderComment: return "older_or_lower_tie_comment_for_same_user";
        case XCACandidateReasonNotEligible: return "verified_own_root_comment_required";
        case XCACandidateReasonSelf: return "current_account_is_commenter";
        case XCACandidateReasonHistorical: return "comment_precedes_analysis_start";
        case XCACandidateReasonFutureTimestamp: return "comment_timestamp_too_far_in_future";
        case XCACandidateReasonIdentityMissing: return "required_identity_missing";
        case XCACandidateReasonTimestampMissing: return "valid_comment_timestamp_required";
        case XCACandidateReasonAccountMismatch: return "account_changed_or_mismatched";
        case XCACandidateReasonCommentNoteConflict: return "same_comment_has_conflicting_note_id";
        case XCACandidateReasonCapacity: return "candidate_queue_capacity_requires_new_run";
    }
    return "unrecognized_candidate_reason";
}

#endif
