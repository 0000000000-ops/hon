#ifndef XCA_ACTION_SCHEDULER_POLICY_V41_H
#define XCA_ACTION_SCHEDULER_POLICY_V41_H
#include <math.h>

static inline double XCAActionRemainingV41(double now, double previous, int hasPrevious, double interval) {
    if (!isfinite(interval) || interval < 0) return 1.5;
    if (interval == 0) return 0; // V44 spacing is between complete workflows.
    if (!isfinite(now) || (hasPrevious && !isfinite(previous))) return interval;
    if (!hasPrevious) return 0;
    double elapsed = now - previous;
    if (elapsed < 0) return interval;
    return elapsed < interval ? interval - elapsed : 0;
}
#endif
