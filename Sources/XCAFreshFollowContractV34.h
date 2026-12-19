#ifndef XCA_FRESH_FOLLOW_CONTRACT_V34_H
#define XCA_FRESH_FOLLOW_CONTRACT_V34_H

typedef enum {
    XCAFreshFollowReturnRejectedV34 = 0,
    XCAFreshFollowReturnSignalV34 = 1,
    XCAFreshFollowReturnRequestV34 = 2,
    XCAFreshFollowReturnURLV34 = 3
} XCAFreshFollowReturnContractV34;

static inline XCAFreshFollowReturnContractV34 XCAFreshFollowReturnContractSelectV34(
        int returnedObjectPresent, int verifiedSignalClass, int subscriptionABIVerified,
        int verifiedRequestClass, int responseAdapterABIVerified,
        int verifiedURLClass, int urlDataAndRequestABIVerified) {
    if (!returnedObjectPresent) return XCAFreshFollowReturnRejectedV34;
    if (verifiedSignalClass && subscriptionABIVerified) return XCAFreshFollowReturnSignalV34;
    if (verifiedRequestClass && responseAdapterABIVerified) return XCAFreshFollowReturnRequestV34;
    if (verifiedURLClass && urlDataAndRequestABIVerified) return XCAFreshFollowReturnURLV34;
    return XCAFreshFollowReturnRejectedV34;
}

static inline int XCAFreshFollowURLMayReadV34(int verifiedURLClass, int requestABIVerified,
        int verifiedRequestClass, int httpsScheme, int correctHost, int correctPath,
        int readMethod, int cleanRoute, int boundUserQuery, int noUnexpectedQuery,
        int noBody, int sameContext) {
    return verifiedURLClass && requestABIVerified && verifiedRequestClass && httpsScheme &&
        correctHost && correctPath && readMethod && cleanRoute && boundUserQuery &&
        noUnexpectedQuery && noBody && sameContext;
}

#endif
