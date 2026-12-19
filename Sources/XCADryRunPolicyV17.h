#ifndef XCA_DRY_RUN_POLICY_V17_H
#define XCA_DRY_RUN_POLICY_V17_H

#include <stdbool.h>
#include <stdint.h>
#include "XCAManualPolicyV14.h"

typedef enum {
    XCADryRunFollowUnknown,
    XCADryRunNotFollowed,
    XCADryRunFollowed
} XCADryRunFollowState;

typedef enum {
    XCADryRunFollowResultNone,
    XCADryRunFollowResultFailure,
    XCADryRunFollowResultUnconfirmed,
    XCADryRunFollowResultSuccess
} XCADryRunFollowResult;

typedef enum {
    XCADryRunFollowBlockedScope,
    XCADryRunFollowBlockedUnknown,
    XCADryRunFollowSkipAlreadyFollowed,
    XCADryRunFollowIfNotFollowed,
    XCADryRunFollowBlockedEntry,
    XCADryRunFollowBlockedFailure,
    XCADryRunFollowBlockedConflict,
    XCADryRunFollowTransitionObserved
} XCADryRunFollowDecision;

typedef enum {
    XCADryRunSendBlockedScope,
    XCADryRunSendSkippedAlreadyFollowed,
    XCADryRunSendBlockedFollow,
    XCADryRunSendBlockedDependencies,
    XCADryRunSendPlanReady
} XCADryRunSendDecision;

typedef enum {
    XCADryRunChatMissing,
    XCADryRunChatConflict,
    XCADryRunChatObservedSameAccount
} XCADryRunChatDependency;

typedef enum {
    XCADryRunCardIdentityMissing,
    XCADryRunCardIdentityConflict,
    XCADryRunCardIdentityNativeNoteID,
    XCADryRunCardIdentityLinkNoteID,
    XCADryRunCardIdentityNativeAndLink
} XCADryRunCardIdentitySource;

enum {
    XCADryRunReasonCandidateIneligible = UINT64_C(1) << 0,
    XCADryRunReasonCandidateStale = UINT64_C(1) << 1,
    XCADryRunReasonNotOwnRoot = UINT64_C(1) << 2,
    XCADryRunReasonIncompleteIdentity = UINT64_C(1) << 3,
    XCADryRunReasonAccountConflict = UINT64_C(1) << 4,
    XCADryRunReasonRunConflict = UINT64_C(1) << 5,
    XCADryRunReasonSelfComment = UINT64_C(1) << 6,
    XCADryRunReasonIdentityConflict = UINT64_C(1) << 7,
    XCADryRunReasonFollowIdentityConflict = UINT64_C(1) << 8,
    XCADryRunReasonFollowUnknown = UINT64_C(1) << 9,
    XCADryRunReasonAlreadyFollowed = UINT64_C(1) << 10,
    XCADryRunReasonFollowEntryMissing = UINT64_C(1) << 11,
    XCADryRunReasonFollowFailed = UINT64_C(1) << 12,
    XCADryRunReasonFollowUnconfirmed = UINT64_C(1) << 13,
    XCADryRunReasonFollowStateConflict = UINT64_C(1) << 14,
    XCADryRunReasonChatMissing = UINT64_C(1) << 15,
    XCADryRunReasonChatIdentityConflict = UINT64_C(1) << 16,
    XCADryRunReasonChatGroupOrUnknown = UINT64_C(1) << 17,
    XCADryRunReasonCardIdentityMissing = UINT64_C(1) << 18,
    XCADryRunReasonCardIdentityConflict = UINT64_C(1) << 19,
    XCADryRunReasonCardEntryMissing = UINT64_C(1) << 20,
    XCADryRunReasonTextEntryMissing = UINT64_C(1) << 21,
    XCADryRunReasonCardTemplateMissing = UINT64_C(1) << 22,
    XCADryRunReasonTextTemplateMissing = UINT64_C(1) << 23,
    XCADryRunReasonNotForeground = UINT64_C(1) << 24
};

typedef struct {
    XCAManualIdentity candidate;
    const char *candidateAccountID;
    const char *currentAccountID;
    const char *candidateRunID;
    const char *currentRunID;
    bool eligible;
    bool fresh;
    bool ownRoot;
    bool foreground;
    bool identityConflict;

    const char *followUserID;
    const char *followAccountID;
    const char *followRunID;
    XCADryRunFollowState followBefore;
    XCADryRunFollowState followAfter;
    XCADryRunFollowResult followResult;
    bool explicitFollowEntryObserved;

    bool chatAvailable;
    const char *chatUserID;
    const char *chatOwnerAccountID;
    bool chatGroupKnown;
    bool chatIsGroup;

    const char *cardCommentID;
    const char *cardNoteID;
    const char *cardLinkNoteID;
    bool cardEntryObserved;
    bool textEntryObserved;
    bool cardTemplatePresent;
    bool textTemplatePresent;
} XCADryRunInput;

