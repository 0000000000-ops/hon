#ifndef XCA_MANUAL_POLICY_V15_H
#define XCA_MANUAL_POLICY_V15_H

#include "XCAManualPolicyV14.h"

typedef enum {
    XCAManualCardRejected,
    XCAManualCardExactNote,
    XCAManualCardSelectedComment
} XCAManualCardBinding;

static inline bool XCAManualFollowTransitionForCapture(bool matchedCallStarted,
    bool beforeKnown, bool beforeFollowed, bool afterKnown, bool afterFollowed,
    bool statusChangedToFollowed) {
    return matchedCallStarted && ((beforeKnown && afterKnown && !beforeFollowed && afterFollowed) ||
        statusChangedToFollowed);
}

/* An empty native card note ID is observable evidence, never a replay recipe. */
static inline XCAManualCardBinding XCAManualCardBindingForCapture(
    bool manualCapture, bool targetBound, XCAManualIdentity selected,
    const char *userID, const char *commentID, const char *nativeNoteID) {
    if (!targetBound || !XCAManualIdentityValid(selected) ||
        !XCAManualIdentityPartValid(userID) || !XCAManualIdentityPartValid(commentID) ||
        strcmp(selected.userID, userID) || strcmp(selected.commentID, commentID))
        return XCAManualCardRejected;
    if (nativeNoteID && *nativeNoteID)
        return !strcmp(selected.noteID, nativeNoteID) ? XCAManualCardExactNote : XCAManualCardRejected;
    return manualCapture ? XCAManualCardSelectedComment : XCAManualCardRejected;
}

#endif
