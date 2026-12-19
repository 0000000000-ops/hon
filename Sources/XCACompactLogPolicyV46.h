#ifndef XCA_COMPACT_LOG_POLICY_V46_H
#define XCA_COMPACT_LOG_POLICY_V46_H
#include <stdbool.h>
#include <string.h>

typedef struct {
    const char *kind;
    const char *state;
    const char *reason;
    bool critical;
    bool success;
    bool freshResult;
    bool cardVerified;
    bool receiptConfirmed;
} XCACompactLogInputV46;

static inline bool XCACompactEqualV46(const char *a, const char *b) {
    return a && b && strcmp(a, b) == 0;
}

static inline bool XCACompactKindValidV46(const char *kind) {
    if (!kind || !*kind || strlen(kind) > 128) return false;
    if (!(kind[0] == '_' || (kind[0] >= 'a' && kind[0] <= 'z') || (kind[0] >= 'A' && kind[0] <= 'Z'))) return false;
    for (const unsigned char *p = (const unsigned char *)kind; *p; p++)
        if (!((*p >= 'a' && *p <= 'z') || (*p >= 'A' && *p <= 'Z') ||
            (*p >= '0' && *p <= '9') || *p == '_' || *p == '-')) return false;
    return true;
}

static inline bool XCACompactGapReasonV46(const char *reason) {
    return XCACompactEqualV46(reason, "history_ended_without_boundary_gap_retained") ||
        XCACompactEqualV46(reason, "unresolved_history_gap_restart_from_latest_saved_page") ||
        XCACompactEqualV46(reason, "history_cursor_stalled_unresolved_gap");
}

// Suppress only known normal diagnostic noise. Unknown/new event kinds and
// all failures remain visible. This policy never touches the inbox or ledger.
static inline bool XCACompactLogKeepV46(XCACompactLogInputV46 v) {
    if (v.critical || XCACompactGapReasonV46(v.reason) || !v.kind) return true;
    const char *normalReads[] = {"automation_test_read_preflight", "automation_test_read_started",
        "automation_test_read_subscribed", "automation_test_read_response", "automation_test_read_validated_response",
        "automation_test_read_observer_delivered", "automation_test_read_completed", "backend_adaptive_paging_state_v33"};
    for (unsigned i = 0; i < sizeof(normalReads) / sizeof(normalReads[0]); i++)
        if (XCACompactEqualV46(v.kind, normalReads[i])) return false;
    if (XCACompactEqualV46(v.kind, "native_test_candidate_duplicate_v33") ||
        XCACompactEqualV46(v.kind, "arrival_track_observed")) return false;
    if (XCACompactEqualV46(v.kind, "native_test_follow_state_read_v33")) return v.freshResult;
    if (XCACompactEqualV46(v.kind, "native_test_card_preflight_v33")) return !v.cardVerified;
    if (XCACompactEqualV46(v.kind, "verification_result")) return !v.success;
    if (XCACompactEqualV46(v.kind, "automation_message_receipt_v41")) return !v.receiptConfirmed;
    if (XCACompactEqualV46(v.kind, "verification_phase")) {
        const char *normalPhases[] = {"waiting_for_send_slot", "invoking", "signal_next", "submitted_waiting_ack",
            "native_callback_observed", "native_transport_success", "already_followed_continue_messages"};
        for (unsigned i = 0; i < sizeof(normalPhases) / sizeof(normalPhases[0]); i++)
            if (XCACompactEqualV46(v.state, normalPhases[i])) return false;
    }
    return true;
}
#endif
