#ifndef XCA_WORKFLOW_JOURNAL_POLICY_V11_H
#define XCA_WORKFLOW_JOURNAL_POLICY_V11_H

#include <stdbool.h>
#include <stddef.h>
#include <string.h>

typedef enum {
    XCAJournalClaimed, XCAJournalFollowPending, XCAJournalFollowed,
    XCAJournalCardPending, XCAJournalCardSent, XCAJournalTextPending,
    XCAJournalTextSent, XCAJournalCompleted, XCAJournalBlocked,
    XCAJournalUnknown
} XCAJournalStage;

static inline XCAJournalStage XCAJournalParseStage(const char *name) {
    static const char *const names[] = {"claimed", "follow_pending", "followed",
        "card_pending", "card_sent", "text_pending", "text_sent", "completed", "blocked"};
    if (!name) return XCAJournalUnknown;
    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); ++i)
        if (strcmp(name, names[i]) == 0) return (XCAJournalStage)i;
    return XCAJournalUnknown;
}

static inline bool XCAJournalNeedsRestartBlock(XCAJournalStage stage) {
    return stage >= XCAJournalClaimed && stage < XCAJournalCompleted;
}

static inline bool XCAJournalTransitionAllowed(XCAJournalStage previous, XCAJournalStage next) {
    if (!XCAJournalNeedsRestartBlock(previous) || next < XCAJournalClaimed || next >= XCAJournalUnknown) return false;
    if (next == XCAJournalBlocked) return true;
    switch (previous) {
        case XCAJournalClaimed: return next == XCAJournalFollowPending || next == XCAJournalFollowed;
        case XCAJournalFollowPending: return next == XCAJournalFollowed;
        case XCAJournalFollowed: return next == XCAJournalCardPending;
        case XCAJournalCardPending: return next == XCAJournalCardSent;
        case XCAJournalCardSent: return next == XCAJournalTextPending;
        case XCAJournalTextPending: return next == XCAJournalTextSent;
        case XCAJournalTextSent: return next == XCAJournalTextPending || next == XCAJournalCompleted;
        default: return false;
    }
}

static inline bool XCAJournalConfirmationAllowed(XCAJournalStage stage, bool matchingOperation,
                                                bool ackConfirmed, bool followConfirmed) {
    if (stage == XCAJournalCardSent || stage == XCAJournalTextSent) return matchingOperation && ackConfirmed;
    if (stage == XCAJournalFollowed) return followConfirmed;
    return stage >= XCAJournalClaimed && stage < XCAJournalUnknown;
}

static inline bool XCAJournalTextProgress(XCAJournalStage next, size_t confirmed,
                                        size_t count, size_t *updated) {
    if (next < XCAJournalClaimed || next >= XCAJournalUnknown || count == 0 || confirmed > count) return false;
    if (next == XCAJournalTextSent) {
        if (confirmed >= count) return false;
        ++confirmed;
    }
    if ((next == XCAJournalTextPending && confirmed >= count) ||
        (next == XCAJournalCompleted && confirmed != count)) return false;
    if (updated) *updated = confirmed;
    return true;
}

#endif
