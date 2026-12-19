#ifndef XCA_TIMING_POLICY_V48_H
#define XCA_TIMING_POLICY_V48_H

#include <math.h>

#define XCA_TIMING_MIN_SECONDS_V48 1.0
#define XCA_TIMING_MAX_SECONDS_V48 300.0

static inline int XCATimingSecondsValidV48(double seconds) {
    return isfinite(seconds) && seconds >= XCA_TIMING_MIN_SECONDS_V48 &&
        seconds <= XCA_TIMING_MAX_SECONDS_V48 && floor(seconds) == seconds;
}

#endif
