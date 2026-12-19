#ifndef XCA_NATIVE_CHAT_PREPARATION_POLICY_V36_H
#define XCA_NATIVE_CHAT_PREPARATION_POLICY_V36_H

static inline int XCAV36NativeUserMayPrepareChat(int foreground, int accountCurrent,
        int targetDifferent, int userClass, int targetMatched, int nativeUserOwnerMatched,
        int bufferAccountMatched, int constructorABI, int getChatABI) {
    return foreground && accountCurrent && targetDifferent && userClass && targetMatched &&
        nativeUserOwnerMatched && bufferAccountMatched && constructorABI && getChatABI;
}
static inline int XCAV37NativeStringLookupMayRun(int foreground, int accountCurrent,
        int targetDifferent, int bufferAccountMatched, int getChatABI) {
    return foreground && accountCurrent && targetDifferent && bufferAccountMatched && getChatABI;
}
static inline int XCAV40FetchedUserMayBuildChat(int contextCurrent, int approvedUserClass,
        int requestedUserMatched, int callbackErrorPresent, int ownerConflict,
        int initABI, int updateABI, int ownerSetterABI) {
    return contextCurrent && approvedUserClass && requestedUserMatched && !callbackErrorPresent &&
        !ownerConflict && initABI && updateABI && ownerSetterABI;
}
/* The host update route requires matching chat_id/user_id before it can run. */
static inline int XCAV40FetchedUserMayBindChatID(int contextCurrent, int approvedUserClass,
        int requestedUserMatched, int nativeUserIDABI, int nativeUserIDMatched,
        int chatIDSetterABI) {
    return contextCurrent && approvedUserClass && requestedUserMatched &&
        nativeUserIDABI && nativeUserIDMatched && chatIDSetterABI;
}
static inline int XCAV40PrepareMayFinish(int finished, int contextCurrent, int chatVerified,
        int errorPresent, int timedOut) {
    if (finished) return 0;
    return !contextCurrent || errorPresent || timedOut || chatVerified;
}
static inline int XCAV36NativeChatVerified(int expectedClass, int targetMatched,
        int ownerMatched, int ownerCorrectKnown, int ownerCorrect, int groupKnown, int group,
        int wrapperClass, int wrapperTargetMatched, int wrapperGroupKnown, int wrapperGroup) {
    return expectedClass && targetMatched && ownerMatched && ownerCorrectKnown && ownerCorrect &&
        groupKnown && !group && wrapperClass && wrapperTargetMatched && wrapperGroupKnown && !wrapperGroup;
}

#endif