typedef struct {
    bool candidateAccepted;
    XCADryRunFollowDecision followDecision;
    XCADryRunSendDecision sendDecision;
    XCADryRunChatDependency chatDependency;
    XCADryRunCardIdentitySource cardIdentitySource;
    uint64_t reasons;
    const char *wouldBeFollowSelector;
    const char *wouldBeCardSelector;
    const char *wouldBeTextSelector;
    bool planOnly;
    bool recipientDeliveryProven;
} XCADryRunPlan;

static inline bool XCADryRunIDEqual(const char *a, const char *b) {
    return XCAManualIdentityPartValid(a) && XCAManualIdentityPartValid(b) && !strcmp(a, b);
}

/* Inputs contain snapshots only. This planner never invokes an application method. */
static inline XCADryRunPlan XCADryRunEvaluate(XCADryRunInput input) {
    XCADryRunPlan plan = {0};
    plan.planOnly = true;
    plan.followDecision = XCADryRunFollowBlockedScope;
    plan.sendDecision = XCADryRunSendBlockedScope;
    plan.chatDependency = XCADryRunChatMissing;
    plan.cardIdentitySource = XCADryRunCardIdentityMissing;
    if (input.explicitFollowEntryObserved)
        plan.wouldBeFollowSelector = "followWithId:scene:subScene:parentSource:";
    if (input.cardEntryObserved)
        plan.wouldBeCardSelector = "sendAttachmenetNoteCommentWithComment:text:baseChatModel:";
    if (input.textEntryObserved)
        plan.wouldBeTextSelector = "sendTextMessageWithText:chatUserModel:";

    if (!input.eligible) plan.reasons |= XCADryRunReasonCandidateIneligible;
    if (!input.fresh) plan.reasons |= XCADryRunReasonCandidateStale;
    if (!input.ownRoot) plan.reasons |= XCADryRunReasonNotOwnRoot;
    if (!input.foreground) plan.reasons |= XCADryRunReasonNotForeground;
    if (!XCAManualIdentityValid(input.candidate)) plan.reasons |= XCADryRunReasonIncompleteIdentity;
    if (!XCADryRunIDEqual(input.candidateAccountID, input.currentAccountID))
        plan.reasons |= XCADryRunReasonAccountConflict;
    if (!XCADryRunIDEqual(input.candidateRunID, input.currentRunID))
        plan.reasons |= XCADryRunReasonRunConflict;
    if (XCADryRunIDEqual(input.candidate.userID, input.currentAccountID))
        plan.reasons |= XCADryRunReasonSelfComment;
    if (input.identityConflict) plan.reasons |= XCADryRunReasonIdentityConflict;
    if (plan.reasons) return plan;
    plan.candidateAccepted = true;
    plan.sendDecision = XCADryRunSendBlockedFollow;

    if (!input.chatAvailable) {
        plan.reasons |= XCADryRunReasonChatMissing;
    } else if (!XCADryRunIDEqual(input.chatUserID, input.candidate.userID) ||
               !XCADryRunIDEqual(input.chatOwnerAccountID, input.currentAccountID)) {
        plan.chatDependency = XCADryRunChatConflict;
        plan.reasons |= XCADryRunReasonChatIdentityConflict;
    } else if (!input.chatGroupKnown || input.chatIsGroup) {
        plan.chatDependency = XCADryRunChatConflict;
        plan.reasons |= XCADryRunReasonChatGroupOrUnknown;
    } else {
        plan.chatDependency = XCADryRunChatObservedSameAccount;
    }

    bool nativeNotePresent = input.cardNoteID && *input.cardNoteID;
    bool linkNotePresent = input.cardLinkNoteID && *input.cardLinkNoteID;
    bool commentPresent = input.cardCommentID && *input.cardCommentID;
    bool nativeNoteMatches = nativeNotePresent && XCADryRunIDEqual(input.cardNoteID, input.candidate.noteID);
    bool linkNoteMatches = linkNotePresent && XCADryRunIDEqual(input.cardLinkNoteID, input.candidate.noteID);
    if ((nativeNotePresent && !nativeNoteMatches) || (linkNotePresent && !linkNoteMatches) ||
        (commentPresent &&
         !XCADryRunIDEqual(input.cardCommentID, input.candidate.commentID))) {
        plan.cardIdentitySource = XCADryRunCardIdentityConflict;
        plan.reasons |= XCADryRunReasonCardIdentityConflict;
    } else if (!XCADryRunIDEqual(input.cardCommentID, input.candidate.commentID) ||
               (!nativeNoteMatches && !linkNoteMatches)) {
        plan.reasons |= XCADryRunReasonCardIdentityMissing;
    } else {
        plan.cardIdentitySource = nativeNoteMatches && linkNoteMatches ?
            XCADryRunCardIdentityNativeAndLink : nativeNoteMatches ?
            XCADryRunCardIdentityNativeNoteID : XCADryRunCardIdentityLinkNoteID;
    }
    if (!input.cardEntryObserved) plan.reasons |= XCADryRunReasonCardEntryMissing;
    if (!input.textEntryObserved) plan.reasons |= XCADryRunReasonTextEntryMissing;
    if (!input.cardTemplatePresent) plan.reasons |= XCADryRunReasonCardTemplateMissing;
    if (!input.textTemplatePresent) plan.reasons |= XCADryRunReasonTextTemplateMissing;

    if (!XCADryRunIDEqual(input.followUserID, input.candidate.userID) ||
        !XCADryRunIDEqual(input.followAccountID, input.currentAccountID) ||
        !XCADryRunIDEqual(input.followRunID, input.currentRunID)) {
        plan.followDecision = XCADryRunFollowBlockedUnknown;
        plan.reasons |= XCADryRunReasonFollowIdentityConflict;
        return plan;
    }
    if (input.followBefore != XCADryRunNotFollowed && input.followBefore != XCADryRunFollowed) {
        plan.followDecision = XCADryRunFollowBlockedUnknown;
        plan.reasons |= XCADryRunReasonFollowUnknown;
        return plan;
    }
    if (input.followBefore == XCADryRunFollowed) {
        plan.followDecision = XCADryRunFollowSkipAlreadyFollowed;
        plan.sendDecision = XCADryRunSendSkippedAlreadyFollowed;
        plan.reasons |= XCADryRunReasonAlreadyFollowed;
        return plan;
    }
    if (!input.explicitFollowEntryObserved) {
        plan.followDecision = XCADryRunFollowBlockedEntry;
        plan.reasons |= XCADryRunReasonFollowEntryMissing;
        return plan;
    }
    if (input.followResult == XCADryRunFollowResultFailure) {
        plan.followDecision = XCADryRunFollowBlockedFailure;
        plan.reasons |= XCADryRunReasonFollowFailed;
        return plan;
    }
    if (input.followResult != XCADryRunFollowResultSuccess) {
        plan.followDecision = XCADryRunFollowIfNotFollowed;
        plan.reasons |= XCADryRunReasonFollowUnconfirmed;
        return plan;
    }
    if (input.followAfter != XCADryRunFollowed) {
        plan.followDecision = input.followAfter != XCADryRunNotFollowed ?
            XCADryRunFollowBlockedUnknown : XCADryRunFollowBlockedConflict;
        plan.reasons |= input.followAfter != XCADryRunNotFollowed ?
            XCADryRunReasonFollowUnknown : XCADryRunReasonFollowStateConflict;
        return plan;
    }
    plan.followDecision = XCADryRunFollowTransitionObserved;
    plan.sendDecision = plan.reasons ? XCADryRunSendBlockedDependencies : XCADryRunSendPlanReady;
    return plan;
}

