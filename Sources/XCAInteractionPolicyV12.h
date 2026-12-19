#ifndef XCA_INTERACTION_POLICY_V12_H
#define XCA_INTERACTION_POLICY_V12_H
#include <string.h>
#include <stdbool.h>

typedef enum { XCAInteractionUnknown, XCAInteractionOwnComment, XCAInteractionReply } XCAInteractionSemantic;
static inline XCAInteractionSemantic XCAInteractionLabel(const char *label) {
    if (!label) return XCAInteractionUnknown;
    if (!strcmp(label,"\u8bc4\u8bba\u4e86\u4f60\u7684\u7b14\u8bb0") || !strcmp(label,"\u8bc4\u8bba\u4e86\u4f60\u7684\u4f5c\u54c1")) return XCAInteractionOwnComment;
    if (!strcmp(label,"\u56de\u590d\u4e86\u4f60\u7684\u8bc4\u8bba") || !strcmp(label,"\u56de\u590d\u4e86\u4f60\u7684\u4f5c\u54c1") || !strcmp(label,"\u56de\u590d\u4e86\u4f60\u7684\u7b14\u8bb0")) return XCAInteractionReply;
    return XCAInteractionUnknown;
}
#endif
