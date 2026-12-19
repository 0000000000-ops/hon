#ifndef XCA_COMMENT_PAGINATION_V33_H
#define XCA_COMMENT_PAGINATION_V33_H

#include <math.h>

static inline int XCAPaginationIntegerV33(double value, int isBoolean, double minimum, double maximum) {
    return !isBoolean && isfinite(value) && value >= minimum && value <= maximum && floor(value) == value;
}

static inline int XCAPaginationCursorCompleteV33(int contextPresent, int indexValid, int areaValid, int unknownFields) {
    return contextPresent && indexValid && areaValid && unknownFields == 0;
}

#endif