static inline const char *XCADryRunFollowDecisionName(XCADryRunFollowDecision decision) {
    switch (decision) {
        case XCADryRunFollowBlockedScope: return "blocked_scope";
        case XCADryRunFollowBlockedUnknown: return "blocked_unknown";
        case XCADryRunFollowSkipAlreadyFollowed: return "skip_already_followed";
        case XCADryRunFollowIfNotFollowed: return "follow_if_not_followed";
        case XCADryRunFollowBlockedEntry: return "blocked_follow_entry_missing";
        case XCADryRunFollowBlockedFailure: return "blocked_follow_failure";
        case XCADryRunFollowBlockedConflict: return "blocked_follow_state_conflict";
        case XCADryRunFollowTransitionObserved: return "follow_transition_observed";
    }
    return "blocked_unknown";
}

static inline const char *XCADryRunSendDecisionName(XCADryRunSendDecision decision) {
    switch (decision) {
        case XCADryRunSendBlockedScope: return "blocked_scope";
        case XCADryRunSendSkippedAlreadyFollowed: return "skip_already_followed";
        case XCADryRunSendBlockedFollow: return "blocked_follow_unconfirmed";
        case XCADryRunSendBlockedDependencies: return "blocked_dependencies";
        case XCADryRunSendPlanReady: return "card_and_text_plan_ready";
    }
    return "blocked_unknown";
}

static inline const char *XCADryRunChatDependencyName(XCADryRunChatDependency dependency) {
    switch (dependency) {
        case XCADryRunChatMissing: return "missing_observed_chat";
        case XCADryRunChatConflict: return "chat_identity_or_group_conflict";
        case XCADryRunChatObservedSameAccount: return "observed_same_account_private_chat";
    }
    return "missing_observed_chat";
}

static inline const char *XCADryRunCardIdentitySourceName(XCADryRunCardIdentitySource source) {
    switch (source) {
        case XCADryRunCardIdentityMissing: return "missing_card_identity";
        case XCADryRunCardIdentityConflict: return "conflicting_card_identity";
        case XCADryRunCardIdentityNativeNoteID: return "native_note_id";
        case XCADryRunCardIdentityLinkNoteID: return "parsed_link_note_id";
        case XCADryRunCardIdentityNativeAndLink: return "native_and_parsed_link_note_id";
    }
    return "missing_card_identity";
}

#endif
