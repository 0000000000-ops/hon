#ifndef XCA_LIGHT_INTAKE_POLICY_V33_H
#define XCA_LIGHT_INTAKE_POLICY_V33_H

#include <stdbool.h>
#include <string.h>

static inline bool XCALightIntakeScenarioV33(bool analyzing, const char *scenario) {
    return analyzing && scenario && strcmp(scenario, "backend_arrival_headless_read") == 0;
}

static inline bool XCALightIntakeRouteV33(const char *method, const char *path) {
    return method && path && strcmp(method, "GET") == 0 &&
        (strcmp(path, "/api/sns/v3/message/you/mentions") == 0 ||
         strcmp(path, "/api/sns/v2/message/you/mentions") == 0);
}

static inline bool XCALightIntakeDiagnosticV33(const char *kind) {
    if (!kind) return false;
    const char *excluded[] = { "probe_snapshot", "note_owner_observed", "note_owner_conflict",
        "note_ownership_verified", "media_context_observed", "media_outline_flag_observed",
        "media_unbound_flag_observed", "ingress_payload_shape", "ingress_scan_limited",
        "ingress_identity_observed", "ingress_native_observed", "backend_network_request_catalog_observed" };
    for (unsigned i = 0; i < sizeof(excluded) / sizeof(excluded[0]); i++)
        if (strcmp(kind, excluded[i]) == 0) return false;
    return true;
}

#endif
