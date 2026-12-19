#import <Foundation/Foundation.h>

// Keep the C literal for build/runtime diagnostics and the NSString literal for
// JSON archives. Runtime may import this header without linking any new code.
#define XCA_PLUGIN_VERSION "V48"
#define XCAPluginVersion @"V48"
#define XCA_PRODUCTION_AUTOMATION 1
#define XCA_AUTOMATION_TEST_V40 1
#define XCA_AUTOMATION_SEND_THROTTLE_V41 1
#define XCAAutomationSendIntervalV41 0.0
#define XCA_WORKFLOW_SERIAL_V44 1
#define XCAWorkflowIntervalV44 1.0
#define XCA_LOG_RETENTION_V42 1
#define XCA_ACCOUNT_REBIND_V43 1
#define XCA_MANUAL_DIAGNOSTICS_V43 1
#define XCAAutomationEnabledKey @"XCAAutomationTestEnabledV40"
#define XCAAutomationAccountKey @"XCAAutomationTestAccountV40"

#define XCA_FOLLOW_BACK_SUPPORT_V46 1

#define XCA_READ_PACING_V47 1
#define XCA_FULL_COMMENT_AUDIT_V47 1
#define XCA_CONFIGURABLE_TIMING_V48 1
