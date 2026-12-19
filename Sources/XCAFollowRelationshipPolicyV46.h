#ifndef XCA_FOLLOW_RELATIONSHIP_POLICY_V46_H
#define XCA_FOLLOW_RELATIONSHIP_POLICY_V46_H

#include <string.h>

/* Direction is relative to the current account and the explicitly bound target.
 * V45's captured manual follow-back proved fans + isFollowed=false, followed by
 * the same target's explicit follow next("both") + completed and fresh GET both.
 * These helpers do not establish identity or freshness; callers must do that. */
static inline int XCAFollowRelationNeedsFollowV46(const char *state) {
    return state && (strcmp(state, "none") == 0 || strcmp(state, "fans") == 0);
}

static inline int XCAFollowRelationAlreadyFollowingV46(const char *state) {
    return state && (strcmp(state, "follows") == 0 || strcmp(state, "both") == 0);
}

static inline int XCAFollowRelationKnownV46(const char *state) {
    return XCAFollowRelationNeedsFollowV46(state) || XCAFollowRelationAlreadyFollowingV46(state);
}

/* Preserve the existing fresh-reader/queue API while retaining raw diagnostic
 * values separately. Unknown values remain unknown; no guessed aliases. */
static inline const char *XCAFollowRelationCanonicalV46(const char *state) {
    if (XCAFollowRelationNeedsFollowV46(state)) return "none";
    if (XCAFollowRelationAlreadyFollowingV46(state)) return "follows";
    return "";
}

#endif
