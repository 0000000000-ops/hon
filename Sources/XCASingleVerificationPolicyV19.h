#ifndef XCA_SINGLE_VERIFICATION_POLICY_V19_H
#define XCA_SINGLE_VERIFICATION_POLICY_V19_H

#include <stdbool.h>
#include <string.h>

typedef enum {
    XCASingleFollowUnknown,
    XCASingleFollowNone,
    XCASingleFollowAlready
} XCASingleFollowState;

typedef enum {
    XCASingleOfferInvalid,
    XCASingleOfferConsumed,
    XCASingleOfferJournaled,
    XCASingleOfferAlreadyFollowed,
    XCASingleOfferBlocked,
    XCASingleOfferReady
} XCASingleOfferDecision;

typedef struct {
    bool active, sameRun, sameAccount, fresh, ownRoot, identityComplete;
    bool consumed, journaled, chatVerified, cardVerified, textPresent, abiVerified;
    const char *accountID;
    const char *userID;
    XCASingleFollowState followState;
} XCASingleOfferInput;

static inline bool XCASingleEqual(const char *a, const char *b) {
    return a && b && strcmp(a, b) == 0;
}
static inline bool XCASingleUserIdentityValid(const char *identity) {
    return identity && strlen(identity) == 24 && strspn(identity,"0123456789abcdefABCDEF") == 24;
}

static inline XCASingleOfferDecision XCASingleDecideOffer(XCASingleOfferInput input) {
    if (!input.active || !input.sameRun || !input.sameAccount || !input.fresh ||
        !input.ownRoot || !input.identityComplete ||
        !XCASingleUserIdentityValid(input.accountID) || !XCASingleUserIdentityValid(input.userID) ||
        XCASingleEqual(input.accountID,input.userID)) return XCASingleOfferInvalid;
    if (input.consumed) return XCASingleOfferConsumed;
    if (input.journaled) return XCASingleOfferJournaled;
    if (input.followState == XCASingleFollowAlready) return XCASingleOfferAlreadyFollowed;
    if (input.followState != XCASingleFollowNone || !input.chatVerified ||
        !input.cardVerified || !input.textPresent || !input.abiVerified) return XCASingleOfferBlocked;
    return XCASingleOfferReady;
}

static inline bool XCASingleFollowConfirmed(bool active, bool positive, bool completed,
                                          bool error, bool timedOut) {
    return active && positive && completed && !error && !timedOut;
}

static inline bool XCASingleAckMatches(bool active, const char *submittedUUID,
                                     const char *ackUUID, const char *accountID,
                                     const char *senderID, const char *userID,
                                     const char *receiverID) {
    return active && submittedUUID && submittedUUID[0] && ackUUID && ackUUID[0] &&
        XCASingleEqual(submittedUUID, ackUUID) && XCASingleEqual(accountID, senderID) &&
        XCASingleEqual(userID, receiverID);
}

static inline bool XCASingleAckSuccessful(bool matched, bool success, bool error,
                                        bool serverIDPresent) {
    return matched && success && !error && serverIDPresent;
}

static inline bool XCASinglePreferIncomingAck(bool previousExists, bool previousSuccess,
                                            bool previousError) {
    return !previousExists || (previousSuccess && !previousError);
}

#endif
