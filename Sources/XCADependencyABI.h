#ifndef XCA_DEPENDENCY_ABI_H
#define XCA_DEPENDENCY_ABI_H

#include <stdbool.h>
#include <string.h>

typedef enum {
    XCADependencyObjectGetter,
    XCADependencyObjectLookup,
    XCADependencyBoolGetter
} XCADependencyABIKind;

static inline bool XCADependencyEncodingMatches(const char *actual, XCADependencyABIKind kind) {
    if (!actual) return false;
    const char *expected = NULL;
    switch (kind) {
        case XCADependencyObjectGetter: expected = "@16@0:8"; break;
        case XCADependencyObjectLookup: expected = "@24@0:8@16"; break;
        case XCADependencyBoolGetter: expected = "B16@0:8"; break;
        default: return false;
    }
    return strcmp(actual, expected) == 0;
}

#endif
