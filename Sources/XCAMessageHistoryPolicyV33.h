#ifndef XCA_MESSAGE_HISTORY_POLICY_V33_H
#define XCA_MESSAGE_HISTORY_POLICY_V33_H

#include <string.h>
#include <stddef.h>

static inline int XCAHistoryPagingKeyV33(const char *key) {
    if (!key || strlen(key) > 64) return 0;
    char normalized[65]; size_t used = 0;
    for (size_t i = 0; key[i]; i++) {
        unsigned char c = (unsigned char)key[i];
        if (c == '_') continue;
        normalized[used++] = c >= 'A' && c <= 'Z' ? (char)(c + 32) : (char)c;
    }
    normalized[used] = 0;
    const char *keys[] = {"size","num","limit","page","offset","index","cursor","nextcursor",
        "lastcursor","startid","lastid","endid","nextid","maxid","minid","lasttime",
        "timestamp","time","targettype","type","hasmore","more","hasnext","count",
        "total","totalcount","span","start","end","contextid","topcommentidv2"};
    for (size_t i = 0; i < sizeof(keys) / sizeof(keys[0]); i++)
        if (!strcmp(normalized, keys[i])) return 1;
    return 0;
}

/* Keep numeric positions and recognized ID shapes; arbitrary opaque tokens are presence-only. */
static inline int XCAHistorySafeScalarV33(const char *value) {
    if (!value) return 0;
    size_t count = strlen(value);
    if (!count || count > 128) return 0;
    int digits = count <= 20, hex = count == 24 || count == 32, uuid = count == 36;
    for (size_t i = 0; i < count; i++) {
        unsigned char c = (unsigned char)value[i];
        if (c < '0' || c > '9') digits = 0;
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))) hex = 0;
        if (uuid) {
            int separator = i == 8 || i == 13 || i == 18 || i == 23;
            if (separator ? c != '-' : !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))) uuid = 0;
        }
    }
    return digits || hex || uuid;
}

#endif
