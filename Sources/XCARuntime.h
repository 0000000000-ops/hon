#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
extern NSString * const XCARuntimeDidChangeNotification;
typedef NS_ENUM(NSInteger, XCAAnalysisPhase) {
    XCAAnalysisPhaseIdle, XCAAnalysisPhaseComment, XCAAnalysisPhaseProfile,
    XCAAnalysisPhaseChat, XCAAnalysisPhaseSend, XCAAnalysisPhaseComplete
};

@interface XCARuntime : NSObject
+ (instancetype)shared;
- (void)install;
@property(nonatomic,readonly) BOOL analyzing;
@property(nonatomic,readonly) XCAAnalysisPhase phase;
@property(nonatomic,readonly,copy) NSString *statusText;
@property(nonatomic,readonly,copy) NSDictionary *diagnostics;
- (NSDictionary *)snapshotDiagnosticsForExport;
@property(nonatomic,readonly,copy) NSString *analysisScenario;
@property(nonatomic,readonly,copy) NSString *detailsStatus;
@property(nonatomic,readonly) BOOL manualCaptureEnabled;
@property(nonatomic,readonly) BOOL backendArrivalAnalysisEnabled;
@property(nonatomic,readonly) BOOL lightweightIntakeEnabled;
@property(nonatomic,readonly,copy) NSDictionary *backendArrivalSummary;
@property(nonatomic,readonly) BOOL dependencyInspectionEnabled;
@property(nonatomic,readonly,copy) NSDictionary *dependencyInspectionSummary;
@property(nonatomic,readonly,copy) NSDictionary *cardCalibrationSummary;
@property(nonatomic,readonly) BOOL cardConstructionProbeActive;
@property(nonatomic,readonly) BOOL executionVerificationEnabled;
@property(nonatomic,readonly) BOOL nativeExecutionTestEnabled;
- (BOOL)setNativeExecutionTestEnabled:(BOOL)enabled error:(NSError **)error;
@property(nonatomic,readonly) BOOL automationEnabled;
- (BOOL)setAutomationEnabled:(BOOL)enabled error:(NSError **)error;
- (NSDictionary *)readingStatusV47;
- (BOOL)resumeCommentReadingV47:(NSError **)error;
- (void)timingSettingsChangedV48;
@property(nonatomic,readonly,copy) NSDictionary *executionVerificationSummary;
- (NSDictionary *)executionAdmissionCoverage;
@property(nonatomic,readonly,copy) NSDictionary *captureSummary;
@property(nonatomic,readonly,copy) NSArray<NSDictionary *> *manualCaptureCandidates;
- (BOOL)selectManualCaptureCommentID:(NSString *)commentID;
- (BOOL)selectManualCaptureCommentID:(NSString *)commentID expectedRunID:(nullable NSString *)runID;
- (void)recordManualSelectionStage:(NSString *)stage expectedRunID:(nullable NSString *)runID;
- (void)readInteractionDetails;
- (void)setAnalysisScenario:(NSString *)scenario;
- (void)startAnalysis;
- (void)stopAnalysis;
- (BOOL)setPersistentMonitoringEnabled:(BOOL)enabled error:(NSError **)error;
- (void)scanVisiblePage;
@end

FOUNDATION_EXPORT NSArray<UIWindow *> *XCAWindows(void);
FOUNDATION_EXPORT UIViewController * _Nullable XCATopController(void);
NS_ASSUME_NONNULL_END
