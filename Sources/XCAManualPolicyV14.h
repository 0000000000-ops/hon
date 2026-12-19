#ifndef XCA_MANUAL_POLICY_V14_H
#define XCA_MANUAL_POLICY_V14_H

#include <stdbool.h>
#include <string.h>

typedef struct {
    const char *userID;
    const char *commentID;
    const char *noteID;
} XCAManualIdentity;

typedef enum {
    XCAManualResultFailure,
    XCAManualResultUnconfirmed,
    XCAManualResultSuccess
} XCAManualResult;

static inline bool XCAManualIdentityPartValid(const char *identity) {
    if (!identity || !*identity) return false;
    for (const unsigned char *p = (const unsigned char *)identity; *p; p++) {
        if (*p <= 32 || *p == 127) return false;
    }
    return true;
}

static inline bool XCAManualIdentityValid(XCAManualIdentity identity) {
    return XCAManualIdentityPartValid(identity.userID) &&
           XCAManualIdentityPartValid(identity.commentID) &&
           XCAManualIdentityPartValid(identity.noteID);
}

static inline bool XCAManualTargetValid(bool eligible, bool fresh, bool complete,
                                      XCAManualIdentity incoming) {
    return eligible && fresh && complete && XCAManualIdentityValid(incoming);
}

/* A repeated native route callback must not reset or replace the selected row. */
static inline bool XCAManualLockSame(XCAManualIdentity current,
                                   XCAManualIdentity incoming) {
    return XCAManualIdentityValid(current) && XCAManualIdentityValid(incoming) &&
           !strcmp(current.userID, incoming.userID) &&
           !strcmp(current.commentID, incoming.commentID) &&
           !strcmp(current.noteID, incoming.noteID);
}

static inline bool XCAManualResultBindingValid(bool runMatch, bool accountMatch,
                                             bool senderMatchPresent,
                                             bool receiverMatch,
                                             bool targetMatched) {
    return runMatch && accountMatch && senderMatchPresent && receiverMatch && targetMatched;
}

static inline XCAManualResult XCAManualResultClassification(bool success,
                                                         bool errorPresent,
                                                         bool hasServerID) {
    if (errorPresent || !success) return XCAManualResultFailure;
    return hasServerID ? XCAManualResultSuccess : XCAManualResultUnconfirmed;
}

#endif
