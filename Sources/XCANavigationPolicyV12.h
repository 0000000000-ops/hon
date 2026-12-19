#ifndef XCA_NAVIGATION_POLICY_V12_H
#define XCA_NAVIGATION_POLICY_V12_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

static inline bool XCANavigationRouteCurrent(bool controllerAlive, bool contentVisible,
    bool sameVisiblePath, bool nativeEntryBound, bool transitionActive,
    const uintptr_t *currentStack, size_t currentCount, const uintptr_t *originalStack,
    size_t originalCount, uintptr_t topAnchor) {
    if (!controllerAlive || !contentVisible || !sameVisiblePath || !nativeEntryBound || transitionActive ||
        !currentStack || !originalStack || !originalCount || currentCount != originalCount || !topAnchor)
        return false;
    for (size_t i = 0; i < originalCount; i++) if (currentStack[i] != originalStack[i]) return false;
    return currentStack[currentCount - 1] == topAnchor;
}

static inline bool XCANavigationListOwned(bool contentVisible, bool transitionActive,
    const uintptr_t *currentStack, size_t currentCount, const uintptr_t *originalStack,
    size_t originalCount, uintptr_t listAnchor) {
    if (!contentVisible || transitionActive || !currentStack || !originalStack || !originalCount ||
        originalCount == SIZE_MAX || currentCount != originalCount + 1 || !listAnchor)
        return false;
    for (size_t i = 0; i < originalCount; i++) if (currentStack[i] != originalStack[i]) return false;
    return currentStack[currentCount - 1] == listAnchor;
}

typedef struct {
    uintptr_t navigationID;
    const uintptr_t *currentStack;
    size_t currentCount;
    const uintptr_t *originalStack;
    size_t originalCount;
    bool transitionActive;
} XCANavigationFrozenStack;

static inline bool XCANavigationStacksEqual(const uintptr_t *currentStack, size_t currentCount,
    const uintptr_t *originalStack, size_t originalCount) {
    if (!currentStack || !originalStack || !originalCount || currentCount != originalCount) return false;
    for (size_t i = 0; i < originalCount; i++) if (currentStack[i] != originalStack[i]) return false;
    return true;
}

// The native entry can push on either an outer or inner ancestor navigation.
// Only the chosen ancestor may change, and only by appending the bound list.
static inline bool XCANavigationNestedListOwned(const XCANavigationFrozenStack *stacks,
    size_t count, uintptr_t listNavigationID, uintptr_t listAnchor,
    bool contentVisible, bool samePathPrefix) {
    if (!stacks || !count || count > 8 || !listNavigationID || !contentVisible || !samePathPrefix) return false;
    bool matched = false;
    for (size_t i = 0; i < count; i++) {
        if (!stacks[i].navigationID || stacks[i].transitionActive) return false;
        if (stacks[i].navigationID == listNavigationID) {
            if (matched || !XCANavigationListOwned(contentVisible, false,
                stacks[i].currentStack, stacks[i].currentCount, stacks[i].originalStack,
                stacks[i].originalCount, listAnchor)) return false;
            matched = true;
        } else if (!XCANavigationStacksEqual(stacks[i].currentStack, stacks[i].currentCount,
            stacks[i].originalStack, stacks[i].originalCount)) return false;
    }
    return matched;
}

#endif
