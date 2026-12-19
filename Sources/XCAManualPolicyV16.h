#ifndef XCA_MANUAL_POLICY_V16_H
#define XCA_MANUAL_POLICY_V16_H

#include "XCAManualPolicyV15.h"

static inline bool XCAV16CardLinkShapeValid(const char *scheme, const char *host,
    const char *path, bool extraAuthority, bool canonicalPath) {
    const char *prefix="/discovery.";
    if (!scheme || !host || !path || strcmp(scheme,"xhsdiscover") || strcmp(host,"item") ||
        extraAuthority || !canonicalPath || strlen(path)!=strlen(prefix)+24 ||
        strncmp(path,prefix,strlen(prefix))) return false;
    for (const unsigned char *p=(const unsigned char *)path+strlen(prefix); *p; p++) {
        if (!(*p>='0' && *p<='9') && !(*p>='a' && *p<='f') && !(*p>='A' && *p<='F')) return false;
    }
    return true;
}

static inline bool XCAV16CardMatchesCandidate(XCAManualIdentity candidate,
    const char *receiverID, const char *commentID, const char *nativeNoteID, const char *linkNoteID) {
    if (!XCAManualIdentityValid(candidate) || !XCAManualIdentityPartValid(receiverID) ||
        !XCAManualIdentityPartValid(commentID) || strcmp(candidate.userID, receiverID) ||
        strcmp(candidate.commentID, commentID)) return false;
    bool nativePresent=nativeNoteID && *nativeNoteID;
    bool linkPresent=linkNoteID && *linkNoteID;
    return (nativePresent || linkPresent) &&
        (!nativePresent || !strcmp(candidate.noteID,nativeNoteID)) &&
        (!linkPresent || !strcmp(candidate.noteID,linkNoteID));
}

#endif
