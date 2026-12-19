#ifndef XCA_SINGLE_VERIFICATION_POLICY_V44_H
#define XCA_SINGLE_VERIFICATION_POLICY_V44_H
#include "XCASingleVerificationPolicyV19.h"

// A known existing follow satisfies only the follow step. Identity, durable
// deduplication, chat, card, template and ABI validation still apply.
static inline XCASingleOfferDecision XCASingleDecideOfferV44(XCASingleOfferInput input) {
    if (input.followState == XCASingleFollowAlready) input.followState = XCASingleFollowNone;
    return XCASingleDecideOffer(input);
}
#endif
