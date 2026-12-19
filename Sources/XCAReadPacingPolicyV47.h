#ifndef XCA_READ_PACING_POLICY_V47_H
#define XCA_READ_PACING_POLICY_V47_H

#include <limits.h>
#include <math.h>
#include <string.h>
#include "XCATimingPolicyV48.h"

#define XCAR47_MIN_READ_SECONDS 10.0
#define XCAR47_SECURITY_RETRY_SECONDS 60.0
#define XCAR47_MAX_SECURITY_BACKOFF_SECONDS 900.0
#define XCAR47_MAX_EPOCH_SECONDS 4102444800.0

typedef struct {
    double lastReadAt;
    double nextSecurityRetryAt;
    unsigned int securityFailureCount;
    int persistenceBlocked;
    int requiresReview;
} XCAReadPacingStateV47;

static inline int XCAR47ValidTime(double value) {
    return isfinite(value) && value >= 0 && value <= XCAR47_MAX_EPOCH_SECONDS;
}

static inline int XCAR47ValidState(XCAReadPacingStateV47 state) {
    return XCAR47ValidTime(state.lastReadAt) && XCAR47ValidTime(state.nextSecurityRetryAt);
}

static inline double XCAR47RemainingWithIntervalV48(XCAReadPacingStateV47 state, double now, double interval) {
    if (!XCATimingSecondsValidV48(interval)) return -1;
    if (!XCAR47ValidState(state) || !XCAR47ValidTime(now) || now <= 0) return -1;
    double due = state.lastReadAt > 0 ? state.lastReadAt + interval : 0;
    if (state.nextSecurityRetryAt > due) due = state.nextSecurityRetryAt;
    return due > now ? due - now : 0;
}

static inline double XCAR47Remaining(XCAReadPacingStateV47 state, double now) {
    return XCAR47RemainingWithIntervalV48(state, now, XCAR47_MIN_READ_SECONDS);
}

static inline int XCAR47ReadAllowedWithIntervalV48(XCAReadPacingStateV47 state, double now, double interval) {
    double remaining = XCAR47RemainingWithIntervalV48(state, now, interval);
    return !state.persistenceBlocked && !state.requiresReview && remaining == 0;
}

static inline int XCAR47ReadAllowed(XCAReadPacingStateV47 state, double now) {
    double remaining = XCAR47Remaining(state, now);
    return !state.persistenceBlocked && !state.requiresReview && remaining == 0;
}

static inline double XCAR47SecurityDelay(unsigned int failures, double retryAfterSeconds) {
    double delay = XCAR47_SECURITY_RETRY_SECONDS;
    for (unsigned int i = 1; i < failures && delay < XCAR47_MAX_SECURITY_BACKOFF_SECONDS; i++)
        delay = fmin(delay * 2.0, XCAR47_MAX_SECURITY_BACKOFF_SECONDS);
    if (isfinite(retryAfterSeconds) && retryAfterSeconds > delay) delay = retryAfterSeconds;
    return delay;
}

static inline int XCAR47HTTPDomain(const char *domain) {
    if (!domain) return 0;
    size_t length = strlen(domain);
    return strcmp(domain, "HTTP") == 0 || strcmp(domain, "NSHTTPErrorDomain") == 0 ||
        (length >= 8 && strcmp(domain + length - 8, ".httperr") == 0);
}

static inline int XCAR47RestrictedReadError(const char *domain, long code, long httpStatus) {
    return (domain && strcmp(domain, "com.xingin.security.httperr") == 0 && code == 461) ||
        httpStatus == 429 || (code == 429 && XCAR47HTTPDomain(domain));
}

static inline int XCAR47SecurityFailure(XCAReadPacingStateV47 *state, double now,
                                      double retryAfterSeconds) {
    if (!state || !XCAR47ValidState(*state) || !XCAR47ValidTime(now) || now <= 0) return 0;
    if (state->securityFailureCount < UINT_MAX) state->securityFailureCount++;
    double delay = XCAR47SecurityDelay(state->securityFailureCount, retryAfterSeconds);
    double next = now + delay;
    if (!XCAR47ValidTime(next)) {
        state->requiresReview = 1;
        state->nextSecurityRetryAt = XCAR47_MAX_EPOCH_SECONDS;
        return 0;
    }
    if (next > state->nextSecurityRetryAt) state->nextSecurityRetryAt = next;
    return 1;
}

static inline int XCAR47ResumeAllowed(XCAReadPacingStateV47 state, double now) {
    return !state.requiresReview && XCAR47Remaining(state, now) == 0;
}

static inline int XCAR47ResumeAllowedWithIntervalV48(XCAReadPacingStateV47 state, double now, double interval) {
    return !state.requiresReview && XCAR47RemainingWithIntervalV48(state, now, interval) == 0;
}

#endif
