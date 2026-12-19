#ifndef XCA_HEADLESS_POLICY_V33_H
#define XCA_HEADLESS_POLICY_V33_H
#include <math.h>
#include <stddef.h>
#include "XCATimingPolicyV48.h"

#define XCAH28_DIAGNOSTIC_WINDOW 60U
#define XCAH27_POLL_SECONDS 30.0
#define XCAH27_MIN_INTERVAL 10.0
#define XCAH27_READ_SIZE 20U

static inline int XCAH27BudgetAvailable(size_t operations, double start, double now) {
    (void)operations;
    return isfinite(start) && isfinite(now) && start > 0 && now >= start;
}

static inline int XCAH27ReadDueWithIntervalsV48(int active, int accountMatches, int pageAllowed,
    int inflight, int baselineAccepted, int pending, double lastRead, double now,
    double minimumInterval, double idleInterval) {
    if (!XCATimingSecondsValidV48(minimumInterval) || !XCATimingSecondsValidV48(idleInterval)) return 0;
    if (!active || !accountMatches || !pageAllowed || inflight || !isfinite(now) ||
        !isfinite(lastRead) || now < lastRead) return 0;
    if (lastRead <= 0) return 1;
    double interval = (!baselineAccepted || pending) ? minimumInterval : fmax(minimumInterval,idleInterval);
    return now - lastRead >= interval;
}

static inline int XCAH27ReadDue(int active, int accountMatches, int pageAllowed,
    int inflight, int baselineAccepted, int pending, double lastRead, double now) {
    return XCAH27ReadDueWithIntervalsV48(active,accountMatches,pageAllowed,inflight,baselineAccepted,
        pending,lastRead,now,XCAH27_MIN_INTERVAL,XCAH27_POLL_SECONDS);
}
#endif
