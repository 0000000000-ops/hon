#ifndef XCA_AUTOMATION_RESTORE_POLICY_V44_H
#define XCA_AUTOMATION_RESTORE_POLICY_V44_H

typedef enum {
    XCAR44RestoreWait = 0,
    XCAR44RestoreRebind = 1,
    XCAR44RestoreStart = 2
} XCAR44RestoreAction;

// The saved switch is user intent. Inactive scenes, missing login state and
// unavailable native entries wait for recovery; they never turn it off.
static inline XCAR44RestoreAction XCAR44RestoreDecision(int enabled, int running,
        int active, int accountPresent, int accountMatches) {
    if (!enabled || !active || !accountPresent) return XCAR44RestoreWait;
    if (!accountMatches) return XCAR44RestoreRebind;
    return running ? XCAR44RestoreWait : XCAR44RestoreStart;
}

#endif
