#ifndef XCA_CARD_NICKNAME_POLICY_V33_H
#define XCA_CARD_NICKNAME_POLICY_V33_H

#include <stddef.h>

typedef enum {
    XCACardNicknameMissingV33 = 0,
    XCACardNicknameRawV33 = 1,
    XCACardNicknameVerifiedChatV33 = 2
} XCACardNicknameSourceV33;

static inline XCACardNicknameSourceV33 XCACardNicknameSelectV33(
        size_t rawLength, size_t nativeLength, int rawIdentityMatches, int nativeIdentityBound) {
    if (!rawIdentityMatches) return XCACardNicknameMissingV33;
    if (rawLength > 0 && rawLength <= 256) return XCACardNicknameRawV33;
    if (nativeIdentityBound && nativeLength > 0 && nativeLength <= 256)
        return XCACardNicknameVerifiedChatV33;
    return XCACardNicknameMissingV33;
}

#endif
