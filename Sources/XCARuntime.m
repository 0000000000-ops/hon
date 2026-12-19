#import "XCARuntime.h"
#import "XCAStore.h"
#import "XCAVersion.h"
#import "XCAProbe.h"
#import "XCAPayloadV9.h"
#import "XCAWorkflowV11.h"
#import "XCANoteResolver.h"
#import "XCANavigation.h"
#import "XCANativeCapture.h"
#import "XCARouteCapture.h"
#import "XCAReaderGuardV47.h"
#import "XCATimingSettingsV48.h"
#import "XCADependencyProbe.h"
#import "XCADryRunPolicyV17.h"
#import "XCACardCalibration.h"
#import "XCASingleVerification.h"
#import "XCAArrivalIdentityV20.h"
#import "XCASystemNotificationV21.h"
#import "XCANetworkObservationV33.h"
#import "XCADurableInboxV33.h"
#include "XCADurableInboxPolicyV33.h"
#import "XCANativeTestQueueV33.h"
#import "XCAFreshFollowStateV33.h"
#import "XCAClassificationV11.h"
#import "XCAWorkflowPolicyV11.h"
#import "XCAManualPolicyV16.h"
#import "XCALightIntakePolicyV33.h"
#import "XCAProductionMentionsV36.h"
#import "XCAActionSchedulerV41.h"
#if XCA_PRODUCTION_AUTOMATION
// Legacy observation helpers remain for compatibility but are never installed.
#pragma clang diagnostic ignored "-Wunused-function"
#endif
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <math.h>
#import <string.h>

NSString * const XCARuntimeDidChangeNotification = @"XCARuntimeDidChangeNotification";

typedef id (*XCAObj0IMP)(id, SEL);
typedef BOOL (*XCABool0IMP)(id, SEL);
typedef void (*XCAObj1IMP)(id, SEL, id);
typedef id (*XCAReturnObj1IMP)(id, SEL, id);
typedef id (*XCAReturnObj2IMP)(id, SEL, id, id);
typedef id (*XCAReturnObj3IMP)(id, SEL, id, id, id);
typedef id (*XCAObj2IMP)(id, SEL, id, id);
typedef id (*XCAObj3IMP)(id, SEL, id, id, id);
typedef void (*XCAIntSetterIMP)(id, SEL, int);
typedef void (*XCAInt64SetterIMP)(id, SEL, int64_t);
typedef void (*XCABoolSetterIMP)(id, SEL, BOOL);
typedef id (*XCAIndexIMP)(id, SEL, NSInteger);
typedef void (*XCACellTapIMP)(id, SEL, id);
typedef void (*XCASetupCellIMP)(id, SEL, id, NSInteger);
typedef void (*XCAViewAppearIMP)(id, SEL, BOOL);
typedef void (*XCASendTextIMP)(id, SEL, NSString *, id);
typedef void (*XCANotifyIMP)(id, SEL, NSInteger, id);
typedef id (*XCAFollowIMP)(id, SEL, id, id, int);
typedef id (*XCASendCardIMP)(id, SEL, id, id, id);
typedef id (*XCAFollowSceneIMP)(id, SEL, id, id, id, id, int);
typedef id (*XCAFollowModulesIMP)(id, SEL, id, id, int, uint64_t, id);
typedef id (*XCAFollowSceneModulesIMP)(id, SEL, id, id, id, id, int, uint64_t, id);
typedef void (*XCACommentOutlineSetIMP)(id, SEL, NSInteger, BOOL, id, id, id, id, id, BOOL, BOOL, id, BOOL, id, id, BOOL, BOOL, NSInteger);
typedef void (*XCAChatPreloadIMP)(id, SEL, id, id, id);
typedef void (*XCAIngressSourceIMP)(id, SEL, NSInteger, id, id);

static XCARuntime *gRuntime;
static XCAObj1IMP gSetDataModel;
static XCAObj0IMP gGetDataModel;
static XCAObj0IMP gBaseNoteID;
static XCAObj0IMP gBaseNoteUser;
static XCAObj1IMP gEnvironmentSetNoteID;
static XCAObj1IMP gEnvironmentSetAuthorID;
static XCAObj1IMP gEnvironmentSetBaseNote;
static XCAObj1IMP gLegacyNoteCommentSetNote;
static XCAObj1IMP gEnvironmentSetNoteType;
static XCAObj1IMP gEnvironmentSetVideoFeedType;
static XCAObj1IMP gEnvironmentSetNoteFeedTypeStr;
static XCAObj1IMP gEnvironmentSetVideoPlayMode;
static XCAObj1IMP gEnvironmentSetVideoContainerType;
static XCAIntSetterIMP gEnvironmentSetNoteFeedType;
static XCAInt64SetterIMP gEnvironmentSetLandscapeNoteFeedType;
static XCACommentOutlineSetIMP gCommentOutlineSetWith;
static XCABoolSetterIMP gPackageSetIsVideoNote;
static XCABool0IMP gPackageIsVideoNote;
static XCAObj0IMP gMapContent;
static XCAObj1IMP gInboxData;
static XCAObj1IMP gInteractInboxData;
static XCAIndexIMP gInteractCellForRow;
static XCAIndexIMP gInteractObjectAtIndex;
static XCAObj0IMP gInteractCellRaw;
static XCAObj1IMP gInteractCellSetRaw;
static XCACellTapIMP gInteractAvatar;
static XCACellTapIMP gInteractAvatarV2;
static XCACellTapIMP gInteractBehaviorAvatar;
static XCAObj1IMP gInteractBasicSetCellModel;
static XCASetupCellIMP gInteractBasicSetup;
static XCASetupCellIMP gInteractCommonSetup;
static XCAViewAppearIMP gCommentAppear;
static XCAViewAppearIMP gProfileAppear;
static XCAViewAppearIMP gChatAppear;
static XCAObj1IMP gChatSetModel;
static XCAObj1IMP gRouteSetUserID;
static XCAChatPreloadIMP gChatPreload;
static XCAObj2IMP gChatServiceSendText;
static XCAObj3IMP gChatServiceSendTextReference;
static XCAObj0IMP gChatUserModelUserID;
static XCAIngressSourceIMP gMessageReceivedSource;
static XCAReturnObj1IMP gChatDataBufferGetChat;
static XCAObj1IMP gRouterSetUserID;
static XCAObj1IMP gRouterSetTargetID;
static XCAReturnObj1IMP gRouterBuildChat;
static XCABool0IMP gCommentBarIsFromVideoNote;
static XCASendTextIMP gSendText;
static XCAObj1IMP gPushNotification;
static XCAObj1IMP gImmediateNotification;
static XCANotifyIMP gMessageReceived;
static XCAFollowIMP gFollow;
static XCAFollowSceneIMP gFollowScene;
static XCAFollowModulesIMP gFollowModules;
static XCAFollowSceneModulesIMP gFollowSceneModules;
static XCASendCardIMP gSendCard;
static XCASendCardIMP gSendNoteCard;

@interface XCARuntime ()
@property(nonatomic,readwrite) BOOL analyzing;
@property(nonatomic,readwrite) XCAAnalysisPhase phase;
@property(nonatomic,readwrite,copy) NSString *statusText;
@property(nonatomic,readwrite,copy) NSDictionary *diagnostics;
@property(nonatomic,strong) NSMutableDictionary *diag;
@property(nonatomic,readwrite,copy) NSString *analysisScenario;
@property(nonatomic,readwrite,copy) NSString *detailsStatus;
@property(nonatomic,strong) NSMutableSet *probeKeys;
@property(nonatomic,strong) NSMutableSet *nativeResultKeys;
@property(nonatomic,strong) NSMutableSet *ingressIdentityKeys;
@property(nonatomic,strong) NSMapTable *followSignals;
@property(nonatomic,strong) NSMutableDictionary *sendOperations;
@property(nonatomic,strong) NSMapTable *messageOperations;
@property(nonatomic) BOOL probing;
@property(nonatomic,copy) NSString *selectedCandidateKey;
@property(nonatomic,strong) NSTimer *foregroundGuard;
@property(nonatomic) BOOL comparisonNavigated;
@property(nonatomic,copy) NSString *contextNoteID;
@property(nonatomic,copy) NSString *contextOwnerID;
@property(nonatomic,copy) NSString *pendingCommentID;
@property(nonatomic,copy) NSString *pendingUserID;
@property(nonatomic,copy) NSString *pendingNoteID;
@property(nonatomic,copy) NSString *profileUserID;
@property(nonatomic,copy) NSString *chatUserID;
@property(nonatomic) NSTimeInterval runStart;
@property(nonatomic,copy) NSString *runID;
@property(nonatomic,copy) NSString *runAccountID;
- (NSDictionary *)nativeTestContext;
- (void)configureNativeTestQueue;
@property(nonatomic,strong) NSMutableSet<NSString *> *seenCommentIDs;
@property(nonatomic,strong) NSMutableSet<NSString *> *seenReplyFilterKeys;
@property(nonatomic,strong) NSMutableDictionary<NSString *, NSDictionary *> *inboxCandidates;
@property(nonatomic,strong) NSMutableDictionary<NSString *, NSDictionary *> *manualCandidateFacts;
@property(nonatomic,strong) NSMutableSet<NSString *> *manualCandidateConflicts;
@property(nonatomic,strong) NSMutableDictionary<NSString *, NSDictionary *> *dependencyPlans;
@property(nonatomic,readwrite) BOOL cardConstructionProbeActive;
@property(nonatomic,strong) NSMutableDictionary<NSString *, NSDictionary *> *verificationRows;
@property(nonatomic) BOOL executionVerificationOffered;
@property(nonatomic) BOOL backendEvidenceContaminated;
@property(nonatomic) BOOL backendSuspended;
@property(nonatomic,strong) NSMutableDictionary *backendPathHits;
@property(nonatomic,strong) NSMutableSet *backendPathSourceKeys;
@property(nonatomic,strong) NSMutableDictionary<NSString *, NSString *> *noteOwners;
@property(nonatomic,strong) NSMutableSet<NSString *> *conflictedNoteIDs;
@property(nonatomic,strong) NSMutableSet<NSString *> *filteredCandidateKeys;
@property(nonatomic,strong) NSMutableDictionary<NSString *, NSDictionary *> *noteMedia;
@property(nonatomic,strong) NSMutableSet<NSString *> *mediaObservationKeys;
@property(nonatomic,strong) NSMutableSet<NSString *> *seenIngressKeys;
@property(nonatomic,strong) NSMutableSet<NSString *> *verifiedOwnerNoteKeys;
@property(nonatomic) BOOL pendingOwnershipVerified;
@property(nonatomic) BOOL observingNoteContext;
@property(nonatomic,copy) NSString *contextMediaKind;
@property(nonatomic,copy) NSDictionary *pendingMediaInfo;
@property(nonatomic,copy) NSDictionary *lastCenterSnapshot;
@property(nonatomic,strong) NSTimer *durableRestoreTimer;
@property(nonatomic) BOOL diagnosticPublishScheduled;
@property(nonatomic) BOOL productionInstalled;
- (void)installProductionV36;
- (void)rebindAutomationToAccountV43:(NSString *)accountID;
- (BOOL)startProductionV36:(NSError **)error;
- (void)stopProductionV36;
- (void)pauseProductionV36;
- (void)recordProductionPendingV44:(NSError *)error;
@end

static id XCAObj0(id object, NSString *name) {
    if (!object || !name.length) return nil;
    SEL selector = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    if (!method || method_getNumberOfArguments(method) != 2) return nil;
    char returned[16] = {0};
    method_getReturnType(method, returned, sizeof(returned));
    if (returned[0] != '@') return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, selector); }
    @catch (__unused NSException *exception) { return nil; }
}

/* These selectors return primitive values in the 9.48 ABI. Never send them
 * through objc_msgSend's object-return ABI: arm64 register conventions differ
 * for q/B and a bogus object can crash ARC. */
static int64_t XCAInt64_0(id object, NSString *name) {
    if (!object || !name.length) return 0;
    SEL selector = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    char encoding[16] = {0};
    if (!method || method_getNumberOfArguments(method) != 2) return 0;
    method_getReturnType(method, encoding, sizeof(encoding));
    if (encoding[0] != 'q' && encoding[0] != 'Q') return 0;
    @try { return ((int64_t (*)(id, SEL))objc_msgSend)(object, selector); }
    @catch (__unused NSException *exception) { return 0; }
}

static BOOL XCABool_0(id object, NSString *name) {
    if (!object || !name.length) return NO;
    SEL selector = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    char encoding[16] = {0};
    method_getReturnType(method, encoding, sizeof(encoding));
    if (encoding[0] != 'B' && encoding[0] != 'c') return NO;
    @try { return ((BOOL (*)(id, SEL))objc_msgSend)(object, selector); }
    @catch (__unused NSException *exception) { return NO; }
}

static NSString *XCAString(id value, NSUInteger maxLength) {
    if (![value isKindOfClass:NSString.class] && ![value isKindOfClass:NSNumber.class]) return nil;
    NSString *text = [[value description] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length || text.length > maxLength || [text rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return nil;
    return text;
}

static void XCAChanged(XCARuntime *runtime);
static void XCAEvent(XCARuntime *runtime, NSString *kind, NSDictionary *detail);
static void XCAInspectCandidateDependencies(XCARuntime *runtime, NSDictionary *facts, id raw, id cell);
static id XCAField(NSDictionary *snapshot, NSString *key);
static void XCAStopInteractionDetailsV10(void);
static BOOL XCAReadDetailsV10(void);
static void XCARegisterReadSignalV22(id signal, NSString *source, NSDictionary *capturedContext, id params);
static void XCAStopReadResponseV22(void);
static void XCAStopListCalibrationV23(void);
static void XCAStopHostNetworkCalibrationV23(void);
static NSDictionary *XCAAICapture(void);
static void XCAListCalibrationExternalV23(NSDictionary *context, id host, id payload,
    NSString *source, NSString *counter, NSDictionary *extra);
static void XCAListCalibrationSnapshotBeginV23(void);
static void XCAListCalibrationSnapshotEndV23(void);
static void XCAStopHeadlessReadV33(void);
static void XCAStopRequestConstructionV33(void);
static void XCAStopListIdentityV33(void);
static void XCAStopMessagePagingV33(void);
static void XCAHeadlessReadPushTriggerV33(NSDictionary *context, NSString *source);
static NSDictionary *XCAHeadlessReadDiagnosticsV33(void);

/* 9.48 uses more than one note model for the photo and video comment pages.
 * Keep this classifier deliberately evidence based: the numeric noteType enum
 * is retained for diagnostics, while videoInfo/isFromVideoNote and media
 * collections are the signals used to label a context.  Unknown is a valid
 * result; it prevents a photo page from being guessed from a missing field. */
static BOOL XCAResponds(id object, NSString *name) {
    return object && name.length && [object respondsToSelector:NSSelectorFromString(name)];
}

static NSUInteger XCACount(id value) {
    if ([value respondsToSelector:@selector(count)]) {
        @try { return [value count]; } @catch (__unused NSException *exception) {}
    }
    return 0;
}

static NSDictionary *XCAMediaInfo(id note) {
    if (!note) return @{ @"kind":@"unknown", @"source":@"missing_note" };
    NSMutableArray<NSString *> *sources = [NSMutableArray array];
    BOOL hasVideo = NO;
    BOOL strongVideo = NO;
    BOOL hasPhoto = NO;

    id type = XCAObj0(note, @"type");
    NSString *typeText = XCAString(type, 96).lowercaseString;
    if ([typeText containsString:@"video"] || [typeText containsString:@"movie"]) {
        hasVideo = YES; strongVideo = YES; [sources addObject:@"type"];
    } else if ([typeText containsString:@"image"] || [typeText containsString:@"photo"] || [typeText containsString:@"picture"]) {
        hasPhoto = YES; [sources addObject:@"type"];
    }
    id mediaType = XCAObj0(note, @"mediaType");
    NSString *mediaTypeText = XCAString(mediaType, 96).lowercaseString;
    if ([mediaTypeText containsString:@"video"] || [mediaTypeText containsString:@"movie"]) {
        hasVideo = YES; strongVideo = YES; [sources addObject:@"mediaType"];
    } else if ([mediaTypeText containsString:@"image"] || [mediaTypeText containsString:@"photo"] || [mediaTypeText containsString:@"picture"]) {
        hasPhoto = YES; [sources addObject:@"mediaType"];
    }

    for (NSString *selector in @[@"videoInfo", @"videoInfoV1", @"videoInfoV2"]) {
        id value = XCAObj0(note, selector);
        if (value) { hasVideo = YES; strongVideo = YES; [sources addObject:selector]; }
    }
    for (NSString *selector in @[@"images", @"imagesList", @"image"]) {
        id value = XCAObj0(note, selector);
        if (XCACount(value) > 0 || (value && ![value isKindOfClass:NSArray.class])) {
            hasPhoto = YES; [sources addObject:selector];
        }
    }
    if (XCAResponds(note, @"isVideoFile") && XCABool_0(note, @"isVideoFile")) {
        hasVideo = YES; strongVideo = YES; [sources addObject:@"isVideoFile"];
    }
    NSNumber *noteType = nil;
    if (XCAResponds(note, @"noteType")) {
        Method method = class_getInstanceMethod(object_getClass(note), @selector(noteType));
        char encoding[16] = {0};
        if (method) method_getReturnType(method, encoding, sizeof(encoding));
        if (encoding[0] == 'q' || encoding[0] == 'Q') noteType = @(XCAInt64_0(note, @"noteType"));
    }

    /* Video notes commonly carry a poster image in `image`/`cover`; a strong
       video signal takes precedence over that thumbnail. */
    NSString *kind = strongVideo ? @"video" : (hasPhoto ? @"photo" : (hasVideo ? @"video" : @"unknown"));
    NSMutableDictionary *info = [@{ @"kind":kind, @"source":sources.count ? [sources componentsJoinedByString:@","] : @"unclassified",
        @"noteClass":NSStringFromClass([note class]) ?: @"" } mutableCopy];
    if (noteType) info[@"noteType"] = noteType;
    if (typeText.length) info[@"noteTypeText"] = typeText;
    info[@"hasVideoModel"] = @(strongVideo);
    info[@"hasImageRepresentation"] = @(hasPhoto);
    return [info copy];
}

static void XCARefreshMediaAssociations(XCARuntime *runtime, NSString *noteID, NSDictionary *info) {
    if (!runtime || !noteID.length || !info) return;
    if (runtime.pendingNoteID.length && [runtime.pendingNoteID isEqualToString:noteID]) {
        runtime.pendingMediaInfo = info;
        runtime.diag[@"mediaKind"] = info[@"kind"] ?: @"unknown";
        runtime.diag[@"mediaSource"] = info[@"source"] ?: @"";
        runtime.diag[@"mediaNoteID"] = noteID;
    }
    for (NSString *key in [runtime.inboxCandidates.allKeys copy]) {
        NSDictionary *candidate = runtime.inboxCandidates[key];
        if (![candidate[@"noteID"] isEqualToString:noteID]) continue;
        NSMutableDictionary *updated = [candidate mutableCopy];
        updated[@"mediaKind"] = info[@"kind"] ?: @"unknown";
        updated[@"mediaSource"] = info[@"source"] ?: @"";
        if (info[@"noteType"]) updated[@"noteType"] = info[@"noteType"];
        runtime.inboxCandidates[key] = [updated copy];
    }
}

static void XCARecordMediaContext(XCARuntime *runtime, NSString *noteID, id noteObject, NSString *source, BOOL videoFlag) {
    if (runtime.lightweightIntakeEnabled) return;
    if (!runtime || !runtime.analyzing || !NSThread.isMainThread ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    [XCANoteResolver.shared observeObject:noteObject role:@"note"];
    NSString *noteKey = XCAString(noteID, 192);
    if (!noteKey.length) return;
    NSMutableDictionary *info = [[XCAMediaInfo(noteObject) mutableCopy] ?: [NSMutableDictionary dictionary] mutableCopy];
    if (videoFlag) {
        info[@"kind"] = @"video";
        NSString *existing = info[@"source"];
        info[@"source"] = existing.length && ![existing isEqualToString:@"unclassified"] ?
            [existing stringByAppendingString:@",isFromVideoNote"] : @"isFromVideoNote";
    }
    if (!noteKey.length) return;
    NSString *kind = XCAString(info[@"kind"], 32) ?: @"unknown";
    NSDictionary *previous = runtime.noteMedia[noteKey];
    NSString *previousKind = [previous[@"kind"] isKindOfClass:NSString.class] ? previous[@"kind"] : @"";
    // Once an explicit video signal is observed, a later poster-image read
    // must not downgrade the same note back to mixed/photo.
    if (([previousKind isEqualToString:@"video"] && ![kind isEqualToString:@"video"]) ||
        (![previousKind isEqualToString:@"unknown"] && previousKind.length && [kind isEqualToString:@"unknown"])) {
        info = [previous mutableCopy];
        NSString *oldSource = info[@"source"] ?: @"";
        NSString *newSource = source ?: @"";
        if (newSource.length && ![oldSource containsString:newSource]) info[@"source"] = oldSource.length ? [oldSource stringByAppendingFormat:@",%@", newSource] : newSource;
        kind = previousKind;
    }
    NSString *key = [NSString stringWithFormat:@"%@|%@|%@", runtime.runID ?: @"", noteKey, kind];
    runtime.noteMedia[noteKey] = info;
    XCARefreshMediaAssociations(runtime, noteKey, info);
    runtime.contextMediaKind = kind;
    if (runtime.pendingNoteID.length && [runtime.pendingNoteID isEqualToString:noteKey]) runtime.pendingMediaInfo = info;
    if (!runtime.pendingNoteID.length || [runtime.pendingNoteID isEqualToString:noteKey]) {
        runtime.diag[@"mediaKind"] = kind;
        runtime.diag[@"mediaSource"] = info[@"source"] ?: @"";
        runtime.diag[@"mediaNoteID"] = noteKey;
    }
    if ([runtime.mediaObservationKeys containsObject:key]) return;
    [runtime.mediaObservationKeys addObject:key];
    NSMutableDictionary *detail = [info mutableCopy];
    detail[@"noteID"] = noteKey;
    detail[@"observationSource"] = source ?: @"";
    detail[@"mediaEvidence"] = info[@"source"] ?: @"";
    detail[@"videoFlag"] = @(videoFlag);
    XCAEvent(runtime, @"media_context_observed", detail);
    XCAChanged(runtime);
}

static void XCARecordExplicitVideoFlag(XCARuntime *runtime, NSString *noteID, BOOL isVideo, NSString *source) {
    if (runtime.lightweightIntakeEnabled) return;
    if (!runtime || !runtime.analyzing || !NSThread.isMainThread || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *noteKey = XCAString(noteID, 192);
    if (!noteKey.length) return;
    NSMutableDictionary *info = [runtime.noteMedia[noteKey] mutableCopy] ?: [@{ @"kind":(isVideo ? @"video" : @"photo"), @"source":@"explicit_isVideoNote", @"noteClass":@"" } mutableCopy];
    if (isVideo) info[@"kind"] = @"video";
    else if (![info[@"kind"] isEqualToString:@"video"]) info[@"kind"] = @"photo";
    NSString *oldSource = info[@"source"] ?: @"";
    if (source.length && ![oldSource containsString:source]) info[@"source"] = oldSource.length ? [oldSource stringByAppendingFormat:@",%@", source] : source;
    runtime.noteMedia[noteKey] = [info copy];
    XCARefreshMediaAssociations(runtime, noteKey, info);
    runtime.contextMediaKind = info[@"kind"];
    if (!runtime.pendingNoteID.length || [runtime.pendingNoteID isEqualToString:noteKey]) {
        runtime.diag[@"mediaKind"] = info[@"kind"];
        runtime.diag[@"mediaSource"] = info[@"source"] ?: @"";
        runtime.diag[@"mediaNoteID"] = noteKey;
    }
    NSString *key = [NSString stringWithFormat:@"%@|%@|%@|explicit", runtime.runID ?: @"", noteKey, info[@"kind"] ?: @"unknown"];
    if ([runtime.mediaObservationKeys containsObject:key]) return;
    [runtime.mediaObservationKeys addObject:key];
    NSMutableDictionary *detail = [info mutableCopy];
    detail[@"noteID"] = noteKey;
    detail[@"observationSource"] = source ?: @"explicit_isVideoNote";
    detail[@"mediaEvidence"] = info[@"source"] ?: @"";
    detail[@"videoFlag"] = @(isVideo);
    detail[@"explicit"] = @YES;
    XCAEvent(runtime, @"media_context_observed", detail);
    XCAChanged(runtime);
}

static void XCACommentOutlineSetWith(id self, SEL selector, NSInteger totalCount, BOOL emptyCommentItems,
                                     id avatarURL, id placeholder, id adsComment, id adsViewComment, id commentGoods,
                                     BOOL notShowCount, BOOL notShowCommentInput, id noteAuthorID, BOOL isVideoNote,
                                     id geniusComment, id guide, BOOL isAuthor, BOOL isSharable, NSInteger downgradeEmptyState) {
    if (gCommentOutlineSetWith) gCommentOutlineSetWith(self, selector, totalCount, emptyCommentItems, avatarURL, placeholder,
        adsComment, adsViewComment, commentGoods, notShowCount, notShowCommentInput, noteAuthorID, isVideoNote,
        geniusComment, guide, isAuthor, isSharable, downgradeEmptyState);
    XCARuntime *runtime = gRuntime;
    if (runtime.analyzing && NSThread.isMainThread && UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        XCAEvent(runtime, @"media_outline_flag_observed", @{ @"isVideoNote":@(isVideoNote), @"boundToNote":@NO,
            @"class":NSStringFromClass([self class]) ?: @"" });
        XCAChanged(runtime);
    }
}

static void XCAPackageSetIsVideoNote(id self, SEL selector, BOOL isVideoNote) {
    if (gPackageSetIsVideoNote) gPackageSetIsVideoNote(self, selector, isVideoNote);
    if (gRuntime.lightweightIntakeEnabled) return;
    NSString *noteID = XCAString(XCAObj0(self, @"noteId"), 192);
    if (noteID.length) XCARecordExplicitVideoFlag(gRuntime, noteID, isVideoNote, @"XYNoteLikeCollectPackageModel.isVideoNote");
    else if (gRuntime.analyzing && NSThread.isMainThread) XCAEvent(gRuntime, @"media_unbound_flag_observed", @{ @"isVideoNote":@(isVideoNote), @"source":@"XYNoteLikeCollectPackageModel.isVideoNote" });
}

static BOOL XCAPackageIsVideoNote(id self, SEL selector) {
    BOOL result = gPackageIsVideoNote ? gPackageIsVideoNote(self, selector) : NO;
    if (gRuntime.lightweightIntakeEnabled) return result;
    if (!gRuntime.analyzing || !NSThread.isMainThread || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return result;
    NSString *noteID = XCAString(XCAObj0(self, @"noteId"), 192);
    if (noteID.length) XCARecordExplicitVideoFlag(gRuntime, noteID, result, @"XYNoteLikeCollectPackageModel.isVideoNote");
    return result;
}

static BOOL XCAIsVisibleController(id object) {
    if (!NSThread.isMainThread) return NO;
    if (![object isKindOfClass:UIViewController.class]) return NO;
    UIViewController *controller = object;
    if (!controller.isViewLoaded || !controller.view.window || controller.view.window.hidden) return NO;
    if (controller.view.window.windowLevel != UIWindowLevelNormal) return NO;
    for (UIView *view = controller.view; view; view = view.superview) if (view.hidden || view.alpha < 0.01) return NO;
    if ([UIDevice.currentDevice.systemVersion compare:@"13.0" options:NSNumericSearch] != NSOrderedAscending) {
        if (controller.view.window.windowScene.activationState != UISceneActivationStateForegroundActive) return NO;
    }
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    UIViewController *top = XCATopController();
    for (UIViewController *visible = top; visible; visible = visible.parentViewController) if (visible == controller) return YES;
    for (UIViewController *visible = controller; visible; visible = visible.parentViewController) if (visible == top) return YES;
    return NO;
}

static NSTimeInterval XCATimeSeconds(int64_t raw) {
    double result = (double)raw;
    if (result > 100000000000.0) result /= 1000.0;
    return isfinite(result) && result > 0 ? result : 0;
}

static NSString *XCAAccountID(void) {
    Class managerClass = NSClassFromString(@"XYSessionManager");
    id manager = XCAObj0(managerClass, @"sharedManager");
    id user = XCAObj0(manager, @"user");
    return XCAString(XCAObj0(user, @"userId"), 128);
}

/* The inbox interaction model carries a note id, but not the note author.
 * XYCommentEnvironment and XYPHBaseNote are the typed, in-process sources
 * for that missing ownership field. Keep this observation passive and only
 * correlate candidates already seen during the current analysis run. */
static void XCAChanged(XCARuntime *runtime);
static void XCAEvent(XCARuntime *runtime, NSString *kind, NSDictionary *detail);
static void XCAObserveNoteOwner(XCARuntime *runtime, NSString *noteID, NSString *ownerID, NSString *source) {
    if (runtime.lightweightIntakeEnabled) return;
    if (!runtime || !runtime.analyzing || !NSThread.isMainThread ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *note = XCAString(noteID, 192);
    NSString *owner = XCAString(ownerID, 128);
    if (!note.length || !owner.length || !runtime.runAccountID.length) return;
    NSString *previous = runtime.noteOwners[note];
    if (previous.length && ![previous isEqualToString:owner]) {
        [runtime.conflictedNoteIDs addObject:note];
        XCAEvent(runtime, @"note_owner_conflict", @{ @"noteID":note, @"previousOwnerID":previous,
            @"ownerID":owner, @"source":source ?: @"", @"ownershipVerified":@NO });
    }
    runtime.noteOwners[note] = owner;
    runtime.contextNoteID = note;
    runtime.contextOwnerID = owner;
    BOOL ownerMatched = [owner isEqualToString:runtime.runAccountID] && [owner isEqualToString:XCAAccountID()] &&
        ![runtime.conflictedNoteIDs containsObject:note];
    if (!previous.length || ![previous isEqualToString:owner]) {
        XCAEvent(runtime, @"note_owner_observed", @{ @"noteID":note, @"ownerID":owner,
            @"ownerMatched":@(ownerMatched), @"source":source ?: @"" });
    }
    NSUInteger matchedCandidates = 0;
    for (NSString *key in [runtime.inboxCandidates.allKeys copy]) {
        NSDictionary *candidate = runtime.inboxCandidates[key];
        if (![candidate[@"noteID"] isEqualToString:note]) continue;
        NSMutableDictionary *updated = [candidate mutableCopy];
        updated[@"ownershipVerified"] = @(ownerMatched);
        runtime.inboxCandidates[key] = [updated copy];
        matchedCandidates++;
        if (ownerMatched && [candidate[@"commentID"] isEqualToString:runtime.pendingCommentID]) {
            runtime.pendingOwnershipVerified = YES;
        }
    }
    if (runtime.pendingNoteID.length && [runtime.pendingNoteID isEqualToString:note]) {
        runtime.pendingOwnershipVerified = ownerMatched;
        runtime.diag[@"ownershipVerified"] = @(ownerMatched);
    }
    // A note model can be touched many times while the comment page renders.
    // Keep the ownership signal useful by emitting it once per analysis run
    // and note, while still refreshing candidate state on every observation.
    NSString *verificationKey = [NSString stringWithFormat:@"%@|%@", runtime.runID ?: @"", note];
    BOOL verificationWasNew = ![runtime.verifiedOwnerNoteKeys containsObject:verificationKey];
    if (ownerMatched && (matchedCandidates || runtime.pendingOwnershipVerified) && verificationWasNew) {
        [runtime.verifiedOwnerNoteKeys addObject:verificationKey];
        runtime.diag[@"ownershipVerified"] = @YES;
        XCAEvent(runtime, @"note_ownership_verified", @{ @"noteID":note, @"ownerID":owner,
            @"candidateCount":@(matchedCandidates), @"source":source ?: @"" });
    }
    XCAChanged(runtime);
}

static void XCAEnvironmentSetNoteID(id self, SEL selector, id value) {
    if (gEnvironmentSetNoteID) gEnvironmentSetNoteID(self, selector, value);
    if (gRuntime.lightweightIntakeEnabled) return;
    XCAObserveNoteOwner(gRuntime, XCAString(value, 192), XCAString(XCAObj0(self, @"authorId"), 128), @"XYCommentEnvironment.setNoteId:");
}

static void XCAEnvironmentSetAuthorID(id self, SEL selector, id value) {
    if (gEnvironmentSetAuthorID) gEnvironmentSetAuthorID(self, selector, value);
    if (gRuntime.lightweightIntakeEnabled) return;
    XCAObserveNoteOwner(gRuntime, XCAString(XCAObj0(self, @"noteId"), 192), XCAString(value, 128), @"XYCommentEnvironment.setAuthorId:");
}

static void XCAEnvironmentMediaField(id self, SEL selector, id value, XCAObj1IMP original, NSString *field) {
    if (original) original(self, selector, value);
    XCARuntime *runtime = gRuntime;
    if (runtime.lightweightIntakeEnabled) return;
    if (!runtime.analyzing || !NSThread.isMainThread || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *noteID = XCAString(XCAObj0(self, @"noteId"), 192);
    id baseNote = XCAObj0(self, @"baseNote");
    NSString *fieldText = XCAString(value, 96).lowercaseString;
    BOOL videoFlag = [fieldText containsString:@"video"] || [fieldText containsString:@"movie"];
    XCARecordMediaContext(runtime, noteID, baseNote, [NSString stringWithFormat:@"XYCommentEnvironment.%@", field ?: @"mediaField"], videoFlag);
}

static void XCAEnvironmentSetNoteType(id self, SEL selector, id value) {
    XCAEnvironmentMediaField(self, selector, value, gEnvironmentSetNoteType, @"setNoteType:");
}
static void XCAEnvironmentSetVideoFeedType(id self, SEL selector, id value) {
    XCAEnvironmentMediaField(self, selector, value, gEnvironmentSetVideoFeedType, @"setVideoFeedType:");
}
static void XCAEnvironmentSetNoteFeedTypeStr(id self, SEL selector, id value) {
    XCAEnvironmentMediaField(self, selector, value, gEnvironmentSetNoteFeedTypeStr, @"setNoteFeedTypeStr:");
}
static void XCAEnvironmentSetVideoPlayMode(id self, SEL selector, id value) {
    XCAEnvironmentMediaField(self, selector, value, gEnvironmentSetVideoPlayMode, @"setVideoPlayMode:");
}
static void XCAEnvironmentSetVideoContainerType(id self, SEL selector, id value) {
    XCAEnvironmentMediaField(self, selector, value, gEnvironmentSetVideoContainerType, @"setVideoContainerType:");
}
static void XCAEnvironmentNumericMediaField(id self, SEL selector, int64_t value, NSString *field) {
    XCARuntime *runtime = gRuntime;
    if (runtime.lightweightIntakeEnabled) return;
    if (runtime.analyzing && NSThread.isMainThread && UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        NSString *noteID = XCAString(XCAObj0(self, @"noteId"), 192);
        id baseNote = XCAObj0(self, @"baseNote");
        XCARecordMediaContext(runtime, noteID, baseNote, [NSString stringWithFormat:@"XYCommentEnvironment.%@", field ?: @"numericMediaField"], NO);
    }
}
static void XCAEnvironmentSetNoteFeedType(id self, SEL selector, int value) {
    if (gEnvironmentSetNoteFeedType) gEnvironmentSetNoteFeedType(self, selector, value);
    XCAEnvironmentNumericMediaField(self, selector, value, @"setNoteFeedType:");
}
static void XCAEnvironmentSetLandscapeNoteFeedType(id self, SEL selector, int64_t value) {
    if (gEnvironmentSetLandscapeNoteFeedType) gEnvironmentSetLandscapeNoteFeedType(self, selector, value);
    XCAEnvironmentNumericMediaField(self, selector, value, @"setLandscapeNoteFeedType:");
}

static void XCAEnvironmentSetBaseNote(id self, SEL selector, id note) {
    if (gEnvironmentSetBaseNote) gEnvironmentSetBaseNote(self, selector, note);
    if (gRuntime.lightweightIntakeEnabled) return;
    [XCANoteResolver.shared observeObject:note role:@"note"];
    NSString *noteID = XCAString(XCAObj0(note, @"noteId"), 192);
    if (!noteID.length) noteID = XCAString(XCAObj0(note, @"itemId"), 192);
    if (!noteID.length) noteID = XCAString(XCAObj0(self, @"noteId"), 192);
    id user = XCAObj0(note, @"user");
    NSString *owner = XCAString(XCAObj0(user, @"userid"), 128);
    if (!owner.length) owner = XCAString(XCAObj0(user, @"userId"), 128);
    if (!owner.length) owner = XCAString(XCAObj0(note, @"realUserId"), 128);
    if (!owner.length) owner = XCAString(XCAObj0(self, @"authorId"), 128);
    XCARecordMediaContext(gRuntime, noteID, note, @"XYCommentEnvironment.setBaseNote:", NO);
    XCAObserveNoteOwner(gRuntime, noteID, owner, @"XYCommentEnvironment.setBaseNote:");
}

static void XCALegacyNoteCommentSetNote(id self, SEL selector, id note) {
    if (gLegacyNoteCommentSetNote) gLegacyNoteCommentSetNote(self, selector, note);
    if (gRuntime.lightweightIntakeEnabled) return;
    [XCANoteResolver.shared observeObject:note role:@"note"];
    NSString *noteID = XCAString(XCAObj0(note, @"noteId"), 192);
    if (!noteID.length) noteID = XCAString(XCAObj0(note, @"itemId"), 192);
    XCARecordMediaContext(gRuntime, noteID, note, @"NoteCommentBridge.setNote:", NO);
    NSString *owner = XCAString(XCAObj0(XCAObj0(note, @"user"), @"userid"), 128);
    if (!owner.length) owner = XCAString(XCAObj0(note, @"realUserId"), 128);
    XCAObserveNoteOwner(gRuntime, noteID, owner, @"NoteCommentBridge.setNote:");
}

static id XCABaseNoteID(id self, SEL selector) {
    id result = gBaseNoteID ? gBaseNoteID(self, selector) : nil;
    if (gRuntime.lightweightIntakeEnabled) return result;
    [XCANoteResolver.shared observeObject:self role:@"note"];
    if (!gRuntime.analyzing || !NSThread.isMainThread || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return result;
    if (gRuntime.observingNoteContext) return result;
    gRuntime.observingNoteContext = YES;
    @try {
        id user = gBaseNoteUser ? gBaseNoteUser(self, @selector(user)) : XCAObj0(self, @"user");
        NSString *owner = XCAString(XCAObj0(user, @"userid"), 128);
        if (!owner.length) owner = XCAString(XCAObj0(user, @"userId"), 128);
        if (!owner.length) owner = XCAString(XCAObj0(self, @"realUserId"), 128);
        XCARecordMediaContext(gRuntime, XCAString(result, 192), self, @"XYPHBaseNote.noteId:", NO);
        XCAObserveNoteOwner(gRuntime, XCAString(result, 192), owner, @"XYPHBaseNote.noteId:");
    } @finally { gRuntime.observingNoteContext = NO; }
    return result;
}

static id XCABaseNoteUser(id self, SEL selector) {
    id result = gBaseNoteUser ? gBaseNoteUser(self, selector) : nil;
    if (gRuntime.lightweightIntakeEnabled) return result;
    [XCANoteResolver.shared observeObject:self role:@"note"];
    if (!gRuntime.analyzing || !NSThread.isMainThread || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return result;
    if (gRuntime.observingNoteContext) return result;
    gRuntime.observingNoteContext = YES;
    @try {
        id noteValue = gBaseNoteID ? gBaseNoteID(self, @selector(noteId)) : nil;
        NSString *noteID = XCAString(noteValue, 192);
        NSString *owner = XCAString(XCAObj0(result, @"userid"), 128);
        if (!owner.length) owner = XCAString(XCAObj0(result, @"userId"), 128);
        XCARecordMediaContext(gRuntime, noteID, self, @"XYPHBaseNote.user:", NO);
        XCAObserveNoteOwner(gRuntime, noteID, owner, @"XYPHBaseNote.user:");
    } @finally { gRuntime.observingNoteContext = NO; }
    return result;
}

static id XCACommentObject(id model) {
    if (!model) return nil;
    NSString *className = NSStringFromClass([model class]);
    if ([className containsString:@"ModernCommentCardStateModel"]) {
        id dataModel = XCAObj0(model, @"dataModel");
        id comment = XCAObj0(dataModel, @"comment");
        if (comment) return comment;
    }
    id comment = XCAObj0(model, @"comment");
    return comment ?: model;
}

static void XCAChanged(XCARuntime *runtime);
static void XCAEvent(XCARuntime *runtime, NSString *kind, NSDictionary *detail);

/* A notification row can represent either a direct comment on the owner's
 * note or a reply to an existing comment.  The latter must never become the
 * pending target.  The note comment model exposes isSubComment/replyToComment;
 * the interaction model exposes referenceInfo for the same distinction. */
static NSDictionary *XCAReplyEvidence(id model, id raw) {
    id comment = XCACommentObject(model);
    BOOL isSubComment = XCABool_0(comment, @"isSubComment");
    id parent = XCAObj0(comment, @"targetComment");
    if (!parent && model != comment) parent = XCAObj0(model, @"targetComment");
    id replyTarget = XCAObj0(comment, @"replyTargetInfo");
    id reference = XCAObj0(raw, @"referenceInfo");
    if (!isSubComment && !parent && !replyTarget && !reference) return nil;

    NSString *reason = isSubComment ? @"isSubComment" : (parent ? @"targetComment" : (replyTarget ? @"replyTargetInfo" : @"referenceInfo"));
    id user = XCAObj0(comment, @"user");
    NSString *commentID = XCAString(XCAObj0(comment, @"commentId"), 192);
    if (!commentID.length) commentID = XCAString(XCAObj0(XCAObj0(raw, @"contentInfo"), @"id"), 192);
    NSString *userID = XCAString(XCAObj0(user, @"userid"), 128);
    if (!userID.length) userID = XCAString(XCAObj0(user, @"userId"), 128);
    if (!userID.length) userID = XCAString(XCAObj0(XCAObj0(raw, @"userInfo"), @"userId"), 128);
    NSString *parentID = XCAString(parent, 192);
    if (!parentID.length) parentID = XCAString(XCAObj0(parent, @"commentId"), 192);
    if (!parentID.length) parentID = XCAString(XCAObj0(replyTarget, @"replyUser"), 128);
    if (!parentID.length) parentID = XCAString(XCAObj0(reference, @"commentId"), 192);
    if (!parentID.length) parentID = XCAString(XCAObj0(reference, @"id"), 192);
    return @{ @"reason":reason,
              @"commentID":commentID ?: @"",
              @"userID":userID ?: @"",
              @"parentCommentID":parentID ?: @"",
              @"referenceClass":reference ? (NSStringFromClass([reference class]) ?: @"") : @"",
              @"isSubComment":@(isSubComment) };
}

static BOOL XCAFilterReply(XCARuntime *runtime, id model, id raw, NSString *source,
                           NSString *noteID, NSString *ownerID) {
    NSDictionary *evidence = XCAReplyEvidence(model, raw);
    if (!evidence) return NO;
    NSString *candidateKey = [NSString stringWithFormat:@"%@/%@", evidence[@"userID"] ?: @"", evidence[@"commentID"] ?: @""];
    if ([evidence[@"commentID"] length] && [evidence[@"userID"] length]) {
        [runtime.filteredCandidateKeys addObject:candidateKey];
        [runtime.inboxCandidates removeObjectForKey:candidateKey];
        if ([runtime.pendingCommentID isEqualToString:evidence[@"commentID"]] &&
            [runtime.pendingUserID isEqualToString:evidence[@"userID"]]) {
            if (runtime.manualCaptureEnabled) {
                XCAEvent(runtime,@"manual_capture_target_rejected",@{@"reason":@"selected_comment_later_reports_parent_reference",@"evidence":evidence});
                [runtime stopAnalysis]; return YES;
            }
            runtime.pendingCommentID = nil; runtime.pendingUserID = nil; runtime.pendingNoteID = nil;
            runtime.selectedCandidateKey = nil; runtime.pendingOwnershipVerified = NO;
            runtime.diag[@"ownershipVerified"] = @NO;
        }
    }
    NSString *key = [NSString stringWithFormat:@"%@/%@/%@/%@/%@", source ?: @"", evidence[@"commentID"] ?: @"",
                     evidence[@"userID"] ?: @"", evidence[@"parentCommentID"] ?: @"", evidence[@"reason"] ?: @""];
    if (![runtime.seenReplyFilterKeys containsObject:key]) {
        [runtime.seenReplyFilterKeys addObject:key];
        NSMutableDictionary *detail = [evidence mutableCopy];
        detail[@"source"] = source ?: @"";
        detail[@"noteID"] = noteID ?: @"";
        detail[@"authorID"] = ownerID ?: @"";
        detail[@"filtered"] = @YES;
        XCAEvent(runtime, @"comment_reply_filtered", detail);
        runtime.diag[@"filteredReplyCount"] = @(runtime.seenReplyFilterKeys.count);
        XCAChanged(runtime);
    }
    return YES;
}

static NSDictionary *XCACommentDictionary(id model, NSString *noteID, NSString *ownerID, NSTimeInterval runStart) {
    id comment = XCACommentObject(model);
    id user = XCAObj0(comment, @"user");
    NSString *commentID = XCAString(XCAObj0(comment, @"commentId"), 192);
    NSString *userID = XCAString(XCAObj0(user, @"userid"), 128);
    if (!userID.length) userID = XCAString(XCAObj0(user, @"userId"), 128);
    NSString *text = XCAString(XCAObj0(comment, @"content"), 4096);
    NSString *accountID = XCAAccountID();
    NSTimeInterval createdAt = XCATimeSeconds(XCAInt64_0(comment, @"time"));
    if (!commentID.length || !noteID.length || !ownerID.length || !userID.length || !text.length || !accountID.length || !createdAt) return nil;
    if (![ownerID isEqualToString:accountID] || [userID isEqualToString:accountID]) return nil;
    // A card loaded before the analysis run must not become the “new” comment.
    /* Server and device clocks can differ by a few seconds, but a five-minute
       grace period would reclassify cached history as the new arrival. */
    if (createdAt + 5.0 < runStart) return nil;
    NSString *nickname = XCAString(XCAObj0(user, @"nickname"), 256) ?: @"";
    NSUInteger imageCount = XCACount(XCAObj0(comment, @"commentImages"));
    NSUInteger videoCount = XCACount(XCAObj0(comment, @"commentVideos"));
    NSString *mediaKind = videoCount && imageCount ? @"mixed" : (videoCount ? @"video" : (imageCount ? @"photo" : @"text"));
    return @{ @"commentID":commentID, @"noteID":noteID, @"userID":userID,
              @"authorID":ownerID, @"currentAccountID":accountID,
              @"nickname":nickname, @"text":text, @"createdAt":@(createdAt),
              @"commentMediaKind":mediaKind, @"commentImageCount":@(imageCount), @"commentVideoCount":@(videoCount) };
}

#if XCA_AUTOMATION_TEST_V40
static NSDictionary *XCATestDiagnosticsSnapshotV41(XCARuntime *runtime) {
    return @{ @"pluginVersion":XCAPluginVersion, @"automationEnabled":@(runtime.automationEnabled),
        @"enabledPreference":@(runtime.nativeExecutionTestEnabled),
        @"productionStartPendingV44":runtime.diag[@"productionStartPendingV44"] ?: @{},
        @"running":@(runtime.analyzing), @"accountID":runtime.runAccountID ?: @"", @"runID":runtime.runID ?: @"",
        @"scenario":runtime.analysisScenario ?: @"", @"runStart":@(runtime.runStart),
        @"reader":XCAHeadlessReadDiagnosticsV33(), @"queue":XCANativeTestQueueV33.shared.testDiagnosticsV40,
        @"sendScheduler":XCAActionSchedulerV41.shared.diagnostics,
        @"admission":runtime.diag[@"testAdmissionV40"] ?: @{},
        @"headlessOnly":@YES, @"pluginInitiatedNavigation":@NO };
}
#endif
static void XCAPublishRuntimeDiagnosticsV33(XCARuntime *runtime) {
#if XCA_AUTOMATION_TEST_V40
    runtime.diagnostics = XCATestDiagnosticsSnapshotV41(runtime);
    [NSNotificationCenter.defaultCenter postNotificationName:XCARuntimeDidChangeNotification object:runtime];
    return;
#endif
#if XCA_PRODUCTION_AUTOMATION
    runtime.diagnostics = @{ @"pluginVersion":XCAPluginVersion, @"automationEnabled":@(runtime.automationEnabled),
        @"enabledPreference":@(runtime.nativeExecutionTestEnabled), @"running":@(runtime.analyzing),
        @"productionStartPendingV44":runtime.diag[@"productionStartPendingV44"] ?: @{} };
    [NSNotificationCenter.defaultCenter postNotificationName:XCARuntimeDidChangeNotification object:runtime];
    return;
#endif
    if (runtime.backendArrivalAnalysisEnabled) runtime.diag[@"backendArrivalSummary"] = runtime.backendArrivalSummary;
    if ([runtime.analysisScenario isEqualToString:@"manual_native_chain_capture"]) runtime.diag[@"manualCaptureSummary"] = runtime.captureSummary;
    if ([@[@"native_dependency_dry_run",@"native_card_calibration"] containsObject:runtime.analysisScenario]) runtime.diag[@"dependencyInspectionSummary"] = runtime.dependencyInspectionSummary;
    if ([runtime.analysisScenario isEqual:@"native_card_calibration"]) runtime.diag[@"cardCalibrationSummary"]=runtime.cardCalibrationSummary;
    runtime.diagnostics = [runtime.diag copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:XCARuntimeDidChangeNotification object:runtime];
    });
}

static void XCAChanged(XCARuntime *runtime) {
    if (!runtime.lightweightIntakeEnabled) { XCAPublishRuntimeDiagnosticsV33(runtime); return; }
    // Run identity is immediately visible; expensive live summaries are coalesced.
#if !XCA_AUTOMATION_TEST_V40
    runtime.diagnostics = runtime.diag.copy;
#endif
    if (runtime.diagnosticPublishScheduled) return;
    runtime.diagnosticPublishScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        runtime.diagnosticPublishScheduled = NO;
        XCAPublishRuntimeDiagnosticsV33(runtime);
    });
}

static void XCASetPhase(XCARuntime *runtime, XCAAnalysisPhase phase, NSString *text) {
#if XCA_PRODUCTION_AUTOMATION
    runtime.phase = phase;
    runtime.statusText = runtime.analyzing ? @"运行中" : @"已关闭";
    XCAChanged(runtime); return;
#endif
    if (XCAWorkflowV11.shared.enabled) { phase = XCAAnalysisPhaseComment; text = XCAWorkflowV11.shared.status; }
    else if (runtime.manualCaptureEnabled) {
        text = runtime.pendingUserID.length ? @"原生动作采集中，目标评论已绑定" : @"原生动作采集中，等待选择新一级评论";
    }
    else if (runtime.backendArrivalAnalysisEnabled) {
        phase = XCAAnalysisPhaseComment;
        if ([runtime.analysisScenario isEqual:@"backend_arrival_headless_read"]) {
            NSDictionary *headless = XCAHeadlessReadDiagnosticsV33();
            NSDictionary *durable = XCADurableInboxV33.shared.snapshot;
            text = [durable[@"storageFailure"] boolValue] ? @"持久保存失败，请查看采集摘要" :
                ([headless[@"baselineAccepted"] boolValue] ? @"监听中，已接收记录持续保存" : @"等待首次读取");
        } else text = [runtime.analysisScenario isEqual:@"backend_arrival_list_calibration"] ? @"列表入口校准采集中" : @"多入口分析中，等待新评论";
    }
    runtime.phase = phase;
    runtime.statusText = text ?: @"";
    XCAChanged(runtime);
}

static void XCAEvent(XCARuntime *runtime, NSString *kind, NSDictionary *detail) {
#if XCA_PRODUCTION_AUTOMATION
    if (!runtime || !kind.length) return;
    NSMutableDictionary *failure = [detail mutableCopy] ?: [NSMutableDictionary dictionary];
    if (runtime.runID.length && !failure[@"runID"]) failure[@"runID"] = runtime.runID;
    if (runtime.runAccountID.length && !failure[@"accountID"]) failure[@"accountID"] = runtime.runAccountID;
    failure[@"pluginVersion"] = XCAPluginVersion;
    [XCAStore.shared appendEvent:kind detail:failure];
    return;
#endif
    if (runtime.lightweightIntakeEnabled && !XCALightIntakeDiagnosticV33(kind.UTF8String)) return;
    if (runtime.probing) return; // Getter probes must not create recursive observations.
    NSMutableDictionary *safe = [NSMutableDictionary dictionaryWithDictionary:detail ?: @{}];
    if (runtime.runID.length) safe[@"runID"] = runtime.runID;
    safe[@"pluginVersion"] = XCAPluginVersion;
    safe[@"scenario"] = runtime.analysisScenario ?: @"foreground_arrival";
    if (runtime.runAccountID.length) safe[@"accountID"] = runtime.runAccountID;
    if (NSThread.isMainThread) {
        safe[@"observedScreen"] = NSStringFromClass(XCATopController().class) ?: @"unknown";
        safe[@"applicationState"] = @(UIApplication.sharedApplication.applicationState);
        NSString *screen = safe[@"observedScreen"];
        if (runtime.backendArrivalAnalysisEnabled && ![runtime.analysisScenario isEqual:@"backend_arrival_headless_read"] &&
            ([screen rangeOfString:@"Comment" options:NSCaseInsensitiveSearch].location != NSNotFound ||
             [screen rangeOfString:@"Profile" options:NSCaseInsensitiveSearch].location != NSNotFound ||
             [screen containsString:@"XYPFUser"]))
            runtime.backendEvidenceContaminated = YES;
        BOOL isPanel = [screen hasPrefix:@"XCA"] || [screen isEqualToString:@"UIAlertController"];
        if (runtime.analyzing && !isPanel && [screen rangeOfString:@"Home" options:NSCaseInsensitiveSearch].location == NSNotFound)
            runtime.comparisonNavigated = YES;
        safe[@"arrivalStage"] = runtime.backendArrivalAnalysisEnabled ?
            (runtime.backendEvidenceContaminated ? @"after_comment_or_profile_page" : @"no_comment_or_profile_page") :
            (runtime.comparisonNavigated ? @"after_navigation" : @"no_navigation");
        if (runtime.backendArrivalAnalysisEnabled) {
            safe[@"backendEvidenceContaminated"] = @(runtime.backendEvidenceContaminated);
            safe[@"businessActionsEnabled"] = @(runtime.nativeExecutionTestEnabled);
            safe[@"navigationByAnalysis"] = @NO;
            safe[@"listCalibration"] = @([runtime.analysisScenario isEqual:@"backend_arrival_list_calibration"]);
            safe[@"pageIndependentIdentityProven"] = @NO;
        }
        safe[@"scenarioLabelSource"] = @"user_selected_test_condition";
        NSString *currentAccount = XCAAccountID();
        if (runtime.analyzing && runtime.runAccountID.length && ![runtime.runAccountID isEqualToString:currentAccount]) {
            runtime.analyzing = NO;
            [XCASingleVerification.sharedVerification resetForRun:nil];
            [runtime.verificationRows removeAllObjects];
            [XCAArrivalIdentityV20.sharedAnalysis resetForRun:nil];
            [XCASystemNotificationV21.shared stopRun];
            [XCANetworkObservationV33.shared stopRun];
            XCAStopReadResponseV22();
            XCAStopListCalibrationV23();
            XCAStopHostNetworkCalibrationV23();
            XCAStopHeadlessReadV33();
            XCAStopRequestConstructionV33();
            XCAStopListIdentityV33();
            XCAStopMessagePagingV33();
            [XCAWorkflowV11.shared stopWithReason:@"当前账号已变化"];
            XCAStopInteractionDetailsV10();
            [runtime.foregroundGuard invalidate]; runtime.foregroundGuard = nil;
            [[XCAStore shared] appendEvent:@"analysis_account_changed" detail:@{ @"runID":runtime.runID ?: @"",
                @"pluginVersion":XCAPluginVersion, @"scenario":runtime.analysisScenario ?: @"", @"accountID":runtime.runAccountID,
                @"reason":@"current_account_no_longer_matches" }];
            XCASetPhase(runtime, XCAAnalysisPhaseIdle, @"账号已变化，采集已停止；请重新开始。");
            return;
        }
    }
    if (NSThread.isMainThread && ([kind containsString:@"arrival"] || [kind isEqualToString:@"message_center_observed"] ||
        [kind isEqualToString:@"inbox_comment_candidate"])) {
        safe[@"observedScreen"] = NSStringFromClass(XCATopController().class) ?: @"unknown";
        safe[@"applicationState"] = @(UIApplication.sharedApplication.applicationState);
    }
    [[XCAStore shared] appendEvent:kind detail:safe];
    if (runtime.backendArrivalAnalysisEnabled &&
        ([kind hasPrefix:@"backend_native_"] || [kind hasPrefix:@"arrival_"] || [kind hasPrefix:@"ingress_"])) {
        NSString *source=safe[@"eventSource"] ?: safe[@"source"] ?: kind;
        NSString *family=safe[@"pathFamily"];
        if (!family.length) family=([kind hasPrefix:@"arrival_"] ? @"long_connection" :
            ([source hasPrefix:@"native_model_setter"] ? @"native_model" : @"native_ingress"));
        if (runtime.backendPathHits.count < 128 || runtime.backendPathHits[family]) {
            NSMutableDictionary *stats=[runtime.backendPathHits[family] mutableCopy] ?: [NSMutableDictionary dictionary];
            stats[@"hitCount"]=@([stats[@"hitCount"] unsignedIntegerValue]+1);
            stats[@"lastSource"]=source;
            stats[@"lastObservedState"]=safe[@"applicationState"] ?: @(-1);
            stats[@"lastCapturedAt"]=safe[@"capturedAt"] ?: @(NSDate.date.timeIntervalSince1970);
            runtime.backendPathHits[family]=stats.copy;
        }
    }
    if (runtime.backendArrivalAnalysisEnabled && ![kind hasPrefix:@"backend_"])
        [XCAArrivalIdentityV20.sharedAnalysis observeEvent:kind detail:safe];
    if (runtime.manualCaptureEnabled && [kind isEqualToString:@"follow_state_changed"] &&
        [detail[@"userID"] isEqual:runtime.pendingUserID]) {
        NSDictionary *before=detail[@"beforeState"], *after=detail[@"afterState"];
        BOOL transitioned=NO;
        for (NSString *key in @[@"followed",@"isFollowed"]) {
            id previous=XCAField(before,key), current=XCAField(after,key);
            transitioned=transitioned || XCAManualFollowTransitionForCapture([runtime.diag[@"matchedFollowCallStarted"] boolValue],
                [previous isKindOfClass:NSNumber.class],[previous boolValue],
                [current isKindOfClass:NSNumber.class],[current boolValue],NO);
        }
        BOOL statusTransition=[XCAField(before,@"followStatus") isEqual:@"none"] && [XCAField(after,@"followStatus") isEqual:@"follows"];
        transitioned=transitioned || XCAManualFollowTransitionForCapture([runtime.diag[@"matchedFollowCallStarted"] boolValue],NO,NO,NO,NO,statusTransition);
        if (transitioned) { runtime.diag[@"matchedFollowStateChangeObserved"]=@YES; XCAChanged(runtime); }
    }
    if (runtime.manualCaptureEnabled && ([@[@"message_ack_observed",@"message_failure_observed"] containsObject:kind]) &&
        [detail[@"matchedOperation"] boolValue] && [detail[@"targetMatched"] boolValue]) {
        NSString *operation=detail[@"operation"];
        if ([@[@"comment_card",@"text"] containsObject:operation]) {
            NSString *key=[operation stringByAppendingString:@"AckClassification"];
            NSString *classification=detail[@"resultClassification"] ?: @"unconfirmed";
            if (![runtime.diag[key] isEqual:@"native_failure"]) runtime.diag[key]=classification;
            XCAChanged(runtime);
        }
    }
}

static void XCAInboxItem(id item, id mappedComment);

/* V6 records values only from already-existing native objects. Nothing here
 * starts a request, subscribes to a signal, or navigates the host UI. */
static BOOL XCAActive(XCARuntime *r) {
    return r && r.analyzing && NSThread.isMainThread &&
        (r.backendArrivalAnalysisEnabled || UIApplication.sharedApplication.applicationState == UIApplicationStateActive) &&
        r.runAccountID.length && [r.runAccountID isEqualToString:XCAAccountID()];
}

static NSDictionary *XCASnapshot(id object, NSString *role) {
    XCARuntime *r = gRuntime;
    if (!XCAActive(r) || r.probing) return @{};
    r.probing = YES;
    NSDictionary *snapshot;
    @try { snapshot = XCAProbeObject(object, role); }
    @finally { r.probing = NO; }
    return snapshot ?: @{};
}

static void XCAProbeEvent(id object, NSString *role, NSString *source) {
    if (gRuntime.lightweightIntakeEnabled) return;
    if (!XCAActive(gRuntime) || gRuntime.probing) return;
    NSDictionary *snapshot = XCASnapshot(object, role);
    NSData *data = [NSJSONSerialization dataWithJSONObject:snapshot options:NSJSONWritingSortedKeys error:NULL];
    NSString *key = [NSString stringWithFormat:@"%@/%@/%@", source, role,
        [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @""];
    if ([gRuntime.probeKeys containsObject:key] || gRuntime.probeKeys.count >= 512) return;
    [gRuntime.probeKeys addObject:key];
    XCAEvent(gRuntime, @"probe_snapshot", @{ @"role":role, @"eventSource":source, @"snapshot":snapshot });
}

static id XCAField(NSDictionary *snapshot, NSString *key) {
    id fields = snapshot[@"fields"];
    id entry = [fields isKindOfClass:NSDictionary.class] ? fields[key] : nil;
    if ([entry isKindOfClass:NSDictionary.class]) return entry[@"value"];
    if ([entry isKindOfClass:NSString.class] || [entry isKindOfClass:NSNumber.class]) return entry;
    id compact = snapshot[@"identityAndState"];
    return [compact isKindOfClass:NSDictionary.class] ? compact[key] : nil;
}

static NSArray *XCAMessageKeys(NSDictionary *snapshot) {
    NSMutableArray *keys = [NSMutableArray array];
    for (NSString *name in @[@"uuid", @"message_id", @"local_message_id", @"messageID"]) {
        NSString *value = XCAString(XCAField(snapshot, name), 192);
        if (value.length) [keys addObject:[name stringByAppendingFormat:@":%@", value]];
    }
    for (NSDictionary *native in snapshot[@"nativeValues"] ?: @[]) {
        for (NSString *key in XCAMessageKeys(native)) if (![keys containsObject:key]) [keys addObject:key];
    }
    return keys;
}

static void XCAScanIngressTree(id object, NSString *source, NSTimeInterval at);
static void XCAObserveArrivalPayloadV8(id payload, NSString *source, NSTimeInterval capturedAt);

static void XCACollectIngressIdentity(id object, NSString *source, NSInteger type, NSTimeInterval at) {
    if (gRuntime.lightweightIntakeEnabled) return;
    if (!XCAActive(gRuntime)) return;
    [XCAWorkflowV11.shared observeInteraction:object cellModel:nil at:at];
    XCAProbeEvent(object, @"ingress", source);
    XCAProbeEvent(object, @"interaction", source);
    XCAProbeEvent(object, @"message", source);
    NSDictionary *interaction = XCASnapshot(object, @"interaction");
    NSString *user = XCAString(XCAField(XCAField(interaction, @"userInfo"), @"userID"), 128);
    NSString *comment = XCAString(XCAField(XCAField(interaction, @"contentInfo"), @"ID"), 192);
    NSString *note = XCAString(XCAField(XCAField(interaction, @"coverInfo"), @"ID"), 192);
    NSString *explicitOwner;
    NSTimeInterval commentTime = XCATimeSeconds(XCAInt64_0(object, @"timestamp"));
    NSString *identitySource = @"native_interaction_fields";
    NSString *origin = [source hasPrefix:@"native_model_setter"] ? @"native_model_setter" :
        ([source hasPrefix:@"native_service"] ? @"native_service_argument" : @"notification_arrival");
    if ([object isKindOfClass:NSDictionary.class]) {
        // A direct triple from the same dictionary is a structural candidate,
        // never infer comment identity from a generic id or notification id.
        user = XCAString(object[@"user_id"] ?: object[@"userId"], 128);
        comment = XCAString(object[@"comment_id"] ?: object[@"commentId"], 192);
        note = XCAString(object[@"note_id"] ?: object[@"noteId"], 192);
        explicitOwner = XCAString(object[@"author_id"] ?: object[@"authorId"], 128);
        id timestamp = object[@"timestamp"] ?: object[@"timeStamp"];
        if ([timestamp isKindOfClass:NSNumber.class] && isfinite([timestamp doubleValue]))
            commentTime = XCATimeSeconds([timestamp doubleValue]);
        identitySource = @"same_dictionary_explicit_fields";
    }
    // These paths are the tested InteractMessageModel mapping. Notification IDs
    // and conversation IDs are never reinterpreted as comment/note IDs.
    if (user.length || comment.length || note.length) {
        // A dictionary author may be the commenter. Own-note proof must come
        // from an observed note model, not a generically named author field.
        NSString *owner = note.length ? gRuntime.noteOwners[note] : nil;
        BOOL complete = user.length && comment.length && note.length;
        BOOL verified = complete && owner.length && [owner isEqualToString:gRuntime.runAccountID] && ![user isEqualToString:owner] &&
            ![gRuntime.conflictedNoteIDs containsObject:note];
        NSString *key = [NSString stringWithFormat:@"%@/%@/%@/%@/%@", origin,user ?: @"",comment ?: @"",note ?: @"",owner ?: @""];
        if ([gRuntime.ingressIdentityKeys containsObject:key]) return;
        if (gRuntime.ingressIdentityKeys.count < 512) [gRuntime.ingressIdentityKeys addObject:key];
        XCAEvent(gRuntime, @"ingress_identity_observed", @{ @"eventSource":source, @"messageType":@(type),
            @"collectionOrigin":origin, @"identityCandidate":@YES,
            @"rawInteractionType":@(XCAInt64_0(object, @"type")),
            @"commentID":comment ?: @"", @"noteID":note ?: @"", @"userID":user ?: @"", @"authorID":owner ?: @"",
            @"completeIdentity":@(complete), @"ownershipVerified":@(verified), @"arrivedAt":@(at),
            @"timestamp":@(commentTime), @"identitySource":identitySource, @"authorCandidateID":explicitOwner ?: @"",
            @"ownershipSource":owner.length ? @"previously_observed_note_model" : @"unavailable" });
    }
    XCAInboxItem(object, nil);
}

static NSDictionary *XCAErrorSnapshot(id error) {
    if (![error isKindOfClass:NSError.class]) return @{ @"class":NSStringFromClass([error class]) ?: @"nil" };
    NSError *e = error;
    // userInfo/description can carry request credentials. Retain domain/code.
    return @{ @"domain":e.domain ?: @"", @"code":@(e.code) };
}

static NSDictionary *XCAFollowBefore(id user) {
    if (gRuntime.lightweightIntakeEnabled) return @{};
    return XCASnapshot(user, @"user");
}
static void XCAFollowCallStarting(id user) {
    if (!XCAActive(gRuntime) || !gRuntime.manualCaptureEnabled || !gRuntime.selectedCandidateKey.length) return;
    NSString *userID=XCAString(XCAObj0(user,@"userId"),128) ?: XCAString(XCAObj0(user,@"userid"),128);
    if ([userID isEqual:gRuntime.pendingUserID]) gRuntime.diag[@"matchedFollowCallStarted"]=@YES;
}
static NSString *XCAHexNoteIDFromCardLink(id card);

static void XCAFollowAfter(id user, id signal, SEL selector, int type, NSDictionary *before) {
    if (!XCAActive(gRuntime)) return;
    NSDictionary *after = XCASnapshot(user, @"user");
    NSString *userID = XCAString(XCAField(after, @"userId"), 128) ?: XCAString(XCAField(after, @"userid"), 128) ?: @"";
    BOOL matched = userID.length && [userID isEqualToString:gRuntime.pendingUserID];
    NSString *operation = NSUUID.UUID.UUIDString;
    NSDictionary *context = @{ @"operationID":operation, @"operation":@"follow", @"userID":userID,
        @"runID":gRuntime.runID ?: @"", @"noteID":matched ? (gRuntime.pendingNoteID ?: @"") : @"",
        @"commentID":matched ? (gRuntime.pendingCommentID ?: @"") : @"", @"targetMatched":@(matched) };
    @synchronized (gRuntime.followSignals) {
        if (signal && gRuntime.followSignals.count < 128) [gRuntime.followSignals setObject:context forKey:signal];
    }
    XCAEvent(gRuntime, @"profile_follow_call", @{ @"operationID":operation, @"userID":userID,
        @"targetMatched":@(matched),
        @"interactionType":@(type), @"selector":NSStringFromSelector(selector), @"beforeState":before ?: @{},
        @"afterState":after, @"returnedClass":NSStringFromClass([signal class]) ?: @"nil", @"resultConfirmed":@NO });
    if (gRuntime.manualCaptureEnabled && matched) {
        gRuntime.diag[@"profileFollowActionObserved"] = @YES;
        XCAChanged(gRuntime);
    }
}

static void XCARecordSend(id returned, NSString *operation, id targetModel, id card) {
    if (!XCAActive(gRuntime)) return;
    NSDictionary *message = XCASnapshot(returned, @"message");
    NSDictionary *target = XCASnapshot(targetModel, @"chat");
    NSDictionary *cardSnapshot = card ? XCASnapshot(card, @"card") : @{};
    NSString *operationID = NSUUID.UUID.UUIDString;
    NSArray *keys = XCAMessageKeys(message);
    NSString *userID=XCAString(XCAField(target,@"userID"),128) ?: @"";
    NSString *commentID=XCAString(XCAField(cardSnapshot,@"commentID"),192) ?: @"";
    NSString *noteID=XCAString(XCAField(cardSnapshot,@"noteID"),192) ?: @"";
    NSString *linkNoteID=card ? XCAHexNoteIDFromCardLink(card) : @"";
    NSDictionary *previous=returned ? [gRuntime.messageOperations objectForKey:returned] : nil;
    if ([previous[@"runID"] isEqual:gRuntime.runID] && [previous[@"accountID"] isEqual:gRuntime.runAccountID] &&
        [previous[@"operation"] isEqual:operation] && [previous[@"userID"] isEqual:userID] &&
        [previous[@"commentID"] isEqual:commentID] && [previous[@"noteID"] isEqual:noteID]) operationID=previous[@"operationID"];
    BOOL targetMatched=gRuntime.selectedCandidateKey.length && userID.length && [userID isEqual:gRuntime.pendingUserID];
    XCAManualCardBinding cardBinding=XCAManualCardRejected;
    if ([operation isEqual:@"comment_card"]) {
        XCAManualIdentity selected={gRuntime.pendingUserID.UTF8String,gRuntime.pendingCommentID.UTF8String,gRuntime.pendingNoteID.UTF8String};
        cardBinding=XCAManualCardBindingForCapture(gRuntime.manualCaptureEnabled,gRuntime.selectedCandidateKey.length>0,
            selected,userID.UTF8String,commentID.UTF8String,noteID.UTF8String);
        targetMatched=cardBinding!=XCAManualCardRejected;
        if (linkNoteID.length && ![linkNoteID isEqual:gRuntime.pendingNoteID]) targetMatched=NO;
        if ([gRuntime.manualCandidateConflicts containsObject:gRuntime.pendingCommentID ?: @""]) targetMatched=NO;
    }
    NSDictionary *context = @{ @"operationID":operationID, @"operation":operation,
        @"userID":userID,@"noteID":noteID,@"commentID":commentID,@"runID":gRuntime.runID ?: @"",
        @"accountID":gRuntime.runAccountID ?: @"",@"targetMatched":@(targetMatched),
        @"selectedCommentID":gRuntime.pendingCommentID ?: @"",@"selectedNoteID":gRuntime.pendingNoteID ?: @"",
        @"noteAssociationSource":cardBinding==XCAManualCardSelectedComment ? @"explicit_bound_comment_list_row" :
            (cardBinding==XCAManualCardExactNote ? @"native_card_note_id" : @"not_matched") };
    if (gRuntime.sendOperations.count < 512) for (NSString *key in keys) {
        id existing = gRuntime.sendOperations[key];
        // Repeated/placeholder message IDs cannot choose an operation safely.
        if ([existing isKindOfClass:NSDictionary.class] && [existing[@"operationID"] isEqual:operationID]) gRuntime.sendOperations[key]=context;
        else gRuntime.sendOperations[key] = existing ? (id)NSNull.null : context;
    }
    if (returned && gRuntime.messageOperations.count < 128) [gRuntime.messageOperations setObject:context forKey:returned];
    XCAEvent(gRuntime, @"send_call_snapshot", @{ @"operationID":operationID, @"operation":operation,
        @"userID":context[@"userID"], @"noteID":context[@"noteID"], @"commentID":context[@"commentID"],
        @"targetMatched":@(targetMatched), @"accountID":context[@"accountID"],
        @"selectedCommentID":context[@"selectedCommentID"],@"selectedNoteID":context[@"selectedNoteID"],
        @"nativeCardLinkNoteID":linkNoteID ?: @"",
        @"noteAssociationSource":context[@"noteAssociationSource"],@"nativeCardNoteIDPresent":@(noteID.length>0),
        @"messageKeys":keys, @"messageSnapshot":message, @"targetSnapshot":target, @"cardSnapshot":cardSnapshot,
        @"resultConfirmed":@NO });
    if (gRuntime.manualCaptureEnabled && targetMatched) {
        gRuntime.diag[[operation stringByAppendingString:@"Submitted"]]=@YES;
        if ([operation isEqual:@"comment_card"]) gRuntime.diag[@"commentCardSendObserved"]=@YES;
        XCAChanged(gRuntime);
    }
}

static NSDictionary *XCAOperationForMessage(id message, NSDictionary *snapshot) {
    NSDictionary *found = [gRuntime.messageOperations objectForKey:message];
    for (NSString *key in XCAMessageKeys(snapshot)) {
        id candidate = gRuntime.sendOperations[key];
        if (candidate == NSNull.null) return nil;
        if (![candidate isKindOfClass:NSDictionary.class]) continue;
        if (found && ![found[@"operationID"] isEqualToString:candidate[@"operationID"]]) return nil;
        found = candidate;
    }
    NSString *receiver = XCAString(XCAField(snapshot, @"receiver_id"), 128);
    NSString *sender = XCAString(XCAField(snapshot, @"sender_id"), 128);
    if (!found || !XCAManualResultBindingValid([found[@"runID"] isEqual:gRuntime.runID],
        [found[@"accountID"] isEqual:gRuntime.runAccountID] && [found[@"accountID"] isEqual:XCAAccountID()],
        sender.length && [sender isEqual:found[@"accountID"]],receiver.length && [receiver isEqual:found[@"userID"]],
        [found[@"targetMatched"] boolValue])) return nil;
    return found;
}

static BOOL XCABindManualFacts(NSDictionary *facts, NSString *source, BOOL avatarAction) {
    if (!gRuntime.manualCaptureEnabled || !XCAActive(gRuntime)) return NO;
    if (([facts[@"runID"] length] && ![facts[@"runID"] isEqual:gRuntime.runID]) ||
        ([facts[@"accountID"] length] && ![facts[@"accountID"] isEqual:gRuntime.runAccountID]) ||
        [gRuntime.manualCandidateConflicts containsObject:facts[@"commentID"] ?: @""]) {
        XCAEvent(gRuntime,@"manual_capture_target_rejected",@{@"reason":@"candidate_scope_or_identity_conflict",@"eventSource":source});
        return NO;
    }
    NSString *user=facts[@"userID"], *comment=facts[@"commentID"], *note=facts[@"noteID"];
    XCAManualIdentity incoming={user.UTF8String,comment.UTF8String,note.UTF8String};
    XCAManualIdentity current={gRuntime.pendingUserID.UTF8String,gRuntime.pendingCommentID.UTF8String,gRuntime.pendingNoteID.UTF8String};
    BOOL eligible=XCAManualTargetValid([facts[@"classification"] isEqual:@"eligible"],
        XCAWorkflowCommentFresh([facts[@"timestamp"] doubleValue],gRuntime.runStart,NSDate.date.timeIntervalSince1970),
        [facts[@"identityComplete"] boolValue],incoming);
    BOOL sameTarget=!gRuntime.pendingCommentID.length || XCAManualLockSame(current,incoming);
    if (!eligible || !sameTarget) {
        XCAEvent(gRuntime,@"manual_capture_target_rejected",@{@"reason":!eligible ? @"fresh_own_root_comment_required" : @"target_locked_to_first_selected_comment",@"facts":facts ?: @{},@"eventSource":source});
        return NO;
    }
    BOOL firstSelection=!gRuntime.pendingCommentID.length;
    gRuntime.pendingUserID=user; gRuntime.pendingCommentID=comment; gRuntime.pendingNoteID=note;
    gRuntime.pendingOwnershipVerified=YES;
    gRuntime.selectedCandidateKey=[NSString stringWithFormat:@"%@/%@",user,comment];
    gRuntime.diag[@"targetUserID"]=user; gRuntime.diag[@"targetCommentID"]=comment; gRuntime.diag[@"targetNoteID"]=note;
    if (avatarAction) gRuntime.diag[@"nativeAvatarActionObserved"]=@YES;
    if (firstSelection) {
        gRuntime.diag[@"targetSource"]=avatarAction ? @"actual_native_avatar_action" :
            ([source containsString:@"card_identity"] ? @"card_identity_auto_bind" :
                ([source isEqual:@"profile_origin_exact_identity"] ? source : @"explicit_manual_comment_selection"));
        gRuntime.diag[@"profileFollowActionObserved"]=@NO; gRuntime.diag[@"commentCardSendObserved"]=@NO;
        [XCANativeCapture.shared updateContext:@{@"runID":gRuntime.runID,@"accountID":gRuntime.runAccountID,@"runStart":@(gRuntime.runStart),@"targetUserID":user,@"commentID":comment,@"noteID":note}];
        [XCARouteCapture.shared updateContext:@{@"runID":gRuntime.runID,@"accountID":gRuntime.runAccountID,@"runStart":@(gRuntime.runStart),@"targetUserID":user,@"commentID":comment,@"noteID":note}];
        XCAEvent(gRuntime,@"candidate_selected",@{@"userID":user,@"commentID":comment,@"noteID":note,@"ownershipVerified":@YES,
            @"selectionSource":gRuntime.diag[@"targetSource"],@"eventSource":source,@"nativeAvatarActionObserved":@(avatarAction),
            @"associationEvidence":source, @"pluginInitiatedNavigation":@NO});
    }
    XCASetPhase(gRuntime,XCAAnalysisPhaseProfile,@"目标已绑定，原生动作采集中");
    return YES;
}

static NSString *XCAHexNoteIDFromCardLink(id card) {
    id rawLink=XCAObj0(card,@"link");
    if (![rawLink isKindOfClass:NSString.class] || ![rawLink length] || [rawLink length]>512) return @"";
    NSString *link=rawLink;
    if ([link rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location!=NSNotFound ||
        [link rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound) return @"";
    NSURLComponents *parts=[NSURLComponents componentsWithString:link];
    if (!XCAV16CardLinkShapeValid(parts.scheme.lowercaseString.UTF8String,parts.host.lowercaseString.UTF8String,
        parts.path.UTF8String,parts.user.length || parts.password.length || parts.port || parts.fragment.length,
        [parts.percentEncodedPath isEqual:parts.path])) return @"";
    NSString *prefix=@"/discovery.";
    NSString *note=[parts.path substringFromIndex:prefix.length];
    return note.lowercaseString;
}

static void XCAAutoBindCardIdentity(id card, id targetModel) {
    XCARuntime *runtime=gRuntime;
    if (!runtime.manualCaptureEnabled || runtime.selectedCandidateKey.length || !XCAActive(runtime) || !card) return;
    NSString *comment=XCAString(XCAObj0(card,@"commentId"),192);
    NSString *nativeNote=XCAString(XCAObj0(card,@"noteId"),192);
    NSString *linkNote=XCAHexNoteIDFromCardLink(card);
    NSString *note=nativeNote.length ? nativeNote : linkNote;
    NSString *user=XCAString(XCAObj0(targetModel,@"userId"),128) ?: XCAString(XCAObj0(targetModel,@"userid"),128);
    NSUInteger exact=0; NSDictionary *match=nil;
    for (NSDictionary *facts in runtime.manualCandidateFacts.allValues) {
        XCAManualIdentity candidate={[facts[@"userID"] UTF8String],[facts[@"commentID"] UTF8String],[facts[@"noteID"] UTF8String]};
        if (![facts[@"classification"] isEqual:@"eligible"] || ![facts[@"freshForRun"] boolValue] ||
            !XCAV16CardMatchesCandidate(candidate,user.UTF8String,comment.UTF8String,nativeNote.UTF8String,linkNote.UTF8String)) continue;
        exact++; match=facts;
    }
    if (exact == 1) {
        XCABindManualFacts(match,@"card_identity_auto_bind",NO);
        return;
    }
    XCAEvent(runtime,@"manual_capture_target_rejected",@{
        @"reason":exact ? @"ambiguous_card_identity_candidate" : @"no_exact_card_identity_candidate",
        @"eventSource":@"card_identity_auto_bind", @"candidateCount":@(exact),
        @"cardCommentID":comment ?: @"", @"cardNoteID":note ?: @"", @"cardUserID":user ?: @"",
        @"nativeNoteIDPresent":@(XCAString(XCAObj0(card,@"noteId"),192).length>0),
        @"linkNoteIDPresent":@(XCAHexNoteIDFromCardLink(card).length>0)});
}

static void XCASelectTappedCell(id cell, NSString *source) {
    if (!XCAActive(gRuntime)) return;
    id cellModel = XCAObj0(cell, @"cellModel") ?: cell;
    id raw = XCAObj0(cellModel, @"raw") ?: cellModel;
    XCAEvent(gRuntime, @"native_avatar_route_observed", @{ @"eventSource":source,
        @"argumentClass":NSStringFromClass([cell class]) ?: @"nil", @"cellModelClass":NSStringFromClass([cellModel class]) ?: @"nil",
        @"rawClass":NSStringFromClass([raw class]) ?: @"nil" });
    XCAProbeEvent(cellModel, @"interactionCell", source);
    XCAProbeEvent(raw, @"interaction", source);
    if (gRuntime.dependencyInspectionEnabled) return;
    if (gRuntime.manualCaptureEnabled) {
        NSDictionary *facts = XCAClassifyInteractionV11(raw,cellModel,gRuntime.runAccountID);
        XCABindManualFacts(facts,source,YES); return;
    }
    XCAInboxItem(raw, nil);
    NSString *user = XCAString(XCAObj0(XCAObj0(raw, @"userInfo"), @"userId"), 128);
    NSString *comment = XCAString(XCAObj0(XCAObj0(raw, @"contentInfo"), @"id"), 192);
    NSString *note = XCAString(XCAObj0(XCAObj0(raw, @"coverInfo"), @"id"), 192);
    NSString *key = [NSString stringWithFormat:@"%@/%@", user ?: @"", comment ?: @""];
    NSDictionary *candidate = gRuntime.inboxCandidates[key];
    if (!candidate || !note.length || ![candidate[@"noteID"] isEqualToString:note]) return;
    gRuntime.selectedCandidateKey = key;
    gRuntime.pendingUserID = user; gRuntime.pendingCommentID = comment; gRuntime.pendingNoteID = note;
    gRuntime.pendingOwnershipVerified = [candidate[@"ownershipVerified"] boolValue];
    gRuntime.diag[@"profileFollowActionObserved"] = @NO; gRuntime.diag[@"commentCardSendObserved"] = @NO;
    XCAEvent(gRuntime, @"candidate_selected", @{ @"userID":user, @"commentID":comment, @"noteID":note,
        @"authorID":gRuntime.noteOwners[note] ?: @"",
        @"ownershipVerified":@(gRuntime.pendingOwnershipVerified), @"eventSource":source, @"selectionSource":@"actual_native_avatar_action" });
}

static void XCARecordComment(XCARuntime *runtime, id model, NSString *noteID, NSString *ownerID) {
    if (!NSThread.isMainThread || UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        !runtime.analyzing || !noteID.length || !ownerID.length) return;
    if (!runtime.runAccountID.length || ![runtime.runAccountID isEqualToString:XCAAccountID()]) return;
    if ([runtime.conflictedNoteIDs containsObject:noteID] || XCAFilterReply(runtime, model, nil, @"comment_card", noteID, ownerID)) return;
    /* Lock this run to its first verified fresh comment until it is stopped. */
    // V6 records all fresh comments; only an actual native avatar action selects a target.
    NSDictionary *baseComment = XCACommentDictionary(model, noteID, ownerID, runtime.runStart);
    if (!baseComment) return;
    NSMutableDictionary *comment = [baseComment mutableCopy];
    NSDictionary *media = runtime.noteMedia[noteID];
    if (media) {
        comment[@"mediaKind"] = media[@"kind"] ?: @"unknown";
        comment[@"mediaSource"] = media[@"source"] ?: @"";
        if (media[@"noteType"]) comment[@"noteType"] = media[@"noteType"];
    }
    NSString *commentID = comment[@"commentID"];
    if ([runtime.seenCommentIDs containsObject:commentID]) return;
    [runtime.seenCommentIDs addObject:commentID];
    BOOL saved = [[XCAStore shared] recordComment:comment currentAccountID:comment[@"currentAccountID"]];
    if (!runtime.manualCaptureEnabled && !runtime.dependencyInspectionEnabled && !runtime.selectedCandidateKey.length && !runtime.pendingCommentID.length) {
    runtime.pendingCommentID = commentID;
    runtime.pendingUserID = comment[@"userID"];
    runtime.pendingNoteID = comment[@"noteID"];
    runtime.pendingMediaInfo = runtime.noteMedia[runtime.pendingNoteID] ?: @{ @"kind":@"unknown", @"source":@"not_observed" };
    runtime.pendingOwnershipVerified = YES;
    }
    runtime.diag[@"lastCommentID"] = commentID;
    runtime.diag[@"lastCommentUserID"] = runtime.pendingUserID ?: @"";
    XCAEvent(runtime, @"comment_observed", @{ @"commentID":commentID, @"noteID":comment[@"noteID"], @"userID":comment[@"userID"], @"saved":@(saved), @"freshByModelTime":@YES,
        @"mediaKind":comment[@"mediaKind"] ?: comment[@"commentMediaKind"] ?: @"text", @"commentImageCount":comment[@"commentImageCount"] ?: @0,
        @"commentVideoCount":comment[@"commentVideoCount"] ?: @0 });
    XCASetPhase(runtime, XCAAnalysisPhaseProfile, @"已发现新评论，请点评论者头像进入主页");
}

static void XCAInboxItem(id item, id mappedComment) {
    XCARuntime *runtime = gRuntime;
    if (!NSThread.isMainThread || !runtime.analyzing || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    /* The red-dot screen wraps the actual InteractMessageModel in
       InteractMessageCellModel.raw. Do not require an exact class here: Swift
       can vend a private subclass and the stable contract is the selectors. */
    if (!item || !XCAInt64_0(item, @"timestamp") || !XCAObj0(item, @"userInfo")) return;
    NSTimeInterval stamp = XCATimeSeconds(XCAInt64_0(item, @"timestamp"));
    if (!stamp || stamp + 5.0 < runtime.runStart || stamp > NSDate.date.timeIntervalSince1970 + 300.0) return;
    if (XCAFilterReply(runtime, mappedComment, item, @"interact_inbox", nil, nil)) return;
    NSString *userID = XCAString(XCAObj0(XCAObj0(item, @"userInfo"), @"userId"), 128);
    NSString *commentID = XCAString(XCAObj0(mappedComment, @"commentId"), 192);
    if (!commentID.length) commentID = XCAString(XCAObj0(XCAObj0(item, @"contentInfo"), @"id"), 192);
    NSString *noteID = XCAString(XCAObj0(XCAObj0(item, @"coverInfo"), @"id"), 192);
    id forwardNote = XCAObj0(mappedComment, @"forwardToNote");
    XCARecordMediaContext(runtime, noteID, forwardNote, @"interact_inbox", NO);
    if (!userID.length || !commentID.length || [userID isEqualToString:runtime.runAccountID]) return;
    NSString *key = [NSString stringWithFormat:@"%@/%@", userID, commentID];
    if ([runtime.filteredCandidateKeys containsObject:key]) return;
    if (runtime.inboxCandidates[key]) return;
    NSString *nickname = XCAString(XCAObj0(XCAObj0(item, @"userInfo"), @"nickname"), 256) ?: @"";
    NSString *content = XCAString(XCAObj0(XCAObj0(item, @"descInfo"), @"content"), 4096) ?: @"";
    NSString *cachedOwner = noteID.length ? runtime.noteOwners[noteID] : nil;
    BOOL ownerVerified = noteID.length && [cachedOwner isEqualToString:runtime.runAccountID] && [cachedOwner isEqualToString:XCAAccountID()] &&
        ![runtime.conflictedNoteIDs containsObject:noteID];
    NSDictionary *media = noteID.length ? runtime.noteMedia[noteID] : nil;
    NSMutableDictionary *candidateMutable = [@{ @"userID":userID, @"commentID":commentID, @"noteID":noteID ?: @"",
        @"timestamp":@(stamp), @"ownershipVerified":@(ownerVerified), @"mappedComment":@(mappedComment != nil),
        @"nickname":nickname, @"textLength":@(content.length) } mutableCopy];
    if (media) {
        candidateMutable[@"mediaKind"] = media[@"kind"] ?: @"unknown";
        candidateMutable[@"mediaSource"] = media[@"source"] ?: @"";
        if (media[@"noteType"]) candidateMutable[@"noteType"] = media[@"noteType"];
    }
    NSDictionary *candidate = [candidateMutable copy];
    if (runtime.inboxCandidates.count < 128) runtime.inboxCandidates[key] = candidate;
    runtime.diag[@"inboxCandidateCount"] = @(runtime.inboxCandidates.count);
    XCAEvent(runtime, @"inbox_comment_candidate", candidate);
    XCAChanged(runtime);
}

static void XCAInspectInteractCell(id cell, NSString *source) {
    XCARuntime *runtime = gRuntime;
    if (!XCAActive(runtime) || !cell) return;
    id raw = XCAObj0(cell, @"raw");
    if (!raw) return;
    if (runtime.manualCaptureEnabled || runtime.dependencyInspectionEnabled || runtime.executionVerificationEnabled) {
        NSDictionary *facts=XCAClassifyInteractionV11(raw,cell,runtime.runAccountID);
        NSString *commentID=facts[@"commentID"];
        if (commentID.length) {
            NSDictionary *previous=runtime.manualCandidateFacts[commentID];
            BOOL conflictingIdentity=previous &&
                (([facts[@"userID"] length] && ![previous[@"userID"] isEqual:facts[@"userID"]]) ||
                 ([facts[@"noteID"] length] && ![previous[@"noteID"] isEqual:facts[@"noteID"]]) ||
                 [facts[@"classification"] isEqual:@"excluded"]);
            if (conflictingIdentity) {
                [runtime.manualCandidateConflicts addObject:commentID];
                XCAEvent(runtime,@"manual_capture_candidate_conflict",@{@"commentID":commentID,@"previous":previous,@"incoming":facts});
                if (runtime.executionVerificationEnabled) {
                    [XCASingleVerification.sharedVerification resetForRun:nil];
                    runtime.executionVerificationOffered=YES;
                }
                if ([runtime.pendingCommentID isEqual:commentID]) {
                    runtime.pendingUserID=nil; runtime.pendingCommentID=nil; runtime.pendingNoteID=nil;
                    runtime.selectedCandidateKey=nil; runtime.pendingOwnershipVerified=NO;
                    runtime.diag[@"targetSource"]=@"selected_candidate_invalidated";
                    for (NSString *key in @[@"profileFollowActionObserved",@"matchedFollowCallStarted",@"matchedFollowStateChangeObserved",@"comment_cardSubmitted",@"textSubmitted",@"commentCardSendObserved"]) runtime.diag[key]=@NO;
                    for (NSString *key in @[@"comment_cardAckClassification",@"textAckClassification"]) [runtime.diag removeObjectForKey:key];
                    [runtime.sendOperations removeAllObjects]; [runtime.messageOperations removeAllObjects];
                    NSDictionary *unbound=@{@"runID":runtime.runID,@"accountID":runtime.runAccountID,@"runStart":@(runtime.runStart)};
                    [XCANativeCapture.shared updateContext:unbound]; [XCARouteCapture.shared updateContext:unbound];
                }
            }
            if ([facts[@"classification"] isEqual:@"eligible"] && [facts[@"identityComplete"] boolValue] &&
                ![runtime.manualCandidateConflicts containsObject:commentID] &&
                XCAWorkflowCommentFresh([facts[@"timestamp"] doubleValue],runtime.runStart,NSDate.date.timeIntervalSince1970)) {
                if (runtime.manualCandidateFacts.count<128 || runtime.manualCandidateFacts[commentID]) {
                    NSMutableDictionary *scoped=[facts mutableCopy]; scoped[@"runID"]=runtime.runID;
                    scoped[@"accountID"]=runtime.runAccountID; scoped[@"freshForRun"]=@YES;
                    runtime.manualCandidateFacts[commentID]=scoped.copy;
                    if (runtime.executionVerificationEnabled && [scoped[@"userID"] isEqual:@"6733706a000000001d02c75e"]) {
                        NSMutableDictionary *retained=[scoped mutableCopy]; retained[@"nativeInteractionObject"]=raw;
                        retained[@"nativeCellModel"]=cell;
                        runtime.verificationRows[commentID]=retained.copy;
                    }
                }
            } else {
                [runtime.manualCandidateFacts removeObjectForKey:commentID];
                [runtime.verificationRows removeObjectForKey:commentID];
                for (NSString *userKey in runtime.dependencyPlans.allKeys) {
                    if ([runtime.dependencyPlans[userKey][@"commentID"] isEqual:commentID]) {
                        [runtime.dependencyPlans removeObjectForKey:userKey];
                        XCAEvent(runtime,@"native_dependency_plan_invalidated",@{@"commentID":commentID,@"userID":userKey,
                            @"reason":@"candidate_no_longer_eligible_or_identity_conflict"});
                    }
                }
            }
            [XCANativeCapture.shared updateCandidateFacts:runtime.manualCandidateFacts.allValues];
            if (runtime.dependencyInspectionEnabled && runtime.manualCandidateFacts[commentID]) {
                @try { XCAInspectCandidateDependencies(runtime,runtime.manualCandidateFacts[commentID],raw,cell); }
                @catch (__unused NSException *exception) {
                    XCAEvent(runtime,@"observation_error",@{@"source":@"native_dependency_probe",@"commentID":commentID});
                }
            }
        }
        NSString *key=[NSString stringWithFormat:@"manual/%@/%@/%@",facts[@"commentID"] ?: @"",facts[@"classification"] ?: @"",facts[@"reason"] ?: @""];
        if (![runtime.ingressIdentityKeys containsObject:key] && runtime.ingressIdentityKeys.count<512) {
            [runtime.ingressIdentityKeys addObject:key];
            NSMutableDictionary *detail=[facts mutableCopy];
            detail[@"freshForRun"]=@(XCAWorkflowCommentFresh([facts[@"timestamp"] doubleValue],runtime.runStart,NSDate.date.timeIntervalSince1970));
            XCAEvent(runtime,@"workflow_comment_classified",detail);
        }
    }
    [XCAWorkflowV11.shared observeInteraction:raw cellModel:cell at:NSDate.date.timeIntervalSince1970];
    NSString *userID = XCAString(XCAObj0(cell, @"userId"), 128);
    if (!userID.length) userID = XCAString(XCAObj0(XCAObj0(raw, @"userInfo"), @"userId"), 128);
    NSString *className = NSStringFromClass([raw class]) ?: @"";
    NSString *commentID = XCAString(XCAObj0(XCAObj0(raw, @"contentInfo"), @"id"), 192);
    NSString *noteID = XCAString(XCAObj0(XCAObj0(raw, @"coverInfo"), @"id"), 192);
    NSString *text = XCAString(XCAObj0(XCAObj0(raw, @"descInfo"), @"content"), 4096) ?: @"";
    XCAEvent(runtime, @"interact_cell_observed", @{ @"source":source ?: @"", @"cellClass":NSStringFromClass([cell class]) ?: @"",
        @"rawClass":className, @"userID":userID ?: @"", @"commentID":commentID ?: @"", @"noteID":noteID ?: @"",
        @"textLength":@(text.length), @"hasUserInfo":@(XCAObj0(raw, @"userInfo") != nil), @"hasContentInfo":@(XCAObj0(raw, @"contentInfo") != nil) });
    XCAProbeEvent(raw, @"interaction", source ?: @"interact_cell");
    XCAInboxItem(raw, nil); // Observe mapping only when the host naturally calls it.
    XCAChanged(runtime);
}

static void XCAInspectCandidateDependencies(XCARuntime *runtime, NSDictionary *facts, id raw, id cell) {
    if (!runtime.dependencyInspectionEnabled || !XCAActive(runtime)) return;
    NSString *user=facts[@"userID"], *comment=facts[@"commentID"], *note=facts[@"noteID"];
    if (!user.length || !comment.length || !note.length ||
        [runtime.manualCandidateConflicts containsObject:comment]) return;
    NSDictionary *previous=runtime.dependencyPlans[user];
    if (previous) {
        double oldTime=[previous[@"timestamp"] doubleValue], newTime=[facts[@"timestamp"] doubleValue];
        if (oldTime>newTime || (oldTime==newTime && [previous[@"commentID"] compare:comment]==NSOrderedDescending)) return;
    }
    NSMutableDictionary *inputFacts=[facts mutableCopy];
    if (raw) inputFacts[@"nativeInteractionObject"]=raw;
    if (cell) inputFacts[@"nativeCellModel"]=cell;
    NSDictionary *snapshot=[XCADependencyProbe.sharedProbe inspectCandidate:inputFacts runContext:
        @{@"runID":runtime.runID,@"accountID":runtime.runAccountID,@"runStart":@(runtime.runStart)}];
    if (!XCAActive(runtime)) return;
    if (![snapshot[@"probeAccepted"] boolValue]) {
        NSString *reason=snapshot[@"reason"] ?: @"probe_returned_no_result";
        NSString *key=[NSString stringWithFormat:@"dependency_rejected/%@/%@",comment,reason];
        if (![runtime.probeKeys containsObject:key] && runtime.probeKeys.count<512) {
            [runtime.probeKeys addObject:key];
            XCAEvent(runtime,@"native_dependency_probe_rejected",@{@"userID":user,@"commentID":comment,@"noteID":note,@"reason":reason});
        }
        runtime.diag[@"lastDependencyProbeRejection"]=reason; XCAChanged(runtime); return;
    }
    NSDictionary *calibration=@{};
    if ([runtime.analysisScenario isEqual:@"native_card_calibration"]) {
        runtime.cardConstructionProbeActive=YES;
        @try {
            calibration=[XCACardCalibration.sharedCalibration inspectCandidate:facts nativeInteraction:raw runContext:
                @{@"runID":runtime.runID,@"accountID":runtime.runAccountID,@"runStart":@(runtime.runStart)}] ?: @{};
        } @finally { runtime.cardConstructionProbeActive=NO; }
    }
    XCADryRunInput input={0};
    input.candidate=(XCAManualIdentity){user.UTF8String,comment.UTF8String,note.UTF8String};
    input.candidateAccountID=[facts[@"accountID"] UTF8String]; input.currentAccountID=runtime.runAccountID.UTF8String;
    input.candidateRunID=[facts[@"runID"] UTF8String]; input.currentRunID=runtime.runID.UTF8String;
    input.eligible=[facts[@"classification"] isEqual:@"eligible"];
    input.fresh=XCAWorkflowCommentFresh([facts[@"timestamp"] doubleValue],runtime.runStart,NSDate.date.timeIntervalSince1970);
    input.ownRoot=[facts[@"ownershipVerified"] boolValue] && [facts[@"firstLevelVerified"] boolValue];
    input.foreground=YES;
    input.followUserID=user.UTF8String; input.followAccountID=runtime.runAccountID.UTF8String; input.followRunID=runtime.runID.UTF8String;
    input.followBefore=[snapshot[@"followStateKnown"] boolValue] ?
        ([snapshot[@"followed"] boolValue] ? XCADryRunFollowed : XCADryRunNotFollowed) : XCADryRunFollowUnknown;
    input.followAfter=XCADryRunFollowUnknown; input.followResult=XCADryRunFollowResultNone;
    input.explicitFollowEntryObserved=[snapshot[@"explicitFollowEntryAvailable"] boolValue];
    input.chatAvailable=[snapshot[@"chatExists"] boolValue] && [snapshot[@"chatUserModelAvailable"] boolValue] &&
        [snapshot[@"chatAccountCorrect"] boolValue];
    input.chatUserID=[snapshot[@"chatUserID"] UTF8String]; input.chatOwnerAccountID=[snapshot[@"chatOwnerAccountID"] UTF8String];
    input.chatGroupKnown=[snapshot[@"chatIsGroupKnown"] boolValue]; input.chatIsGroup=[snapshot[@"chatIsGroup"] boolValue];
    input.cardCommentID=[snapshot[@"cardCommentID"] UTF8String]; input.cardNoteID=[snapshot[@"cardNoteID"] UTF8String];
    input.cardLinkNoteID=[snapshot[@"cardLinkNoteID"] UTF8String];
    input.cardEntryObserved=[snapshot[@"cardSendEntryAvailable"] boolValue];
    input.textEntryObserved=[snapshot[@"textSendEntryAvailable"] boolValue];
    input.cardTemplatePresent=[snapshot[@"cardFieldsComplete"] boolValue] || [calibration[@"nativeSerializationIdentityVerified"] boolValue];
    input.textTemplatePresent=XCAStore.shared.templates.count>0;
    XCADryRunPlan plan=XCADryRunEvaluate(input);
    NSDictionary *detail=@{@"runID":runtime.runID,@"accountID":runtime.runAccountID,@"userID":user,@"commentID":comment,@"noteID":note,
        @"timestamp":facts[@"timestamp"],@"candidateAccepted":@(plan.candidateAccepted),
        @"followDecision":[NSString stringWithUTF8String:XCADryRunFollowDecisionName(plan.followDecision)],
        @"sendDecision":[NSString stringWithUTF8String:XCADryRunSendDecisionName(plan.sendDecision)],
        @"chatDependency":[NSString stringWithUTF8String:XCADryRunChatDependencyName(plan.chatDependency)],
        @"cardIdentitySource":[NSString stringWithUTF8String:XCADryRunCardIdentitySourceName(plan.cardIdentitySource)],
        @"reasonMask":@(plan.reasons),@"probe":snapshot,@"cardCalibration":calibration,
        @"configuredTextTemplateCount":@(XCAStore.shared.templates.count),@"cardTransportVerified":@NO,
        @"entryEvidence":@"runtime_method_abi_availability_only",
        @"followResultObserved":@NO,@"wouldBeFollowSelector":plan.wouldBeFollowSelector ? [NSString stringWithUTF8String:plan.wouldBeFollowSelector] : @"",
        @"wouldBeCardSelector":plan.wouldBeCardSelector ? [NSString stringWithUTF8String:plan.wouldBeCardSelector] : @"",
        @"wouldBeTextSelector":plan.wouldBeTextSelector ? [NSString stringWithUTF8String:plan.wouldBeTextSelector] : @"",
        @"planOnly":@YES,@"followOrSendInvoked":@NO,@"profileOrChatOpenedByProbe":@NO,@"recipientDeliveryProven":@NO};
    if ([previous isEqual:detail]) return;
    runtime.dependencyPlans[user]=detail;
    XCAEvent(runtime,@"native_dependency_dry_run_plan",detail);
    XCAChanged(runtime);
}

static id XCAInteractCellForRow(id self, SEL selector, NSInteger row) {
    id cell = gInteractCellForRow ? gInteractCellForRow(self, selector, row) : nil;
    XCAObserveInteractionSection(self, cell);
    XCAInspectInteractCell(cell, @"section_cellForRow");
    return cell;
}

static id XCAInteractObjectAtIndex(id self, SEL selector, NSInteger index) {
    id item = gInteractObjectAtIndex ? gInteractObjectAtIndex(self, selector, index) : nil;
    XCAInspectInteractCell(item, @"interact_objectAtIndex");
    return item;
}

static id XCAInteractCellRaw(id self, SEL selector) {
    id raw = gInteractCellRaw ? gInteractCellRaw(self, selector) : nil;
    @try { XCAListCalibrationExternalV23(XCAAICapture(), self, raw,
        @"InteractMessageCellModel.raw", @"modelCount", nil); }
    @catch (__unused NSException *exception) {}
    if (raw) XCAInboxItem(raw, nil);
    return raw;
}

static void XCAInteractCellSetRaw(id self, SEL selector, id raw) {
    if (gInteractCellSetRaw) gInteractCellSetRaw(self, selector, raw);
    @try { XCAListCalibrationExternalV23(XCAAICapture(), self, raw,
        @"InteractMessageCellModel.setRaw:", @"modelCount", nil); }
    @catch (__unused NSException *exception) {}
    XCAInboxItem(raw, nil);
}

static void XCAInteractAvatarTap(id self, SEL selector, id cell) {
    XCASelectTappedCell(cell, @"avatar_tap");
    if (gInteractAvatar) gInteractAvatar(self, selector, cell);
    XCAInspectInteractCell(cell, @"avatar_tap");
}

static void XCAInteractAvatarTapV2(id self, SEL selector, id cell) {
    XCASelectTappedCell(cell, @"avatar_tap_v2");
    if (gInteractAvatarV2) gInteractAvatarV2(self, selector, cell);
    XCAInspectInteractCell(cell, @"avatar_tap_v2");
}

static void XCAInteractBehaviorAvatar(id self, SEL selector, id cell) {
    /* This is the message-center path used by the live "评论和@" screen.
       Observe the cell before navigation so the profile can be matched to it. */
    XCASelectTappedCell(cell, @"behavior_avatar_tap");
    XCAInspectInteractCell(cell, @"behavior_avatar_tap");
    if (gInteractBehaviorAvatar) gInteractBehaviorAvatar(self, selector, cell);
}

static void XCAInteractBasicSetCellModel(id self, SEL selector, id model) {
    if (gInteractBasicSetCellModel) gInteractBasicSetCellModel(self, selector, model);
    @try { XCAListCalibrationExternalV23(XCAAICapture(), self, model,
        @"InteractBasicTCell.setCellModel:", @"modelCount", nil); }
    @catch (__unused NSException *exception) {}
    XCAInspectInteractCell(model, @"basic_cellModel");
}

static void XCAInteractBasicSetup(id self, SEL selector, id model, NSInteger index) {
    if (gInteractBasicSetup) gInteractBasicSetup(self, selector, model, index);
    @try { XCAListCalibrationExternalV23(XCAAICapture(), self, model,
        @"InteractBasicTCell.setupWith:at:", @"modelCount", @{ @"rowIndex":@(index) }); }
    @catch (__unused NSException *exception) {}
    XCAInspectInteractCell(model, @"basic_setupWith");
}

static void XCAInteractCommonSetup(id self, SEL selector, id model, NSInteger index) {
    if (gInteractCommonSetup) gInteractCommonSetup(self, selector, model, index);
    @try { XCAListCalibrationExternalV23(XCAAICapture(), self, model,
        @"InteractCommonTCell.setupWith:at:", @"modelCount", @{ @"rowIndex":@(index) }); }
    @catch (__unused NSException *exception) {}
    XCAInspectInteractCell(model, @"common_setupWith");
}

static void XCAInboxData(id self, SEL selector, id items) {
    if (gInboxData) gInboxData(self, selector, items);
    if (![items isKindOfClass:NSArray.class]) return;
    if (!NSThread.isMainThread) {
        NSArray *snapshot = [items copy];
        NSTimeInterval observedAt = NSDate.date.timeIntervalSince1970;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!gRuntime.analyzing || gRuntime.runStart > observedAt) return;
            NSUInteger count = 0;
            for (id item in snapshot) { XCAInboxItem(item, nil); if (++count >= 128) break; }
        });
        return;
    }
    NSUInteger count = 0;
    for (id item in items) { XCAInboxItem(item, nil); if (++count >= 128) break; }
}

static void XCAInteractInboxData(id self, SEL selector, id items) {
    if (gInteractInboxData) gInteractInboxData(self, selector, items);
    if (![items isKindOfClass:NSArray.class]) return;
    NSArray *snapshot = [items copy];
    NSTimeInterval observedAt = NSDate.date.timeIntervalSince1970;
    void (^observe)(void) = ^{
        if (!gRuntime.analyzing || gRuntime.runStart > observedAt) return;
        NSUInteger count = 0;
        for (id item in snapshot) {
            if (XCAObj0(item, @"raw")) XCAInspectInteractCell(item, @"interact_dataArray");
            else XCAInboxItem(item, nil);
            if (++count >= 128) break;
        }
    };
    if (NSThread.isMainThread) observe();
    else dispatch_async(dispatch_get_main_queue(), observe);
}

static id XCAMapContent(id self, SEL selector) {
    id comment = gMapContent ? gMapContent(self, selector) : nil;
    @try { XCAListCalibrationExternalV23(XCAAICapture(), self, comment,
        @"InteractMessageModel.mapContentToPHNoteComment", @"modelCount", nil); }
    @catch (__unused NSException *exception) {}
    [XCANativeCapture.shared observeMappedComment:comment interaction:self source:@"InteractMessageModel.mapContentToPHNoteComment"];
    XCAInboxItem(self, comment);
    return comment;
}

static void XCASetDataModel(id self, SEL selector, id model) {
    if (gSetDataModel) gSetDataModel(self, selector, model);
    XCARuntime *runtime = gRuntime;
    if (!NSThread.isMainThread || !runtime.analyzing || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *noteID = XCAString(XCAObj0(self, @"noteId"), 192);
    NSString *ownerID = XCAString(XCAObj0(self, @"noteAuthorId"), 128);
    id dataModel = XCAObj0(model, @"dataModel") ?: model;
    id subject = XCAObj0(dataModel, @"subjectInfo");
    noteID = XCAString(XCAObj0(subject, @"noteId"), 192) ?: noteID;
    ownerID = XCAString(XCAObj0(subject, @"authorId"), 128) ?: ownerID;
    if (!ownerID.length) ownerID = XCAString(XCAObj0(subject, @"noteUserId"), 128);
    if (noteID.length) runtime.contextNoteID = noteID;
    if (ownerID.length) runtime.contextOwnerID = ownerID;
    id baseNote = XCAObj0(model, @"baseNote") ?: XCAObj0(dataModel, @"baseNote");
    XCARecordMediaContext(runtime, noteID, baseNote, @"ModernCommentCardStateModel.setDataModel:", NO);
    XCARecordComment(runtime, model, noteID, ownerID);
}

static id XCAGetDataModel(id self, SEL selector) {
    id result = gGetDataModel ? gGetDataModel(self, selector) : nil;
    if (!NSThread.isMainThread || !gRuntime.analyzing || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return result;
    NSString *noteID = XCAString(XCAObj0(self, @"noteId"), 192);
    NSString *ownerID = XCAString(XCAObj0(self, @"noteAuthorId"), 128);
    id subject = XCAObj0(result, @"subjectInfo");
    NSString *subjectNoteID = XCAString(XCAObj0(subject, @"noteId"), 192);
    NSString *subjectOwner = XCAString(XCAObj0(subject, @"authorId"), 128) ?: XCAString(XCAObj0(subject, @"noteUserId"), 128);
    if (subjectNoteID.length) {
        if (noteID.length && ![noteID isEqualToString:subjectNoteID]) return result;
        noteID = subjectNoteID;
    }
    if (subjectOwner.length) {
        if (ownerID.length && ![ownerID isEqualToString:subjectOwner]) return result;
        ownerID = subjectOwner;
    }
    id baseNote = XCAObj0(result, @"baseNote");
    XCARecordMediaContext(gRuntime, noteID, baseNote, @"ModernCommentCardStateModel.dataModel", NO);
    XCARecordComment(gRuntime, result, noteID, ownerID);
    return result;
}

static void XCACommentAppear(id self, SEL selector, BOOL animated) {
    if (gCommentAppear) gCommentAppear(self, selector, animated);
    if (!gRuntime.analyzing || !XCAIsVisibleController(self)) return;
    gRuntime.diag[@"commentPageVisible"] = @YES;
    XCAEvent(gRuntime, @"comment_page_visible", @{ @"class":NSStringFromClass([self class]) });
    XCAChanged(gRuntime);
}

static BOOL XCACommentBarIsFromVideoNote(id self, SEL selector) {
    BOOL result = gCommentBarIsFromVideoNote ? gCommentBarIsFromVideoNote(self, selector) : NO;
    XCARuntime *runtime = gRuntime;
    if (result && runtime.analyzing && NSThread.isMainThread &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        NSString *noteID = XCAString(XCAObj0(self, @"noteId"), 192);
        if (noteID.length) XCARecordMediaContext(runtime, noteID, nil, @"XYCommentBar.isFromVideoNote", YES);
        else {
            NSString *key = @"unbound_comment_bar_video";
            if (![runtime.mediaObservationKeys containsObject:key]) {
                [runtime.mediaObservationKeys addObject:key];
                XCAEvent(runtime, @"media_unbound_flag_observed", @{ @"isVideoNote":@YES,
                    @"source":@"XYCommentBar.isFromVideoNote", @"boundToNote":@NO });
            }
        }
    }
    return result;
}

static void XCAProfileAppear(id self, SEL selector, BOOL animated) {
    if (gProfileAppear) gProfileAppear(self, selector, animated);
    XCARuntime *runtime = gRuntime;
    if (!runtime.analyzing || !XCAIsVisibleController(self)) return;
    if (![runtime.runAccountID isEqualToString:XCAAccountID()]) return;
    NSString *profileID = XCAString(XCAObj0(self, @"userId"), 128);
    NSString *fromNote = XCAString(XCAObj0(self, @"fromNoteID"), 192);
    id associatedComment = XCAObj0(self, @"associateNoteComment");
    NSString *originComment = XCAString(associatedComment, 192);
    if (!originComment.length) originComment = XCAString(XCAObj0(associatedComment, @"commentId"), 192);
    if (!runtime.manualCaptureEnabled && !runtime.dependencyInspectionEnabled && !runtime.pendingUserID.length && profileID.length) {
        NSDictionary *selected = nil;
        NSUInteger matches = 0;
        for (NSDictionary *candidate in runtime.inboxCandidates.allValues) {
            if (![candidate[@"userID"] isEqualToString:profileID]) continue;
            if (originComment.length && ![candidate[@"commentID"] isEqualToString:originComment]) continue;
            if (fromNote.length && [candidate[@"noteID"] length] && ![candidate[@"noteID"] isEqualToString:fromNote]) continue;
            selected = candidate;
            matches++;
        }
        if (matches == 1) {
            runtime.pendingUserID = profileID;
            runtime.pendingCommentID = selected[@"commentID"];
            runtime.pendingNoteID = fromNote.length ? fromNote : selected[@"noteID"];
            runtime.pendingOwnershipVerified = [selected[@"ownershipVerified"] boolValue];
            runtime.pendingMediaInfo = runtime.noteMedia[runtime.pendingNoteID] ?: @{ @"kind":@"unknown", @"source":@"not_observed" };
            runtime.diag[@"ownershipVerified"] = @(runtime.pendingOwnershipVerified);
            runtime.diag[@"targetSource"] = @"fresh_inbox_candidate_matched_to_visible_profile";
        } else if (matches > 1) {
            XCAEvent(runtime, @"analysis_incomplete", @{ @"reason":@"ambiguous_inbox_candidates", @"userID":profileID, @"count":@(matches) });
            return;
        }
    }
    if (!profileID.length || ![profileID isEqualToString:runtime.pendingUserID]) return;
    if (runtime.pendingNoteID.length && fromNote.length && ![runtime.pendingNoteID isEqualToString:fromNote]) return;
    runtime.profileUserID = profileID;
    runtime.diag[@"profileUserID"] = profileID;
    runtime.pendingMediaInfo = runtime.noteMedia[runtime.pendingNoteID] ?: runtime.pendingMediaInfo;
    if (runtime.pendingNoteID.length && runtime.pendingMediaInfo) XCARefreshMediaAssociations(runtime, runtime.pendingNoteID, runtime.pendingMediaInfo);
    NSDictionary *profileMedia = runtime.noteMedia[runtime.pendingNoteID] ?: runtime.pendingMediaInfo;
    XCAEvent(runtime, @"profile_observed", @{ @"userID":profileID, @"fromNoteID":fromNote ?: @"", @"ownershipVerified":@(runtime.pendingOwnershipVerified),
        @"mediaKind":profileMedia[@"kind"] ?: @"unknown" });
    if (runtime.phase < XCAAnalysisPhaseChat) XCASetPhase(runtime, XCAAnalysisPhaseChat, @"主页用户已匹配，请手动关注，再进入私信");
}

static void XCAChatAppear(id self, SEL selector, BOOL animated) {
    if (gChatAppear) gChatAppear(self, selector, animated);
    XCARuntime *runtime = gRuntime;
    if (!runtime.analyzing || !XCAIsVisibleController(self) || runtime.phase < XCAAnalysisPhaseChat) return;
    id chatModel = XCAObj0(self, @"chatModel");
    NSString *receiver = XCAString(XCAObj0(chatModel, @"userId"), 128);
    if (!receiver.length) receiver = XCAString(XCAObj0(XCAObj0(self, @"chatUserModel"), @"userId"), 128);
    NSString *owner = XCAString(XCAObj0(chatModel, @"ownerUserId"), 128);
    NSString *account = XCAAccountID();
    if (!receiver.length || ![NSStringFromClass([self class]) isEqualToString:@"XYPMChatViewController"] ||
        ![receiver isEqualToString:runtime.pendingUserID] ||
        XCABool_0(chatModel, @"isGroup") || !owner.length || ![owner isEqualToString:account]) return;
    if (![owner isEqualToString:runtime.runAccountID]) return;
    runtime.chatUserID = receiver;
    runtime.diag[@"chatReceiverID"] = receiver;
    NSDictionary *chatMedia = runtime.noteMedia[runtime.pendingNoteID] ?: runtime.pendingMediaInfo;
    XCAEvent(runtime, @"private_chat_observed", @{ @"userID":receiver,
        @"mediaKind":chatMedia[@"kind"] ?: @"unknown" });
    XCASetPhase(runtime, XCAAnalysisPhaseSend, @"私信已验证，请手动发送一条文字");
}

static void XCAChatPreload(id self, SEL selector, id noteIDValue, id authIDValue, id completion) {
    if (gChatPreload) gChatPreload(self, selector, noteIDValue, authIDValue, completion);
    XCARuntime *runtime = gRuntime;
    if (!runtime.analyzing || !NSThread.isMainThread || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *noteID = XCAString(noteIDValue, 192);
    NSString *authID = XCAString(authIDValue, 128);
    BOOL noteMatched = noteID.length && runtime.pendingNoteID.length && [noteID isEqualToString:runtime.pendingNoteID];
    XCAEvent(runtime, @"chat_preload_observed", @{ @"noteID":noteID ?: @"", @"authID":authID ?: @"",
        @"noteMatched":@(noteMatched), @"pendingUserID":runtime.pendingUserID ?: @"", @"class":NSStringFromClass([self class]) ?: @"" });
    XCAChanged(runtime);
}

static void XCAChatSetModel(id self, SEL selector, id model) {
    if (gChatSetModel) gChatSetModel(self, selector, model);
    XCARuntime *runtime = gRuntime;
    if (!runtime.analyzing || !NSThread.isMainThread || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *receiver = XCAString(XCAObj0(model, @"userId"), 128);
    if (!receiver.length) receiver = XCAString(XCAObj0(model, @"receiverId"), 128);
    if (!receiver.length) receiver = XCAString(XCAObj0(self, @"chatTargetId"), 128);
    NSString *owner = XCAString(XCAObj0(model, @"ownerUserId"), 128);
    BOOL matched = receiver.length && runtime.pendingUserID.length && [receiver isEqualToString:runtime.pendingUserID];
    BOOL ownerMatched = owner.length && [owner isEqualToString:runtime.runAccountID] && [owner isEqualToString:XCAAccountID()];
    BOOL visible = XCAIsVisibleController(self);
    if (!matched) return;
    XCAEvent(runtime, @"chat_model_observed", @{ @"userID":receiver, @"ownerMatched":@(ownerMatched), @"ownerKnown":@(owner.length > 0),
        @"targetMatched":@(matched), @"visibleController":@(visible), @"modelClass":NSStringFromClass([model class]) ?: @"",
        @"mediaKind":(runtime.noteMedia[runtime.pendingNoteID] ?: runtime.pendingMediaInfo)[@"kind"] ?: @"unknown" });
    XCAChanged(runtime);
}

static void XCARecordRouteUserID(id self, id value) {
    XCARuntime *runtime = gRuntime;
    if (!runtime.analyzing || !NSThread.isMainThread || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *userID = XCAString(value, 128);
    BOOL matched = userID.length && runtime.pendingUserID.length && [userID isEqualToString:runtime.pendingUserID];
    XCAEvent(runtime, @"chat_route_context_observed", @{ @"userID":userID ?: @"", @"targetMatched":@(matched),
        @"class":NSStringFromClass([self class]) ?: @"" });
    XCAChanged(runtime);
}

static void XCARouteSetUserID(id self, SEL selector, id value) {
    if (gRouteSetUserID) gRouteSetUserID(self, selector, value);
    XCARecordRouteUserID(self, value);
}

static void XCARouterSetUserID(id self, SEL selector, id value) {
    if (gRouterSetUserID) gRouterSetUserID(self, selector, value);
    XCARecordRouteUserID(self, value);
}

static void XCARouterSetTargetID(id self, SEL selector, id value) {
    if (gRouterSetTargetID) gRouterSetTargetID(self, selector, value);
    XCARecordRouteUserID(self, value);
}

static id XCARouterBuildChat(id self, SEL selector, id context) {
    id result = gRouterBuildChat ? gRouterBuildChat(self, selector, context) : nil;
    XCARuntime *runtime = gRuntime;
    if (runtime.analyzing && NSThread.isMainThread && UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        NSString *userID = XCAString(XCAObj0(context, @"userId"), 128);
        if (!userID.length) userID = XCAString(XCAObj0(context, @"targetUserId"), 128);
        BOOL matched = userID.length && runtime.pendingUserID.length && [userID isEqualToString:runtime.pendingUserID];
        XCAEvent(runtime, @"chat_route_build_observed", @{ @"userID":userID ?: @"", @"targetMatched":@(matched),
            @"returnedClass":NSStringFromClass([result class]) ?: @"nil", @"class":NSStringFromClass([context class]) ?: @"" });
        XCAChanged(runtime);
    }
    return result;
}

static id XCAChatDataBufferGetChat(id self, SEL selector, id userModel) {
    NSDictionary *captureContext=[XCANativeCapture.shared captureContextForHostCall];
    id result = gChatDataBufferGetChat ? gChatDataBufferGetChat(self, selector, userModel) : nil;
    [XCANoteResolver.shared observeObject:result role:@"chatModel"];
    NSString *lookupUser=XCAString(XCAObj0(userModel,@"userId"),128) ?: XCAString(userModel,128);
    [XCANativeCapture.shared observeObject:userModel role:@"getChat_argument"];
    [XCANativeCapture.shared observeChatLookupForUserID:lookupUser ?: @"" result:result source:@"XYPMMessageDataBufferManager.getChat:" capturedContext:captureContext];
    XCARuntime *runtime = gRuntime;
    if (runtime.analyzing && NSThread.isMainThread && UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        NSString *userID = XCAString(XCAObj0(userModel, @"userId"), 128);
        if (!userID.length) userID = XCAString(userModel, 128);
        BOOL matched = userID.length && runtime.pendingUserID.length && [userID isEqualToString:runtime.pendingUserID];
        if (matched) XCAEvent(runtime, @"chat_data_lookup_observed", @{ @"userID":userID, @"targetMatched":@YES,
            @"returnedClass":NSStringFromClass([result class]) ?: @"nil" });
        if (matched) XCAChanged(runtime);
    }
    return result;
}

static void XCAChatSendText(id self, SEL selector, NSString *text, id reference) {
    if (gSendText) gSendText(self, selector, text, reference);
    XCARuntime *runtime = gRuntime;
    if (!runtime.analyzing || runtime.phase != XCAAnalysisPhaseSend || !XCAIsVisibleController(self)) return;
    id model = XCAObj0(self, @"chatModel");
    NSString *receiver = XCAString(XCAObj0(model, @"userId"), 128);
    if (!receiver.length) receiver = XCAString(XCAObj0(XCAObj0(self, @"chatUserModel"), @"userId"), 128);
    NSString *body = XCAString(text, 4096);
    NSString *owner = XCAString(XCAObj0(model, @"ownerUserId"), 128);
    if (!body.length || ![NSStringFromClass([self class]) isEqualToString:@"XYPMChatViewController"] ||
        ![receiver isEqualToString:runtime.pendingUserID] ||
        XCABool_0(model, @"isGroup") || !owner.length || ![owner isEqualToString:XCAAccountID()]) return;
    if (![owner isEqualToString:runtime.runAccountID]) return;
    runtime.diag[@"sendObserved"] = @YES;
    // Continue collecting native ACK/failure/state events until stopped.
    XCAEvent(runtime, @"manual_text_send_observed", @{ @"userID":receiver, @"textLength":@([body length]),
        @"mediaKind":runtime.pendingMediaInfo[@"kind"] ?: @"unknown", @"noteID":runtime.pendingNoteID ?: @"" });
    runtime.diag[@"ownershipVerified"] = @(runtime.pendingOwnershipVerified);
    runtime.diag[@"followStepObserved"] = runtime.diag[@"profileFollowActionObserved"] ?: @NO;
    runtime.diag[@"shareStepObserved"] = runtime.diag[@"commentCardSendObserved"] ?: @NO;
    NSMutableArray *missing = [NSMutableArray array];
    if (!runtime.pendingOwnershipVerified) [missing addObject:@"ownership"];
    if (![runtime.diag[@"profileFollowActionObserved"] boolValue]) [missing addObject:@"follow"];
    if (![runtime.diag[@"commentCardSendObserved"] boolValue]) [missing addObject:@"comment_card"];
    NSDictionary *finished = @{ @"noteID":runtime.pendingNoteID ?: @"", @"userID":receiver, @"commentID":runtime.pendingCommentID ?: @"",
        @"authorID":runtime.noteOwners[runtime.pendingNoteID ?: @""] ?: @"",
        @"mediaKind":(runtime.noteMedia[runtime.pendingNoteID] ?: runtime.pendingMediaInfo)[@"kind"] ?: @"unknown",
        @"ownershipVerified":@(runtime.pendingOwnershipVerified), @"followObserved":runtime.diag[@"profileFollowActionObserved"] ?: @NO,
        @"commentCardObserved":runtime.diag[@"commentCardSendObserved"] ?: @NO, @"textObserved":@YES,
        @"observationComplete":@(missing.count == 0), @"resultConfirmed":@NO, @"missingSteps":missing };
    XCAEvent(runtime, @"analysis_chain_observed", finished);
    XCASetPhase(runtime, XCAAnalysisPhaseSend, @"手动提交已记录，继续采集原生结果；完成测试后请停止并导出。");
}

static void XCAObserveChatServiceSend(XCARuntime *runtime, NSString *text, id chatUserModel, id reference, id returned, NSString *selectorName) {
    if (!runtime || !runtime.analyzing || !NSThread.isMainThread || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *receiver = XCAString(XCAObj0(chatUserModel, @"userId"), 128);
    if (!receiver.length) receiver = XCAString(XCAObj0(chatUserModel, @"userid"), 128);
    if (!receiver.length || !runtime.pendingUserID.length || ![receiver isEqualToString:runtime.pendingUserID]) return;
    XCAEvent(runtime, @"chat_service_send_observed", @{ @"userID":receiver, @"textLength":@(XCAString(text, 4096).length),
        @"referenceProvided":@(reference != nil), @"selector":selectorName ?: @"", @"returnClass":NSStringFromClass([returned class]) ?: @"nil",
        @"ownerKnown":@NO, @"ownerMatched":@NO,
        @"mediaKind":(runtime.noteMedia[runtime.pendingNoteID] ?: runtime.pendingMediaInfo)[@"kind"] ?: @"unknown" });
    XCAChanged(runtime);
}

static id XCAChatServiceSendText(id self, SEL selector, NSString *text, id chatUserModel) {
    NSDictionary *capture=[XCANativeCapture.shared captureSendCallForService:self selector:selector chatUserModel:chatUserModel card:nil reference:nil text:text];
    id result = gChatServiceSendText ? gChatServiceSendText(self, selector, text, chatUserModel) : nil;
    [XCANativeCapture.shared observeSendResult:result callSnapshot:capture];
    XCAObserveChatServiceSend(gRuntime, text, chatUserModel, nil, result, NSStringFromSelector(selector));
    XCARecordSend(result, @"text", chatUserModel, nil);
    return result;
}

static id XCAChatServiceSendTextReference(id self, SEL selector, NSString *text, id chatUserModel, id reference) {
    NSDictionary *capture=[XCANativeCapture.shared captureSendCallForService:self selector:selector chatUserModel:chatUserModel card:nil reference:reference text:text];
    id result = gChatServiceSendTextReference ? gChatServiceSendTextReference(self, selector, text, chatUserModel, reference) : nil;
    [XCANativeCapture.shared observeSendResult:result callSnapshot:capture];
    XCAObserveChatServiceSend(gRuntime, text, chatUserModel, reference, result, NSStringFromSelector(selector));
    XCARecordSend(result, @"text", chatUserModel, nil);
    return result;
}

static id XCAChatUserModelUserID(id self, SEL selector) {
    id result = gChatUserModelUserID ? gChatUserModelUserID(self, selector) : nil;
    XCARuntime *runtime = gRuntime;
    if (runtime.analyzing && NSThread.isMainThread && UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        NSString *userID = XCAString(result, 128);
        BOOL matched = userID.length && runtime.pendingUserID.length && [userID isEqualToString:runtime.pendingUserID];
        if (matched && ![runtime.diag[@"chatUserModelObserved"] boolValue]) {
            runtime.diag[@"chatUserModelObserved"] = @YES;
            XCAEvent(runtime, @"chat_user_model_observed", @{ @"userID":userID, @"targetMatched":@YES,
            @"selector":NSStringFromSelector(selector), @"modelClass":NSStringFromClass([self class]) ?: @"nil" });
            XCAChanged(runtime);
        }
    }
    return result;
}

/* Observe profile follow actions while preserving the host's returned signal.
   This does not subscribe to, launch, or retry that signal. */
static void XCAObserveProfileFollow(SEL selector, id user, id returned) {
    XCARuntime *runtime = gRuntime;
    BOOL observe = NSThread.isMainThread && runtime.analyzing && runtime.pendingUserID.length;
    UIViewController *top = observe ? XCATopController() : nil;
    Class profileClass = NSClassFromString(@"XYPFProfileViewController");
    NSString *profileID = XCAString(XCAObj0(top, @"userId"), 128);
    NSString *target = XCAString(XCAObj0(user, @"userid"), 128);
    if (!target.length) target = XCAString(XCAObj0(user, @"userId"), 128);
    observe = observe && profileClass && [top isKindOfClass:profileClass] && XCAIsVisibleController(top) &&
        [profileID isEqualToString:runtime.pendingUserID] &&
        [runtime.runAccountID isEqualToString:XCAAccountID()];
    if (observe) {
        BOOL matched = [target isEqualToString:profileID];
        if (matched) runtime.diag[@"profileFollowActionObserved"] = @YES;
        XCAEvent(runtime, @"profile_follow_observed", @{ @"userID":target ?: @"", @"profileUserID":profileID,
            @"selector":NSStringFromSelector(selector), @"argumentClass":NSStringFromClass([user class]) ?: @"nil",
            @"returnClass":NSStringFromClass([returned class]) ?: @"nil", @"targetMatched":@(matched), @"submitted":@YES });
        XCAChanged(runtime);
    }
}

static id XCAProfileFollow(id self, SEL selector, id user, id source, int interactionType) {
    XCAFollowCallStarting(user);
    NSDictionary *capture=[XCANativeCapture.shared captureProfileFollowCallForInteractor:self user:user selector:selector
        arguments:@{@"parentSource":source ?: NSNull.null,@"interactionType":@(interactionType)}];
    NSDictionary *before = XCAFollowBefore(user);
    id result = gFollow ? gFollow(self, selector, user, source, interactionType) : nil;
    [XCANativeCapture.shared observeProfileFollowResult:result callSnapshot:capture];
    XCAObserveProfileFollow(selector, user, result);
    XCAFollowAfter(user, result, selector, interactionType, before);
    return result;
}

static id XCAProfileFollowScene(id self, SEL selector, id user, id source, id scene, id subScene, int interactionType) {
    XCAFollowCallStarting(user);
    NSDictionary *capture=[XCANativeCapture.shared captureProfileFollowCallForInteractor:self user:user selector:selector
        arguments:@{@"parentSource":source ?: NSNull.null,@"scene":scene ?: NSNull.null,@"subScene":subScene ?: NSNull.null,@"interactionType":@(interactionType)}];
    NSDictionary *before = XCAFollowBefore(user);
    id result = gFollowScene ? gFollowScene(self, selector, user, source, scene, subScene, interactionType) : nil;
    [XCANativeCapture.shared observeProfileFollowResult:result callSnapshot:capture];
    XCAObserveProfileFollow(selector, user, result);
    XCAFollowAfter(user, result, selector, interactionType, before);
    return result;
}

static id XCAProfileFollowModules(id self, SEL selector, id user, id source, int interactionType, uint64_t modules, id from) {
    XCAFollowCallStarting(user);
    NSDictionary *capture=[XCANativeCapture.shared captureProfileFollowCallForInteractor:self user:user selector:selector
        arguments:@{@"parentSource":source ?: NSNull.null,@"interactionType":@(interactionType),@"modules":@(modules),@"source":from ?: NSNull.null}];
    NSDictionary *before = XCAFollowBefore(user);
    id result = gFollowModules ? gFollowModules(self, selector, user, source, interactionType, modules, from) : nil;
    [XCANativeCapture.shared observeProfileFollowResult:result callSnapshot:capture];
    XCAObserveProfileFollow(selector, user, result);
    XCAFollowAfter(user, result, selector, interactionType, before);
    return result;
}

static id XCAProfileFollowSceneModules(id self, SEL selector, id user, id source, id scene, id subScene, int interactionType, uint64_t modules, id from) {
    XCAFollowCallStarting(user);
    NSDictionary *capture=[XCANativeCapture.shared captureProfileFollowCallForInteractor:self user:user selector:selector
        arguments:@{@"parentSource":source ?: NSNull.null,@"scene":scene ?: NSNull.null,@"subScene":subScene ?: NSNull.null,
            @"interactionType":@(interactionType),@"modules":@(modules),@"source":from ?: NSNull.null}];
    NSDictionary *before = XCAFollowBefore(user);
    id result = gFollowSceneModules ? gFollowSceneModules(self, selector, user, source, scene, subScene, interactionType, modules, from) : nil;
    [XCANativeCapture.shared observeProfileFollowResult:result callSnapshot:capture];
    XCAObserveProfileFollow(selector, user, result);
    XCAFollowAfter(user, result, selector, interactionType, before);
    return result;
}

static void XCAObserveCommentCard(id card, id model, SEL selector, id returned) {
    XCARuntime *runtime = gRuntime;
    if (!NSThread.isMainThread || !runtime.analyzing || !runtime.pendingCommentID.length) return;
    UIViewController *visible = XCATopController();
    Class chatClass = NSClassFromString(@"XYPMChatViewController");
    if (!chatClass || ![visible isKindOfClass:chatClass] || !XCAIsVisibleController(visible)) return;
    id visibleModel = XCAObj0(visible, @"chatModel");
    NSString *receiver = XCAString(XCAObj0(model, @"userId"), 128);
    NSString *owner = XCAString(XCAObj0(model, @"ownerUserId"), 128);
    NSString *commentID = XCAString(XCAObj0(card, @"commentId"), 192);
    NSString *noteID = XCAString(XCAObj0(card, @"noteId"), 192);
    if (!noteID.length) noteID = XCAString(XCAObj0(XCAObj0(card, @"forwardToNote"), @"noteId"), 192);
    BOOL cardProvidesNoteID = noteID.length > 0;
    if (!noteID.length) noteID = runtime.pendingNoteID;
    if (!receiver.length || ![receiver isEqualToString:runtime.pendingUserID] || XCABool_0(model, @"isGroup") ||
        ![XCAString(XCAObj0(visibleModel, @"userId"), 128) isEqualToString:receiver]) return;
    BOOL ownerMatched = owner.length && [owner isEqualToString:runtime.runAccountID] && [owner isEqualToString:XCAAccountID()];
    BOOL ownershipSatisfied = runtime.manualCaptureEnabled ?
        (runtime.selectedCandidateKey.length && runtime.pendingOwnershipVerified && [runtime.runAccountID isEqual:XCAAccountID()]) :
        (ownerMatched || runtime.pendingOwnershipVerified);
    BOOL commentMatched = [commentID isEqualToString:runtime.pendingCommentID];
    BOOL noteMatched = cardProvidesNoteID && runtime.pendingNoteID.length && [noteID isEqualToString:runtime.pendingNoteID];
    BOOL matched = ownershipSatisfied && commentMatched && (!cardProvidesNoteID || noteMatched);
    NSString *linkNoteID=XCAHexNoteIDFromCardLink(card);
    if (linkNoteID.length && ![linkNoteID isEqual:runtime.pendingNoteID]) matched=NO;
    if ([runtime.manualCandidateConflicts containsObject:runtime.pendingCommentID ?: @""]) matched=NO;
    if (matched) runtime.diag[@"commentCardSendObserved"] = @YES;
    XCAEvent(runtime, @"comment_card_send_observed", @{ @"userID":receiver, @"commentID":commentID ?: @"", @"noteID":noteID ?: @"",
        @"selector":NSStringFromSelector(selector), @"submitted":@YES, @"matched":@(matched), @"ownerMatched":@(ownerMatched), @"ownershipSatisfied":@(ownershipSatisfied), @"cardProvidesNoteID":@(cardProvidesNoteID), @"ownershipVerified":@(runtime.pendingOwnershipVerified),
        @"argumentClass":NSStringFromClass([card class]) ?: @"nil", @"modelClass":NSStringFromClass([model class]) ?: @"nil", @"returnClass":NSStringFromClass([returned class]) ?: @"nil",
        @"commentMatched":@(commentMatched), @"noteMatched":@(noteMatched),
        @"mediaKind":(runtime.noteMedia[runtime.pendingNoteID] ?: runtime.pendingMediaInfo)[@"kind"] ?: @"unknown" });
    XCAChanged(runtime);
}

static id XCASendCard(id self, SEL selector, id comment, id text, id model) {
    @try { XCAAutoBindCardIdentity(comment,model); } @catch (__unused NSException *exception) { }
    NSDictionary *capture=[XCANativeCapture.shared captureSendCallForService:self selector:selector chatUserModel:model card:comment reference:nil text:text];
    [XCANoteResolver.shared observeObject:comment role:@"commentCard"];
    id result = gSendCard ? gSendCard(self, selector, comment, text, model) : nil;
    [XCANativeCapture.shared observeSendResult:result callSnapshot:capture];
    XCAObserveCommentCard(comment, model, selector, result);
    XCARecordSend(result, @"comment_card", model, comment);
    return result;
}

static id XCASendNoteCard(id self, SEL selector, id comment, id text, id model) {
    @try { XCAAutoBindCardIdentity(comment,model); } @catch (__unused NSException *exception) { }
    NSDictionary *capture=[XCANativeCapture.shared captureSendCallForService:self selector:selector chatUserModel:model card:comment reference:nil text:text];
    [XCANoteResolver.shared observeObject:comment role:@"commentCard"];
    id result = gSendNoteCard ? gSendNoteCard(self, selector, comment, text, model) : nil;
    [XCANativeCapture.shared observeSendResult:result callSnapshot:capture];
    XCAObserveCommentCard(comment, model, selector, result);
    XCARecordSend(result, @"comment_card", model, comment);
    return result;
}

static void XCAPushNotification(id self, SEL selector, id message) {
    if (gPushNotification) gPushNotification(self, selector, message);
    if (!NSThread.isMainThread) {
        NSTimeInterval at = NSDate.date.timeIntervalSince1970;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!gRuntime.analyzing || gRuntime.runStart > at || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
            NSString *className = NSStringFromClass([message class]) ?: @"";
            NSString *messageID = [className isEqualToString:@"XYIANotificationMessage"] ? XCAString(XCAObj0(message, @"messageId"), 192) : nil;
            XCAEvent(gRuntime, @"comment_arrival_candidate", @{ @"class":className, @"messageID":messageID ?: @"", @"arrivedAt":@(at), @"ownershipVerified":@NO });
        });
        return;
    }
    if (!gRuntime.analyzing || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *className = NSStringFromClass([message class]);
    if ([className isEqualToString:@"XYIANotificationMessage"]) {
        NSString *messageID = XCAString(XCAObj0(message, @"messageId"), 192);
        NSNumber *stamp = @(XCAInt64_0(message, @"timeStamp"));
        XCAEvent(gRuntime, @"comment_arrival_candidate", @{ @"class":className, @"messageID":messageID ?: @"", @"timestamp":stamp ?: @0 });
    } else XCAEvent(gRuntime, @"comment_arrival_unparsed", @{ @"class":className ?: @"" });
}

static BOOL XCAShouldProcessIngress(XCARuntime *runtime, id info, NSInteger type) {
    if (!runtime || !info) return NO;
    NSString *messageID = XCAString(XCAObj0(info, @"messageId"), 192);
    NSString *key = messageID.length ? [NSString stringWithFormat:@"%@/%ld", messageID, (long)type] :
        [NSString stringWithFormat:@"%p/%ld", info, (long)type];
    if ([runtime.seenIngressKeys containsObject:key]) return YES;
    if (runtime.seenIngressKeys.count >= 512) [runtime.seenIngressKeys removeAllObjects];
    [runtime.seenIngressKeys addObject:key];
    return YES;
}

static void XCAImmediateNotification(id self, SEL selector, id message) {
    if (gImmediateNotification) gImmediateNotification(self, selector, message);
    if (!NSThread.isMainThread) {
        NSTimeInterval at = NSDate.date.timeIntervalSince1970;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!gRuntime.analyzing || gRuntime.runStart > at || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
            XCAEvent(gRuntime, @"comment_arrival_immediate_candidate", @{ @"class":NSStringFromClass([message class]) ?: @"", @"arrivedAt":@(at), @"ownershipVerified":@NO });
        });
        return;
    }
    if (!gRuntime.analyzing || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *className = NSStringFromClass([message class]);
    XCAEvent(gRuntime, @"comment_arrival_immediate_candidate", @{ @"class":className ?: @"" });
}

static void XCAObserveMessageCenter(id center, NSInteger type, NSTimeInterval observedAt) {
    XCARuntime *runtime = gRuntime;
    if (!runtime.analyzing || !NSThread.isMainThread || runtime.runStart > observedAt ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        ![NSStringFromClass([center class]) isEqualToString:@"XYPMMessageCenterModel"]) return;
    NSString *owner = XCAString(XCAObj0(center, @"local_user_id"), 128);
    int64_t count = XCAInt64_0(center, @"commentAndMetionCount");
    int64_t lastStamp = XCAInt64_0(center, @"lastUserInteractionTimeStamp");
    BOOL ownerMatched = owner.length && [owner isEqualToString:runtime.runAccountID] &&
        [owner isEqualToString:XCAAccountID()];
    NSDictionary *snapshot = @{ @"localAccountID":owner ?: @"", @"commentAndMentionCount":@(count),
        @"lastInteractionTimestamp":@(lastStamp), @"messageType":@(type), @"ownerMatched":@(ownerMatched),
        @"arrivedAt":@(observedAt), @"containsCommentIdentity":@NO };
    XCAEvent(runtime, @"message_center_observed", snapshot);
    NSDictionary *previous = runtime.lastCenterSnapshot;
    if (ownerMatched && count > 0 && (!previous || count > [previous[@"commentAndMentionCount"] longLongValue] ||
        lastStamp > [previous[@"lastInteractionTimestamp"] longLongValue])) {
        NSString *arrivalKey = [NSString stringWithFormat:@"center/%@/%lld/%lld", owner, (long long)count, (long long)lastStamp];
        [XCAWorkflowV11.shared observeArrivalKey:arrivalKey at:observedAt];
    }
    if (ownerMatched && previous && [previous[@"localAccountID"] isEqualToString:owner] &&
        count > [previous[@"commentAndMentionCount"] longLongValue]) {
        XCAEvent(runtime, @"comment_badge_changed", @{ @"localAccountID":owner, @"previousCount":previous[@"commentAndMentionCount"],
            @"commentAndMentionCount":@(count), @"lastInteractionTimestamp":@(lastStamp), @"ownerMatched":@YES,
            @"containsCommentIdentity":@NO, @"arrivedAt":@(observedAt) });
        runtime.diag[@"commentBadgeIncreaseObserved"] = @YES;
    }
    runtime.lastCenterSnapshot = snapshot;
    runtime.diag[@"messageCenterObserved"] = @YES;
    runtime.diag[@"commentAndMentionCount"] = @(count);
    runtime.diag[@"messageCenterOwnerMatched"] = @(ownerMatched);
    XCAChanged(runtime);
}

static void XCAMessageReceived(id self, SEL selector, NSInteger type, id info) {
    if (gMessageReceived) gMessageReceived(self, selector, type, info);
    if (!NSThread.isMainThread) {
        NSTimeInterval at = NSDate.date.timeIntervalSince1970;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!gRuntime.analyzing || gRuntime.runStart > at || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
            XCAEvent(gRuntime, @"message_arrival_candidate", @{ @"class":NSStringFromClass([info class]) ?: @"", @"messageType":@(type), @"arrivedAt":@(at), @"ownershipVerified":@NO });
            if (XCAShouldProcessIngress(gRuntime, info, type)) {
                XCAObserveMessageCenter(info, type, at);
                XCACollectIngressIdentity(info, @"message_received", type, at);
                XCAScanIngressTree(info, @"message_received", at);
            }
        });
        return;
    }
    if (!gRuntime.analyzing || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *className = NSStringFromClass([info class]);
    if ([className isEqualToString:@"XYIANotificationMessage"]) {
        NSString *messageID = XCAString(XCAObj0(info, @"messageId"), 192);
        XCAEvent(gRuntime, @"message_arrival_candidate", @{ @"class":className, @"messageType":@(type), @"messageID":messageID ?: @"" });
    } else XCAEvent(gRuntime, @"message_arrival_unparsed", @{ @"class":className ?: @"", @"messageType":@(type) });
    if (XCAShouldProcessIngress(gRuntime, info, type)) {
        XCAObserveMessageCenter(info, type, NSDate.date.timeIntervalSince1970);
        XCACollectIngressIdentity(info, @"message_received", type, NSDate.date.timeIntervalSince1970);
        XCAScanIngressTree(info, @"message_received", NSDate.date.timeIntervalSince1970);
    }
}

static void XCAMessageReceivedSource(id self, SEL selector, NSInteger type, id info, id source) {
    if (gMessageReceivedSource) gMessageReceivedSource(self, selector, type, info, source);
    XCARuntime *runtime = gRuntime;
    if (!runtime.analyzing) return;
    if (!NSThread.isMainThread) {
        id infoCopy = info;
        id sourceCopy = source;
        NSTimeInterval observedAt = NSDate.date.timeIntervalSince1970;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!gRuntime.analyzing || gRuntime.runStart > observedAt || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
            XCAEvent(gRuntime, @"message_arrival_source_candidate", @{ @"messageType":@(type), @"class":NSStringFromClass([infoCopy class]) ?: @"",
                @"sourceClass":NSStringFromClass([sourceCopy class]) ?: @"", @"arrivedAt":@(observedAt) });
            if (XCAShouldProcessIngress(gRuntime, infoCopy, type)) {
                XCAObserveMessageCenter(infoCopy, type, observedAt);
                XCACollectIngressIdentity(infoCopy, @"message_received_source", type, observedAt);
                XCACollectIngressIdentity(sourceCopy, @"message_source_argument", type, observedAt);
                XCAScanIngressTree(infoCopy, @"message_received_source", observedAt);
                XCAScanIngressTree(sourceCopy, @"message_source_argument", observedAt);
            }
        });
        return;
    }
    XCAEvent(runtime, @"message_arrival_source_candidate", @{ @"messageType":@(type), @"class":NSStringFromClass([info class]) ?: @"",
        @"sourceClass":NSStringFromClass([source class]) ?: @"" });
    if (XCAShouldProcessIngress(runtime, info, type)) {
        XCAObserveMessageCenter(info, type, NSDate.date.timeIntervalSince1970);
        XCACollectIngressIdentity(info, @"message_received_source", type, NSDate.date.timeIntervalSince1970);
        XCACollectIngressIdentity(source, @"message_source_argument", type, NSDate.date.timeIntervalSince1970);
        XCAScanIngressTree(info, @"message_received_source", NSDate.date.timeIntervalSince1970);
        XCAScanIngressTree(source, @"message_source_argument", NSDate.date.timeIntervalSince1970);
    }
}

#include "XCAIngressScan.inc"
#include "XCAEvidence.inc"
#include "XCAIngressV7.inc"
#include "XCAArrivalV8.inc"
#include "XCAArrivalHooksV20.inc"
#include "XCAArrivalHooksV21.inc"
#include "XCAReadResponseV22.inc"
#include "XCAListCalibrationV23.inc"
#include "XCAHostNetworkCalibrationV23.inc"
#include "XCAListIdentityV33.inc"
#include "XCARequestConstructionV33.inc"
#include "XCAHeadlessReadV33.inc"
#include "XCAMessagePagingV33.inc"
static void XCAStopInteractionDetailsV10(void) {}
static BOOL XCAReadDetailsV10(void) { return NO; }

static BOOL XCAHook(Class cls, SEL selector, IMP replacement, IMP *original, NSString *name, NSMutableDictionary *diagnostics) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method) { diagnostics[name] = @NO; return NO; }
    const char *expected = "v24@0:8@16";
    if (selector == @selector(dataModel) || selector == @selector(mapContentToPHNoteComment) || selector == @selector(raw) ||
        selector == @selector(noteId) || selector == @selector(authorId) || selector == @selector(baseNote) || selector == @selector(user) || selector == @selector(note) || selector == @selector(userId)) expected = "@16@0:8";
    else if (selector == @selector(objectAtIndex:) || selector == @selector(cellForRowAt:)) expected = "@24@0:8q16";
    else if (selector == @selector(setupWith:at:)) expected = "v32@0:8@16q24";
    else if (selector == @selector(preloadSocialShareChatDataIfNeedWithNoteID:authID:completion:)) expected = "v40@0:8@16@24@?32";
    else if (selector == @selector(getChat:)) expected = "@24@0:8@16";
    else if (selector == @selector(buildChatVCWithContext:)) expected = "@24@0:8@16";
    else if (selector == @selector(notifyNewMessageReceivedWithMessageType:messageInfo:source:)) expected = "v40@0:8q16@24@32";
    else if (selector == @selector(sendTextMessageWithText:chatUserModel:)) expected = "@32@0:8@16@24";
    else if (selector == @selector(sendTextMessageWithText:chatUserModel:referenceMessage:)) expected = "@40@0:8@16@24@32";
    else if (selector == @selector(initWithModel:) || selector == @selector(initWithUserModel:) || selector == @selector(initWithChatModel:)) expected = "@24@0:8@16";
    else if (selector == @selector(setWithTotalCount:emptyCommentItems:avatarUrl:placeholder:adsComment:adsViewComment:commentGoods:notShowCount:notShowCommentInput:noteAuthorId:isVideoNote:geniusComment:guide:isAuthor:isSharable:downgradeEmptyState:)) expected = "v120@0:8q16B24@28@36@44@52@60B68B72@76B84@88@96B104B108q112";
    else if (selector == @selector(setIsVideoNote:)) expected = "v20@0:8B16";
    else if (selector == @selector(viewDidAppear:)) expected = "v20@0:8B16";
    else if (selector == @selector(isFromVideoNote) || selector == @selector(isVideoNote)) expected = "B16@0:8";
    else if (selector == @selector(setNoteFeedType:)) expected = "v20@0:8i16";
    else if (selector == @selector(setLandscapeNoteFeedType:)) expected = "v24@0:8q16";
    else if (selector == @selector(sendText:withReferenceMessage:)) expected = "v32@0:8@16@24";
    else if (selector == @selector(notifyNewMessageReceivedWithMessageType:messageInfo:)) expected = "v32@0:8q16@24";
    else if (selector == @selector(changeFollowStatusForUser:parentSource:interactionType:)) expected = "@36@0:8@16@24i32";
    else if (selector == @selector(changeFollowStatusForUser:parentSource:scene:subScene:interactionType:)) expected = "@52@0:8@16@24@32@40i48";
    else if (selector == @selector(changeFollowStatusForUser:parentSource:interactionType:modules:source:)) expected = "@52@0:8@16@24i32Q36@44";
    else if (selector == @selector(changeFollowStatusForUser:parentSource:scene:subScene:interactionType:modules:source:)) expected = "@68@0:8@16@24@32@40i48Q52@60";
    else if (selector == @selector(sendAttachmenetNoteCommentWithComment:text:baseChatModel:) || selector == @selector(sendNoteCommentWithComment:text:baseChatModel:)) expected = "@40@0:8@16@24@32";
    const char *actual = method_getTypeEncoding(method);
    diagnostics[[name stringByAppendingString:@".ABI"]] = actual ? [NSString stringWithUTF8String:actual] : @"missing";
    if (!actual || strcmp(actual, expected) != 0) { diagnostics[name] = @NO; return NO; }
    /* An inherited method belongs to the parent Method object. Copy it onto
       the requested class before fallback swizzling, keeping other subclasses
       (including the group controller) out of this observer. */
    class_addMethod(cls, selector, method_getImplementation(method), actual);
    method = class_getInstanceMethod(cls, selector);
    IMP current = method_getImplementation(method);
    if (current == replacement) { diagnostics[name] = @YES; return YES; }
    typedef void (*MSHookMessageExFn)(Class, SEL, IMP, IMP *);
    MSHookMessageExFn cooperative = (MSHookMessageExFn)dlsym(RTLD_DEFAULT, "MSHookMessageEx");
    if (cooperative) cooperative(cls, selector, replacement, original);
    else { *original = current; method_setImplementation(method, replacement); }
    diagnostics[name] = @YES;
    return YES;
}

@implementation XCARuntime
- (BOOL)backendArrivalAnalysisEnabled { return self.analyzing && [self.analysisScenario hasPrefix:@"backend_arrival_"]; }
- (BOOL)lightweightIntakeEnabled { return XCALightIntakeScenarioV33(self.analyzing, self.analysisScenario.UTF8String); }
- (NSDictionary *)backendArrivalSummary {
    NSMutableDictionary *summary = [XCAArrivalIdentityV20.sharedAnalysis.diagnostics mutableCopy];
    summary[@"pluginVersion"]=XCAPluginVersion;
    summary[@"analysisFeature"]=@"XCA_MULTI_PATH_ANALYSIS_V21";
    summary[@"systemNotificationDiagnostics"]=XCASystemNotificationV21.shared.diagnostics;
    summary[@"networkObservationDiagnostics"]=XCANetworkObservationV33.shared.diagnostics;
    summary[@"readResponseDiagnostics"]=XCAReadResponseDiagnosticsV22();
    summary[@"listCalibrationDiagnostics"]=XCAListCalibrationDiagnosticsV23();
    summary[@"hostNetworkCalibrationDiagnostics"]=XCAHostNetworkCalibrationDiagnosticsV23();
    summary[@"headlessReadDiagnostics"]=XCAHeadlessReadDiagnosticsV33();
    summary[@"requestConstructionDiagnostics"]=XCARequestConstructionDiagnosticsV33();
    summary[@"listIdentityDiagnostics"]=XCAListIdentityDiagnosticsV33();
    summary[@"headlessReadFeature"]=@"XCA_HEADLESS_READ_V33";
    summary[@"listCalibrationFeature"]=@"XCA_LIST_CALIBRATION_V23";
    summary[@"listCalibrationEnabled"]=@([self.analysisScenario isEqual:@"backend_arrival_list_calibration"]);
    summary[@"activeReadInvoked"]=summary[@"headlessReadDiagnostics"][@"activeReadInvoked"] ?: @NO;
    summary[@"pageIndependentIdentityProven"]=@NO;
    summary[@"pageIndependentCompleteIdentityObserved"] = @([summary[@"listIdentityDiagnostics"][@"pageIndependentCompleteRowCount"] unsignedIntegerValue] > 0);
    summary[@"nativeDecodedReadCount"] = summary[@"headlessReadDiagnostics"][@"successfulReadCount"] ?: @0;
    summary[@"httpSuccessfulListResponseCount"] = summary[@"listIdentityDiagnostics"][@"http200ListResponseCount"] ?: @0;
    summary[@"newOwnRootStructuralCandidateCount"] = summary[@"listIdentityDiagnostics"][@"newSinceFirstListCandidateCount"] ?: @0;
    summary[@"automaticExecutionReady"] = @NO;
    summary[@"nativeExecutionTestEnabled"] = @(self.nativeExecutionTestEnabled);
    summary[@"nativeExecutionTestDiagnostics"] = XCANativeTestQueueV33.shared.snapshot;
    summary[@"freshFollowStateDiagnostics"] = XCAFreshFollowStateV33.shared.diagnostics;
    summary[@"durableInboxDiagnostics"] = XCADurableInboxV33.shared.snapshot;
    summary[@"messagePagingDiagnostics"] = XCAMessagePagingDiagnosticsV33();
    summary[@"foregroundReadFeature"]=@"XCA_FRONTEND_READ_ANALYSIS_V22";
    summary[@"pathHits"]=self.backendPathHits.copy ?: @{};
    summary[@"allPathsEnabledTogether"]=@YES;
    summary[@"lightweightIntakeEnabled"] = @(self.lightweightIntakeEnabled);
    summary[@"lightweightIntakeFeature"] = @"XCA_LIGHT_INTAKE_V33";
    summary[@"homepageNoteMediaDiagnosticsEnabled"] = @(!self.lightweightIntakeEnabled);
    summary[@"genericIngressTreeDiagnosticsEnabled"] = @(!self.lightweightIntakeEnabled);
    summary[@"diagnosticRefreshCoalescingSeconds"] = @0.25;
    summary[@"backgroundContinuityRequested"]=@YES;
    summary[@"backgroundExecutionLeaseRequested"]=@NO;
    summary[@"applicationMaySuspendProcess"]=@YES;
    return summary.copy;
}
- (BOOL)manualCaptureEnabled { return self.analyzing && ([self.analysisScenario isEqualToString:@"manual_native_chain_capture"] ||
#if XCA_MANUAL_DIAGNOSTICS_V43
    self.automationEnabled ||
#endif
    NO); }
- (BOOL)dependencyInspectionEnabled { return self.analyzing && [@[@"native_dependency_dry_run",@"native_card_calibration",@"single_native_verification"] containsObject:self.analysisScenario]; }
- (BOOL)executionVerificationEnabled { return NO; }
- (NSDictionary *)executionVerificationSummary { return XCANativeTestQueueV33.shared.snapshot; }
- (NSDictionary *)executionAdmissionCoverage {
    if (!NSThread.isMainThread) return @{@"requiresMainThread":@YES};
    NSDictionary *durable = XCADurableInboxV33.shared.snapshot;
    NSDictionary *account = durable[@"currentAccount"] ?: @{};
    NSDictionary *ledger = [account[@"ledger"] isKindOfClass:NSDictionary.class] ? account[@"ledger"] : @{};
    NSDictionary *context = self.nativeTestContext;
    NSUInteger eligible = 0, supported = 0, receipts = 0, missing = 0;
    NSMutableArray *missingIDs = [NSMutableArray array];
    for (id value in ledger.allValues) {
        if (![value isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *record = value;
        NSDictionary *identity = [record[@"identity"] isKindOfClass:NSDictionary.class] ? record[@"identity"] : @{};
        if (![record[@"status"] isEqual:@"pending_analysis"] || ![record[@"eligibleAfterCutoff"] boolValue] ||
            ![record[@"enableEpoch"] isEqual:context[@"enableEpoch"]] ||
            ![record[@"accountID"] isEqual:context[@"accountID"]] ||
            ![identity[@"ownRootStructuralCandidate"] boolValue] ||
            [identity[@"timestampSecondsCandidate"] doubleValue] <= [context[@"cutoffAt"] doubleValue]) continue;
        eligible++;
        if (![identity[@"userID"] isEqual:@"6733706a000000001d02c75e"]) continue;
        supported++;
        if ([XCANativeTestQueueV33.shared hasDurableReceiptForRecord:record]) receipts++;
        else {
            missing++;
            if (missingIDs.count < 128 && [identity[@"commentID"] isKindOfClass:NSString.class])
                [missingIDs addObject:identity[@"commentID"]];
        }
    }
    NSDictionary *queue = XCANativeTestQueueV33.shared.snapshot;
    return @{@"feature":@"XCA_ADMISSION_COVERAGE_V35", @"scope":@"verified_test_pair_only",
        @"validExecutionContextBound":@([context[@"accountID"] length] > 0 && [context[@"enableEpoch"] unsignedIntegerValue] > 0),
        @"monitoringEnabled":durable[@"monitoringEnabled"] ?: @NO,
        @"executionEnabled":@(self.nativeExecutionTestEnabled),
        @"accountID":context[@"accountID"] ?: @"", @"enableEpoch":context[@"enableEpoch"] ?: @0,
        @"cutoffAt":context[@"cutoffAt"] ?: @0, @"eligibleSavedCount":@(eligible),
        @"supportedSavedCount":@(supported), @"outsideTestPairCount":@(eligible - supported),
        @"withExecutionReceiptCount":@(receipts), @"withoutExecutionReceiptCount":@(missing),
        @"unadmittedCommentIDs":missingIDs.copy, @"unadmittedIDExportTruncated":@(missing > missingIDs.count),
        @"receiptMeansExecutionOutcome":@NO, @"executionResults":queue,
        @"storageFailure":durable[@"storageFailure"] ?: @NO,
        @"pagingCoverageUnresolved":account[@"coverageUnresolved"] ?: @NO,
        @"allArrivalsCapturedProven":@NO, @"allActionsCompletedProven":@NO};
}
- (BOOL)nativeExecutionTestEnabled { return [NSUserDefaults.standardUserDefaults boolForKey:XCAAutomationEnabledKey]; }
- (BOOL)automationEnabled { return self.nativeExecutionTestEnabled && XCADurableInboxV33.shared.monitoringEnabled; }
- (BOOL)setAutomationEnabled:(BOOL)enabled error:(NSError **)error {
    if (!NSThread.isMainThread) {
        if (error) *error = [NSError errorWithDomain:@"XCAAutomationV36" code:1 userInfo:@{NSLocalizedDescriptionKey:@"请在主线程开启自动化"}];
        return NO;
    }
    NSString *account = XCAAccountID();
    if (enabled && (UIApplication.sharedApplication.applicationState != UIApplicationStateActive || !account.length)) {
        if (error) *error = [NSError errorWithDomain:@"XCAAutomationV36" code:3 userInfo:@{NSLocalizedDescriptionKey:@"请登录小红书后开启"}];
        return NO;
    }
    if (enabled && !XCAStore.shared.templates.count) {
        if (error) *error = [NSError errorWithDomain:@"XCAAutomationV36" code:2 userInfo:@{NSLocalizedDescriptionKey:@"请先保存至少一条文字话术"}];
        return NO;
    }
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    BOOL prior = self.nativeExecutionTestEnabled;
    BOOL previousMonitoring = XCADurableInboxV33.shared.monitoringEnabled;
    NSString *previousAccount = [defaults stringForKey:XCAAutomationAccountKey];
    if (!enabled) {
        [defaults setBool:NO forKey:XCAAutomationEnabledKey];
        if (![defaults synchronize]) {
            [defaults setBool:prior forKey:XCAAutomationEnabledKey];
            if (error) *error = [NSError errorWithDomain:@"XCAAutomationV36" code:4 userInfo:@{NSLocalizedDescriptionKey:@"总开关保存失败"}];
            return NO;
        }
        if (![XCADurableInboxV33.shared setMonitoringEnabled:NO error:error]) {
            [defaults setBool:prior forKey:XCAAutomationEnabledKey];
            [defaults synchronize]; return NO;
        }
        [self stopProductionV36]; XCAChanged(self); return YES;
    }
    // Upgrading the analysis version does not inherit its armed cutoff.
    if (enabled && !prior && XCADurableInboxV33.shared.monitoringEnabled &&
        ![XCADurableInboxV33.shared setMonitoringEnabled:NO error:error]) return NO;
    if (![XCADurableInboxV33.shared setMonitoringEnabled:enabled error:error]) {
        return NO;
    }
    [defaults setBool:enabled forKey:XCAAutomationEnabledKey];
    if (enabled) [defaults setObject:account forKey:XCAAutomationAccountKey];
    if (![defaults synchronize]) {
        [defaults setBool:prior forKey:XCAAutomationEnabledKey];
        if (previousAccount) [defaults setObject:previousAccount forKey:XCAAutomationAccountKey];
        else [defaults removeObjectForKey:XCAAutomationAccountKey];
        [XCADurableInboxV33.shared setMonitoringEnabled:previousMonitoring error:nil];
        if (error) *error = [NSError errorWithDomain:@"XCAAutomationV36" code:4 userInfo:@{NSLocalizedDescriptionKey:@"总开关保存失败"}];
        return NO;
    }
    if (enabled) {
        self.analysisScenario = @"backend_arrival_headless_read";
        NSError *startError = nil;
        if (![self startProductionV36:&startError]) [self recordProductionPendingV44:startError];
        // The switch was durably saved. Native readiness is retried by the
        // restore timer without changing the user's enabled preference.
        XCAChanged(self);
    }
    XCAChanged(self); return YES;
}
- (NSDictionary *)nativeTestContext {
    NSDictionary *durable = XCADurableInboxV33.shared.monitoringContext;
    return @{@"accountID":self.runAccountID ?: @"", @"runID":self.runID ?: @"",
        @"enableEpoch":durable[@"enableEpoch"] ?: @0,
        @"cutoffAt":durable[@"cutoffAt"] ?: @0};
}
- (void)configureNativeTestQueue {
    if (!self.nativeExecutionTestEnabled || !self.analyzing ||
        ![self.analysisScenario isEqual:@"backend_arrival_headless_read"]) {
        [XCANativeTestQueueV33.shared stop]; return;
    }
    [XCANativeTestQueueV33.shared setTemplates:XCAStore.shared.templates];
    [XCANativeTestQueueV33.shared startWithContext:self.nativeTestContext];
}
- (BOOL)setNativeExecutionTestEnabled:(BOOL)enabled error:(NSError **)error {
#if XCA_PRODUCTION_AUTOMATION
    return [self setAutomationEnabled:enabled error:error];
#else
    if (!NSThread.isMainThread || (enabled && ![XCAAccountID() isEqual:@"64da351c000000000100d766"])) {
        if (error) *error = [NSError errorWithDomain:@"XCANativeTestV33" code:1
            userInfo:@{NSLocalizedDescriptionKey:@"当前版本只支持已验证的测试账号"}];
        return NO;
    }
    if (enabled && !XCAStore.shared.templates.count) {
        if (error) *error = [NSError errorWithDomain:@"XCANativeTestV33" code:2
            userInfo:@{NSLocalizedDescriptionKey:@"请先添加文字话术"}];
        return NO;
    }
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    BOOL prior = self.nativeExecutionTestEnabled;
    [defaults setBool:enabled forKey:@"XCANativeExecutionTestEnabledV32"];
    if (enabled && !prior) [defaults setDouble:NSDate.date.timeIntervalSince1970 forKey:@"XCANativeExecutionTestArmAtV32"];
    if (![defaults synchronize]) {
        [defaults setBool:prior forKey:@"XCANativeExecutionTestEnabledV32"];
        if (error) *error = [NSError errorWithDomain:@"XCANativeTestV33" code:3
            userInfo:@{NSLocalizedDescriptionKey:@"执行开关保存失败"}];
        return NO;
    }
    [self configureNativeTestQueue]; XCAChanged(self); return YES;
#endif
}
- (NSDictionary *)cardCalibrationSummary {
    return @{@"mode":@"native_card_calibration",@"runID":self.runID ?: @"",@"accountID":self.runAccountID ?: @"",
        @"collecting":@(self.dependencyInspectionEnabled),@"configuredTextTemplateCount":@(XCAStore.shared.templates.count),
        @"distinctUserCount":@(self.dependencyPlans.count),
        @"dependencySummary":self.dependencyInspectionSummary,@"calibration":XCACardCalibration.sharedCalibration.diagnostics,
        @"followOrSendInvoked":@NO,@"localCardConstructionOnly":@YES,@"cardTransportVerified":@NO};
}
- (NSDictionary *)dependencyInspectionSummary {
    NSArray *plans=[self.dependencyPlans.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"userID"] compare:b[@"userID"]];
    }];
    return @{@"mode":self.analysisScenario ?: @"native_dependency_dry_run",@"runID":self.runID ?: @"",@"accountID":self.runAccountID ?: @"",
        @"collecting":@(self.dependencyInspectionEnabled),@"distinctUserCount":@(plans.count),@"plans":plans ?: @[],
        @"lastProbeRejection":self.diag[@"lastDependencyProbeRejection"] ?: @"none",
        @"followOrSendInvoked":@NO,@"profileOrChatOpenedByProbe":@NO,@"headlessActionsVerified":@NO,
        @"probeDiagnostics":XCADependencyProbe.sharedProbe.diagnostics ?: @{}};
}
- (NSArray<NSDictionary *> *)manualCaptureCandidates {
    if (!NSThread.isMainThread || !self.manualCaptureEnabled || ![self.runAccountID isEqual:XCAAccountID()]) return @[];
    NSMutableArray *rows=[NSMutableArray array];
    for (NSDictionary *facts in self.manualCandidateFacts.allValues) {
        if (![facts[@"classification"] isEqual:@"eligible"] || ![facts[@"identityComplete"] boolValue] ||
            !XCAWorkflowCommentFresh([facts[@"timestamp"] doubleValue],self.runStart,NSDate.date.timeIntervalSince1970)) continue;
        [rows addObject:facts];
    }
    [rows sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult time=[b[@"timestamp"] compare:a[@"timestamp"]];
        return time==NSOrderedSame ? [a[@"commentID"] compare:b[@"commentID"]] : time;
    }];
    return rows.copy;
}
- (BOOL)selectManualCaptureCommentID:(NSString *)commentID {
    return [self selectManualCaptureCommentID:commentID expectedRunID:self.runID];
}
- (void)recordManualSelectionStage:(NSString *)stage expectedRunID:(NSString *)runID {
    if (!NSThread.isMainThread) return;
    NSDictionary *detail=@{@"stage":stage ?: @"unknown",@"expectedRunID":runID ?: @"",
        @"currentRunID":self.runID ?: @"",@"candidateCount":@(self.manualCandidateFacts.count),
        @"manualCaptureEnabled":@(self.manualCaptureEnabled),@"targetBound":@(self.selectedCandidateKey.length>0)};
    if (runID.length && ![runID isEqual:self.runID]) {
        NSMutableDictionary *stale=[detail mutableCopy]; stale[@"runID"]=runID;
        stale[@"staleCallback"]=@YES; stale[@"pluginVersion"]=XCAPluginVersion;
        [XCAStore.shared appendEvent:@"manual_target_selection_ui" detail:stale]; return;
    }
    XCAEvent(self,@"manual_target_selection_ui",detail);
}
- (BOOL)selectManualCaptureCommentID:(NSString *)commentID expectedRunID:(NSString *)runID {
    if (!NSThread.isMainThread) return NO;
    [self recordManualSelectionStage:@"row_selected" expectedRunID:runID];
    if (!runID.length || ![runID isEqual:self.runID]) return NO;
    NSString *reason=nil;
    if (!self.manualCaptureEnabled) reason=@"manual_capture_not_active";
    else if (![self.runAccountID isEqual:XCAAccountID()]) reason=@"account_changed";
    else if (!commentID.length || !self.manualCandidateFacts[commentID]) reason=@"candidate_not_available";
    else if ([self.manualCandidateConflicts containsObject:commentID]) reason=@"candidate_identity_conflict";
    if (reason) {
        XCAEvent(self,@"manual_capture_target_rejected",@{@"reason":reason,@"eventSource":@"panel_comment_selection",@"commentID":commentID ?: @""});
        self.diag[@"lastTargetSelectionResult"]=reason; XCAChanged(self); return NO;
    }
    NSDictionary *facts=self.manualCandidateFacts[commentID];
    BOOL result=XCABindManualFacts(facts,@"panel_comment_selection",NO);
    self.diag[@"lastTargetSelectionResult"]=result ? @"bound" : @"candidate_rejected";
    XCAChanged(self); return result;
}
- (NSDictionary *)manualRouteHookDiagnostics {
    NSMutableDictionary *hooks=[NSMutableDictionary dictionary];
    for (NSString *key in @[@"InteractListBehaviorService.interactDidClickAvatar:",
        @"XYPHInteractFollowViewController.messageYouCellDidTapAvatar:",
        @"XYPHInteractFollowViewController.messageYouCellV2DidTapAvatarWithCell:",
        @"-[XYMessageUIKit.InteractListBehaviorService interactDidClickUserNameWithCellModel:]",
        @"-[XYMessageUIKit.InteractListBehaviorService performAccountProfileJumpWithCellModel:source:]",
        @"InteractBasicTCell.setCellModel:",@"InteractBasicTCell.setupWith:",@"InteractCommonTCell.setupWith:"]) {
        hooks[key]=@{@"installed":self.diag[key] ?: @NO,@"ABI":self.diag[[key stringByAppendingString:@".ABI"]] ?: @"missing"};
    }
    return hooks.copy;
}
- (NSDictionary *)captureSummary {
    return @{@"mode":@"passive_manual_native_chain",@"collecting":@(self.manualCaptureEnabled),
        @"targetUserID":self.pendingUserID ?: @"",@"targetCommentID":self.pendingCommentID ?: @"",@"targetNoteID":self.pendingNoteID ?: @"",
        @"targetBound":@(self.selectedCandidateKey.length>0),@"followCallObserved":self.diag[@"profileFollowActionObserved"] ?: @NO,
        @"targetSelectionSource":self.diag[@"targetSource"] ?: @"not_selected",
        @"nativeAvatarActionObserved":self.diag[@"nativeAvatarActionObserved"] ?: @NO,
        @"observedEligibleCandidateCount":@(self.manualCandidateFacts.count),@"routeHooks":self.manualRouteHookDiagnostics,
        @"lastTargetSelectionResult":self.diag[@"lastTargetSelectionResult"] ?: @"not_attempted",
        @"unboundCandidateCaptureEnabled":@YES,@"exactCardIdentityAutoBindingEnabled":@YES,
        @"nativeCallCaptureCounts":XCANativeCapture.shared.diagnostics[@"counts"] ?: @{},
        @"routeObservationCounts":XCARouteCapture.shared.diagnostics[@"counts"] ?: @{},
        @"followStateChangeObserved":self.diag[@"matchedFollowStateChangeObserved"] ?: @NO,
        @"cardSubmitted":self.diag[@"comment_cardSubmitted"] ?: @NO,@"textSubmitted":self.diag[@"textSubmitted"] ?: @NO,
        @"cardAckClassification":self.diag[@"comment_cardAckClassification"] ?: @"not_observed",
        @"textAckClassification":self.diag[@"textAckClassification"] ?: @"not_observed",
        @"pluginInitiatedFollowOrSend":@NO,@"headlessActionsVerified":@NO};
}
+ (instancetype)shared { static XCARuntime *runtime; static dispatch_once_t once; dispatch_once(&once, ^{ runtime = [self new]; gRuntime = runtime; }); return runtime; }
- (instancetype)init {
    if ((self = [super init])) { _conflictedNoteIDs = [NSMutableSet set]; _filteredCandidateKeys = [NSMutableSet set]; _nativeResultKeys = [NSMutableSet set]; _ingressIdentityKeys = [NSMutableSet set]; _analysisScenario = @"arrival_own_note_root"; _probeKeys = [NSMutableSet set]; _followSignals = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory]; _sendOperations = [NSMutableDictionary dictionary]; _messageOperations = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory]; _phase = XCAAnalysisPhaseIdle; _statusText = @"未开始"; _diag = [NSMutableDictionary dictionary]; _diagnostics = @{}; _seenCommentIDs = [NSMutableSet set]; _seenReplyFilterKeys = [NSMutableSet set]; _noteOwners = [NSMutableDictionary dictionary]; _noteMedia = [NSMutableDictionary dictionary]; _mediaObservationKeys = [NSMutableSet set]; _seenIngressKeys = [NSMutableSet set]; _verifiedOwnerNoteKeys = [NSMutableSet set]; }
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(foregroundEnded:) name:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(foregroundResumed:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(timingSettingsChangedV48) name:XCATimingSettingsDidChangeV48Notification object:nil];
    _analysisScenario=@"backend_arrival_headless_read";
    return self;
}
#include "XCAProductionRuntimeV36.inc"
- (void)foregroundEnded:(NSNotification *)notification {
#if XCA_PRODUCTION_AUTOMATION
    (void)notification;
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self foregroundEnded:nil]; }); return; }
    if (self.analyzing) { self.backendSuspended = YES; [self pauseProductionV36]; }
    return;
#endif
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self foregroundEnded:notification]; }); return; }
    if (!self.analyzing) return;
    if (self.backendArrivalAnalysisEnabled) {
        if (!self.backendSuspended) {
            self.backendSuspended=YES;
            XCAEvent(self,@"backend_application_suspended",@{@"reason":@"application_will_resign_active",
                @"analysisRunRetained":@YES,@"backgroundLeaseRequested":@NO,@"processExecutionNotGuaranteed":@YES});
        }
        [self.foregroundGuard invalidate]; self.foregroundGuard=nil;
        XCASetPhase(self,XCAAnalysisPhaseComment,@"采集轮次保留，等待应用回调或恢复前台");
        return;
    }
    [XCAWorkflowV11.shared stopWithReason:@"小红书已离开前台，请回消息页重新开启"];
    XCAEvent(self, @"analysis_background_stopped", @{ @"reason":@"application_will_resign_active" });
    self.analyzing = NO;
    [XCASingleVerification.sharedVerification resetForRun:nil]; [self.verificationRows removeAllObjects];
    [XCAArrivalIdentityV20.sharedAnalysis resetForRun:nil];
    XCAStopInteractionDetailsV10();
    [self.foregroundGuard invalidate]; self.foregroundGuard = nil;
    XCASetPhase(self, XCAAnalysisPhaseIdle, @"已离开前台，采集已停止；返回后请重新开始。");
}
- (void)foregroundResumed:(NSNotification *)notification {
#if XCA_PRODUCTION_AUTOMATION
    (void)notification;
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self foregroundResumed:nil]; }); return; }
    if (self.automationEnabled) {
        if (!self.analyzing) [self startProductionV36:nil];
        else {
            self.backendSuspended = NO;
            [self beginForegroundGuard];
            XCAHeadlessReadResumeV33();
            XCAEvent(self, @"automation_foreground_resumed_v42", @{
                @"queueRetainedInMemory":@YES, @"queuedActionsRetained":@YES,
                @"mutationReplayAllowed":@NO, @"automaticNavigation":@NO });
            XCAChanged(self);
        }
    }
    return;
#endif
    (void)notification;
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self foregroundResumed:nil]; }); return; }
    if (!self.backendArrivalAnalysisEnabled) return;
    if (![self.runAccountID isEqual:XCAAccountID()]) { XCAEvent(self,@"analysis_account_changed",@{@"reason":@"resume_account_check"}); return; }
    self.backendSuspended=NO;
    [self beginForegroundGuard];
    [XCASystemNotificationV21.shared recordResume];
    if ([self.analysisScenario isEqual:@"backend_arrival_headless_read"]) XCAHeadlessReadResumeV33();
    XCAEvent(self,@"backend_application_resumed",@{@"analysisRunRetained":@YES,@"automaticNavigation":@NO});
    XCASetPhase(self,XCAAnalysisPhaseComment,@"多入口分析中，等待新评论");
}
- (void)beginForegroundGuard {
#if XCA_PRODUCTION_AUTOMATION
    [self.foregroundGuard invalidate];
    __weak XCARuntime *runtime = self;
    self.foregroundGuard = [NSTimer timerWithTimeInterval:2.0 repeats:YES block:^(__unused NSTimer *timer) {
        XCARuntime *strong = runtime;
        if (!strong.analyzing) return;
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { [strong foregroundEnded:nil]; return; }
        NSString *currentAccount = XCAAccountID();
        if (currentAccount.length && ![strong.runAccountID isEqual:currentAccount]) {
            XCAEvent(strong, @"automation_account_rebind_v43", @{
                @"reason":@"enabled_account_changed", @"oldAccountID":strong.runAccountID ?: @"",
                @"newAccountID":currentAccount, @"persistentEnabledPreference":@YES });
            [strong rebindAutomationToAccountV43:currentAccount];
        }
#if XCA_AUTOMATION_TEST_V40
        XCAPublishRuntimeDiagnosticsV33(strong);
#endif
    }];
    [NSRunLoop.mainRunLoop addTimer:self.foregroundGuard forMode:NSRunLoopCommonModes];
    return;
#else
    [self.foregroundGuard invalidate];
    __weak XCARuntime *weakSelf=self;
    self.foregroundGuard=[NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(__unused NSTimer *timer) {
        XCARuntime *strongSelf=weakSelf;
        if (!strongSelf.analyzing) return;
        NSString *screen=NSStringFromClass(XCATopController().class) ?: @"";
        BOOL prohibited=[screen rangeOfString:@"Comment" options:NSCaseInsensitiveSearch].location!=NSNotFound ||
            [screen rangeOfString:@"Profile" options:NSCaseInsensitiveSearch].location!=NSNotFound || [screen containsString:@"XYPFUser"];
        if (strongSelf.backendArrivalAnalysisEnabled && ![strongSelf.analysisScenario isEqual:@"backend_arrival_headless_read"] &&
            prohibited && !strongSelf.backendEvidenceContaminated) {
            strongSelf.backendEvidenceContaminated=YES;
            XCAEvent(strongSelf,@"backend_analysis_page_contaminated",@{@"screen":screen,@"reason":@"comment_or_profile_page_entered",@"backendEvidenceContaminated":@YES});
        }
        if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) [strongSelf foregroundEnded:nil];
        else if (![strongSelf.runAccountID isEqual:XCAAccountID()]) XCAEvent(strongSelf,@"analysis_account_changed",@{@"reason":@"foreground_account_check"});
    }];
#endif
}
- (void)install {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.xingin.discover"]) return;
#if XCA_PRODUCTION_AUTOMATION
    dispatch_async(dispatch_get_main_queue(), ^{ [self installProductionV36]; });
    return;
#else
    dispatch_async(dispatch_get_main_queue(), ^{
        XCAHook(NSClassFromString(@"_TtC12XYNoteModule27ModernCommentCardStateModel"), @selector(setDataModel:), (IMP)XCASetDataModel, (IMP *)&gSetDataModel, @"ModernCommentCardStateModel.setDataModel:", self.diag);
        XCAHook(NSClassFromString(@"_TtC12XYNoteModule27ModernCommentCardStateModel"), @selector(dataModel), (IMP)XCAGetDataModel, (IMP *)&gGetDataModel, @"ModernCommentCardStateModel.dataModel", self.diag);
        XCAHook(NSClassFromString(@"XYPHBaseNote"), @selector(noteId), (IMP)XCABaseNoteID, (IMP *)&gBaseNoteID, @"XYPHBaseNote.noteId", self.diag);
        XCAHook(NSClassFromString(@"XYPHBaseNote"), @selector(user), (IMP)XCABaseNoteUser, (IMP *)&gBaseNoteUser, @"XYPHBaseNote.user", self.diag);
        XCAHook(NSClassFromString(@"XYCommentBar"), @selector(isFromVideoNote), (IMP)XCACommentBarIsFromVideoNote, (IMP *)&gCommentBarIsFromVideoNote, @"XYCommentBar.isFromVideoNote", self.diag);
        XCAHook(NSClassFromString(@"XYCommentEnvironment"), @selector(setNoteId:), (IMP)XCAEnvironmentSetNoteID, (IMP *)&gEnvironmentSetNoteID, @"XYCommentEnvironment.setNoteId:", self.diag);
        XCAHook(NSClassFromString(@"XYCommentEnvironment"), @selector(setAuthorId:), (IMP)XCAEnvironmentSetAuthorID, (IMP *)&gEnvironmentSetAuthorID, @"XYCommentEnvironment.setAuthorId:", self.diag);
        XCAHook(NSClassFromString(@"XYCommentEnvironment"), @selector(setBaseNote:), (IMP)XCAEnvironmentSetBaseNote, (IMP *)&gEnvironmentSetBaseNote, @"XYCommentEnvironment.setBaseNote:", self.diag);
        XCAHook(NSClassFromString(@"_TtC15XYOldNoteModule17NoteCommentBridge"), @selector(setNote:), (IMP)XCALegacyNoteCommentSetNote, (IMP *)&gLegacyNoteCommentSetNote, @"NoteCommentBridge.setNote:", self.diag);
        XCAHook(NSClassFromString(@"XYCommentEnvironment"), @selector(setNoteType:), (IMP)XCAEnvironmentSetNoteType, (IMP *)&gEnvironmentSetNoteType, @"XYCommentEnvironment.setNoteType:", self.diag);
        XCAHook(NSClassFromString(@"XYCommentEnvironment"), @selector(setVideoFeedType:), (IMP)XCAEnvironmentSetVideoFeedType, (IMP *)&gEnvironmentSetVideoFeedType, @"XYCommentEnvironment.setVideoFeedType:", self.diag);
        XCAHook(NSClassFromString(@"XYCommentEnvironment"), @selector(setNoteFeedTypeStr:), (IMP)XCAEnvironmentSetNoteFeedTypeStr, (IMP *)&gEnvironmentSetNoteFeedTypeStr, @"XYCommentEnvironment.setNoteFeedTypeStr:", self.diag);
        XCAHook(NSClassFromString(@"XYCommentEnvironment"), @selector(setNoteFeedType:), (IMP)XCAEnvironmentSetNoteFeedType, (IMP *)&gEnvironmentSetNoteFeedType, @"XYCommentEnvironment.setNoteFeedType:", self.diag);
        XCAHook(NSClassFromString(@"XYCommentEnvironment"), @selector(setLandscapeNoteFeedType:), (IMP)XCAEnvironmentSetLandscapeNoteFeedType, (IMP *)&gEnvironmentSetLandscapeNoteFeedType, @"XYCommentEnvironment.setLandscapeNoteFeedType:", self.diag);
        XCAHook(NSClassFromString(@"XYCommentEnvironment"), @selector(setVideoPlayMode:), (IMP)XCAEnvironmentSetVideoPlayMode, (IMP *)&gEnvironmentSetVideoPlayMode, @"XYCommentEnvironment.setVideoPlayMode:", self.diag);
        XCAHook(NSClassFromString(@"XYCommentEnvironment"), @selector(setVideoContainerType:), (IMP)XCAEnvironmentSetVideoContainerType, (IMP *)&gEnvironmentSetVideoContainerType, @"XYCommentEnvironment.setVideoContainerType:", self.diag);
        XCAHook(NSClassFromString(@"_TtC12XYNoteModule18CommentOutlineView"), @selector(setWithTotalCount:emptyCommentItems:avatarUrl:placeholder:adsComment:adsViewComment:commentGoods:notShowCount:notShowCommentInput:noteAuthorId:isVideoNote:geniusComment:guide:isAuthor:isSharable:downgradeEmptyState:), (IMP)XCACommentOutlineSetWith, (IMP *)&gCommentOutlineSetWith, @"CommentOutlineView.setWith:isVideoNote:", self.diag);
        XCAHook(NSClassFromString(@"_TtC12XYNoteModule29XYNoteLikeCollectPackageModel"), @selector(isVideoNote), (IMP)XCAPackageIsVideoNote, (IMP *)&gPackageIsVideoNote, @"XYNoteLikeCollectPackageModel.isVideoNote", self.diag);
        XCAHook(NSClassFromString(@"_TtC12XYNoteModule29XYNoteLikeCollectPackageModel"), @selector(setIsVideoNote:), (IMP)XCAPackageSetIsVideoNote, (IMP *)&gPackageSetIsVideoNote, @"XYNoteLikeCollectPackageModel.setIsVideoNote:", self.diag);
        XCAHook(NSClassFromString(@"XYPHMessageNotificationViewModel"), @selector(setDataArray:), (IMP)XCAInboxData, (IMP *)&gInboxData, @"XYPHMessageNotificationViewModel.setDataArray:", self.diag);
        XCAHook(NSClassFromString(@"XYPHInteractFollowViewController"), @selector(setDataArray:), (IMP)XCAInteractInboxData, (IMP *)&gInteractInboxData, @"XYPHInteractFollowViewController.setDataArray:", self.diag);
        XCAHook(NSClassFromString(@"_TtC14XYMessageUIKit24InteractMessageCellModel"), @selector(raw), (IMP)XCAInteractCellRaw, (IMP *)&gInteractCellRaw, @"InteractMessageCellModel.raw", self.diag);
        XCAHook(NSClassFromString(@"_TtC14XYMessageUIKit24InteractMessageCellModel"), @selector(setRaw:), (IMP)XCAInteractCellSetRaw, (IMP *)&gInteractCellSetRaw, @"InteractMessageCellModel.setRaw:", self.diag);
        XCAHook(NSClassFromString(@"_TtC14XYMessageUIKit18InteractBasicTCell"), @selector(setCellModel:), (IMP)XCAInteractBasicSetCellModel, (IMP *)&gInteractBasicSetCellModel, @"InteractBasicTCell.setCellModel:", self.diag);
        XCAHook(NSClassFromString(@"_TtC14XYMessageUIKit18InteractBasicTCell"), @selector(setupWith:at:), (IMP)XCAInteractBasicSetup, (IMP *)&gInteractBasicSetup, @"InteractBasicTCell.setupWith:", self.diag);
        XCAHook(NSClassFromString(@"_TtC14XYMessageUIKit19InteractCommonTCell"), @selector(setupWith:at:), (IMP)XCAInteractCommonSetup, (IMP *)&gInteractCommonSetup, @"InteractCommonTCell.setupWith:", self.diag);
        XCAHook(NSClassFromString(@"_TtC14XYMessageUIKit38MessageCenterInteractSectionController"), @selector(cellForRowAt:), (IMP)XCAInteractCellForRow, (IMP *)&gInteractCellForRow, @"MessageCenterInteractSectionController.cellForRowAt:", self.diag);
        XCAHook(NSClassFromString(@"XYPHInteractFollowViewController"), @selector(objectAtIndex:), (IMP)XCAInteractObjectAtIndex, (IMP *)&gInteractObjectAtIndex, @"XYPHInteractFollowViewController.objectAtIndex:", self.diag);
        XCAHook(NSClassFromString(@"XYPHInteractFollowViewController"), @selector(messageYouCellDidTapAvatar:), (IMP)XCAInteractAvatarTap, (IMP *)&gInteractAvatar, @"XYPHInteractFollowViewController.messageYouCellDidTapAvatar:", self.diag);
        XCAHook(NSClassFromString(@"XYPHInteractFollowViewController"), @selector(messageYouCellV2DidTapAvatarWithCell:), (IMP)XCAInteractAvatarTapV2, (IMP *)&gInteractAvatarV2, @"XYPHInteractFollowViewController.messageYouCellV2DidTapAvatarWithCell:", self.diag);
        XCAHook(NSClassFromString(@"_TtC14XYMessageUIKit27InteractListBehaviorService"), @selector(interactDidClickAvatarWithCellModel:), (IMP)XCAInteractBehaviorAvatar, (IMP *)&gInteractBehaviorAvatar, @"InteractListBehaviorService.interactDidClickAvatar:", self.diag);
        XCAHook(NSClassFromString(@"_TtC12XYMessageKit20InteractMessageModel"), @selector(mapContentToPHNoteComment), (IMP)XCAMapContent, (IMP *)&gMapContent, @"InteractMessageModel.mapContentToPHNoteComment", self.diag);
        XCAHook(NSClassFromString(@"XYPFCommentViewController"), @selector(viewDidAppear:), (IMP)XCACommentAppear, (IMP *)&gCommentAppear, @"XYPFCommentViewController.viewDidAppear:", self.diag);
        XCAHook(NSClassFromString(@"XYPFProfileViewController"), @selector(viewDidAppear:), (IMP)XCAProfileAppear, (IMP *)&gProfileAppear, @"XYPFProfileViewController.viewDidAppear:", self.diag);
        XCAHook(NSClassFromString(@"XYPMChatViewController"), @selector(viewDidAppear:), (IMP)XCAChatAppear, (IMP *)&gChatAppear, @"XYPMChatViewController.viewDidAppear:", self.diag);
        XCAHook(NSClassFromString(@"XYPMChatViewController"), @selector(setChatModel:), (IMP)XCAChatSetModel, (IMP *)&gChatSetModel, @"XYPMChatViewController.setChatModel:", self.diag);
        XCAHook(NSClassFromString(@"XYPMRelativeUserManager"), @selector(preloadSocialShareChatDataIfNeedWithNoteID:authID:completion:), (IMP)XCAChatPreload, (IMP *)&gChatPreload, @"XYPMRelativeUserManager.preloadSocialShareChatData:", self.diag);
        XCAHook(NSClassFromString(@"XYNewMessageChatRouteContext"), @selector(setUserId:), (IMP)XCARouteSetUserID, (IMP *)&gRouteSetUserID, @"XYNewMessageChatRouteContext.setUserId:", self.diag);
        XCAHook(NSClassFromString(@"XYNewMessageRouterContext"), @selector(setUserId:), (IMP)XCARouterSetUserID, (IMP *)&gRouterSetUserID, @"XYNewMessageRouterContext.setUserId:", self.diag);
        XCAHook(NSClassFromString(@"XYNewMessageRouterContext"), @selector(setTargetUserId:), (IMP)XCARouterSetTargetID, (IMP *)&gRouterSetTargetID, @"XYNewMessageRouterContext.setTargetUserId:", self.diag);
        XCAHook(NSClassFromString(@"XYNewMessageRouter"), @selector(buildChatVCWithContext:), (IMP)XCARouterBuildChat, (IMP *)&gRouterBuildChat, @"XYNewMessageRouter.buildChatVCWithContext:", self.diag);
        XCAHook(NSClassFromString(@"XYPMMessageDataBufferManager"), @selector(getChat:), (IMP)XCAChatDataBufferGetChat, (IMP *)&gChatDataBufferGetChat, @"XYPMMessageDataBufferManager.getChat:", self.diag);
        XCAHook(NSClassFromString(@"XYPMMessageSendManager"), @selector(sendTextMessageWithText:chatUserModel:), (IMP)XCAChatServiceSendText, (IMP *)&gChatServiceSendText, @"XYPMMessageSendManager.sendTextMessageWithText:", self.diag);
        XCAHook(NSClassFromString(@"XYPMMessageSendManager"), @selector(sendTextMessageWithText:chatUserModel:referenceMessage:), (IMP)XCAChatServiceSendTextReference, (IMP *)&gChatServiceSendTextReference, @"XYPMMessageSendManager.sendTextMessageWithText:reference:", self.diag);
        XCAHook(NSClassFromString(@"XYPMMessageChatUserModel"), @selector(userId), (IMP)XCAChatUserModelUserID, (IMP *)&gChatUserModelUserID, @"XYPMMessageChatUserModel.userId:", self.diag);
        XCAHook(NSClassFromString(@"XYPMChatViewController"), @selector(sendText:withReferenceMessage:), (IMP)XCAChatSendText, (IMP *)&gSendText, @"XYPMChatViewController.sendText:withReferenceMessage:", self.diag);
        XCAHook(NSClassFromString(@"XYInAppNotificationManager"), @selector(showPushNotificationViewWithNotificationMessage:), (IMP)XCAPushNotification, (IMP *)&gPushNotification, @"XYInAppNotificationManager.showPushNotification:", self.diag);
        XCAHook(NSClassFromString(@"XYInAppNotificationManager"), @selector(hostHandleImmediate:), (IMP)XCAImmediateNotification, (IMP *)&gImmediateNotification, @"XYInAppNotificationManager.hostHandleImmediate:", self.diag);
        XCAHook(NSClassFromString(@"XYPMMessageManager"), @selector(notifyNewMessageReceivedWithMessageType:messageInfo:), (IMP)XCAMessageReceived, (IMP *)&gMessageReceived, @"XYPMMessageManager.notifyNewMessageReceived:", self.diag);
        XCAHook(NSClassFromString(@"XYPMMessageManager"), @selector(notifyNewMessageReceivedWithMessageType:messageInfo:source:), (IMP)XCAMessageReceivedSource, (IMP *)&gMessageReceivedSource, @"XYPMMessageManager.notifyNewMessageReceived:source:", self.diag);
        XCAHook(NSClassFromString(@"XYPFProfileUserFollowInteractor"), @selector(changeFollowStatusForUser:parentSource:interactionType:), (IMP)XCAProfileFollow, (IMP *)&gFollow, @"XYPFProfileUserFollowInteractor.changeFollowStatus:", self.diag);
        XCAHook(NSClassFromString(@"XYPFProfileUserFollowInteractor"), @selector(changeFollowStatusForUser:parentSource:scene:subScene:interactionType:), (IMP)XCAProfileFollowScene, (IMP *)&gFollowScene, @"XYPFProfileUserFollowInteractor.changeFollowStatusScene:", self.diag);
        XCAHook(NSClassFromString(@"XYPFProfileUserFollowInteractor"), @selector(changeFollowStatusForUser:parentSource:interactionType:modules:source:), (IMP)XCAProfileFollowModules, (IMP *)&gFollowModules, @"XYPFProfileUserFollowInteractor.changeFollowStatusModules:", self.diag);
        XCAHook(NSClassFromString(@"XYPFProfileUserFollowInteractor"), @selector(changeFollowStatusForUser:parentSource:scene:subScene:interactionType:modules:source:), (IMP)XCAProfileFollowSceneModules, (IMP *)&gFollowSceneModules, @"XYPFProfileUserFollowInteractor.changeFollowStatusSceneModules:", self.diag);
        XCAHook(NSClassFromString(@"XYPMMessageSendManager"), @selector(sendAttachmenetNoteCommentWithComment:text:baseChatModel:), (IMP)XCASendCard, (IMP *)&gSendCard, @"XYPMMessageSendManager.sendAttachmenetNoteComment:", self.diag);
        XCAHook(NSClassFromString(@"XYPMMessageSendManager"), @selector(sendNoteCommentWithComment:text:baseChatModel:), (IMP)XCASendNoteCard, (IMP *)&gSendNoteCard, @"XYPMMessageSendManager.sendNoteComment:", self.diag);
        XCAInstallEvidenceHooks(self);
        XCAInstallIngressV7(self);
        XCAInstallArrivalV8(self);
        XCAInstallArrivalHooksV20(self);
        XCAInstallArrivalHooksV21(self);
        XCAInstallReadResponseV22(self);
        XCAInstallListCalibrationV23(self);
        XCAInstallHostNetworkCalibrationV23(self);
        XCAInstallListIdentityV33(self);
        XCAInstallRequestConstructionV33(self);
        XCAInstallHeadlessReadV33(self);
        XCAInstallMessagePagingV33(self);
        XCAHeadlessReadSetPayloadObserverV33(^(id rawPayload, NSDictionary *capture) {
            NSDictionary *payload = [XCANetworkObservationV33.shared projectMentionsPayload:rawPayload];
            if (!payload.count) return;
            NSMutableDictionary *scoped = [capture mutableCopy];
            if (payload[@"mentionsListProjection"]) scoped[@"mentionsListProjection"] = payload[@"mentionsListProjection"];
            void (^record)(void) = ^{
                XCARuntime *runtime=gRuntime;
                if (!XCAActive(runtime) || !runtime.backendArrivalAnalysisEnabled ||
                    ![scoped[@"runID"] isEqual:runtime.runID] || ![scoped[@"accountID"] isEqual:runtime.runAccountID]) return;
                XCAListIdentityObservePayloadV33(payload, scoped.copy);
                if (runtime.nativeExecutionTestEnabled) {
                    NSArray *messages = XCAMentionsMessagesV33(rawPayload);
                    NSMutableArray *messageIDs = [NSMutableArray array];
                    for (id row in messages) if ([row isKindOfClass:NSDictionary.class] && [row[@"id"] isKindOfClass:NSString.class])
                        [messageIDs addObject:row[@"id"]];
                    NSArray *records = [XCADurableInboxV33.shared committedRecordsForMessageIDs:messageIDs
                        account:runtime.runAccountID operation:scoped[@"operationID"] ?: @""];
                    [XCANativeTestQueueV33.shared setTemplates:XCAStore.shared.templates];
                    [XCANativeTestQueueV33.shared offerCommittedRows:records rawMessages:messages ?: @[] context:runtime.nativeTestContext];
                    for (NSDictionary *record in records) if (![XCANativeTestQueueV33.shared hasDurableReceiptForRecord:record]) {
                        [XCADurableInboxV33.shared deferCommittedOperation:scoped[@"operationID"] ?: @"" account:runtime.runAccountID];
                        XCAEvent(runtime, @"native_test_intake_deferred_v33", @{
                            @"operationID":scoped[@"operationID"] ?: @"", @"reason":@"execution_admission_not_saved",
                            @"commentID":record[@"identity"][@"commentID"] ?: @"", @"pagingFrontierAdvanceAllowed":@NO });
                        break;
                    }
                }
                XCAChanged(runtime);
            };
            if (NSThread.isMainThread) record(); else dispatch_async(dispatch_get_main_queue(),record);
        });
        __weak XCARuntime *notificationRuntime=self;
        XCANativeTestQueueV33.shared.contextValidator = ^BOOL(NSDictionary *context) {
            XCARuntime *runtime = notificationRuntime;
            NSDictionary *monitor = XCADurableInboxV33.shared.monitoringContext;
            return runtime.nativeExecutionTestEnabled && runtime.analyzing &&
                [runtime.analysisScenario isEqual:@"backend_arrival_headless_read"] &&
                [context[@"runID"] isEqual:runtime.runID] && [context[@"accountID"] isEqual:runtime.runAccountID] &&
                [monitor[@"monitoringEnabled"] boolValue] && ![monitor[@"storageFailure"] boolValue] &&
                [context[@"enableEpoch"] isEqual:monitor[@"enableEpoch"]];
        };
        // The queue separately gates mutations on foreground state. This scope
        // validator also accepts receipts for the retained current run.
        XCANativeTestQueueV33.shared.receiptContextValidatorV44 = XCANativeTestQueueV33.shared.contextValidator;
        XCANativeTestQueueV33.shared.eventObserver = ^(NSString *kind, NSDictionary *detail) {
            XCAEvent(notificationRuntime, kind, detail); XCAChanged(notificationRuntime);
        };
        XCASystemNotificationV21.shared.envelopeObserved=^(NSDictionary *envelope, NSDictionary *capture) {
            void (^record)(void)=^{
                XCARuntime *runtime=notificationRuntime;
                if (!XCAActive(runtime) || !runtime.backendArrivalAnalysisEnabled ||
                    ![capture[@"runID"] isEqual:runtime.runID] || ![capture[@"accountID"] isEqual:runtime.runAccountID]) return;
                NSString *source=capture[@"source"] ?: capture[@"eventSource"] ?: @"app_notification_envelope";
                NSTimeInterval at=[capture[@"capturedAt"] doubleValue];
                if (!at || at<runtime.runStart) return;
                XCAScanIngressTree(envelope,source,at);
            };
            if (NSThread.isMainThread) record(); else dispatch_async(dispatch_get_main_queue(),record);
        };
        [XCASystemNotificationV21.shared install];
        XCANetworkObservationV33.shared.requestMetadataObserved=^(NSDictionary *capture) {
            XCARequestConstructionObserveNetworkV33(capture);
            XCAMessagePagingObserveNetworkV33(capture);
        };
        XCANetworkObservationV33.shared.payloadObserved=^(NSDictionary *envelope,NSDictionary *capture) {
            void (^record)(void)=^{
                XCARuntime *runtime=notificationRuntime;
                if (!XCAActive(runtime) || !runtime.backendArrivalAnalysisEnabled ||
                    ![capture[@"runID"] isEqual:runtime.runID] || ![capture[@"accountID"] isEqual:runtime.runAccountID]) return;
                NSTimeInterval at=[capture[@"capturedAt"] doubleValue];
                if (!isfinite(at) || at<runtime.runStart) return;
                XCAListIdentityObservePayloadV33(envelope,capture);
                XCARequestConstructionObserveResponseV33(envelope,capture);
                XCAMessagePagingObserveResponseV33(envelope,capture);
                NSString *source=capture[@"eventSource"] ?: capture[@"source"] ?: @"network_read_response";
                BOOL contaminated=runtime.backendEvidenceContaminated || [capture[@"pageContaminated"] boolValue] ||
                    ![capture[@"pageContextVerified"] boolValue];
                XCAScanIngressTreeWithPageContextV23(envelope,source,at,contaminated);
            };
            if (NSThread.isMainThread) record(); else dispatch_async(dispatch_get_main_queue(),record);
        };
        [XCANetworkObservationV33.shared install];
        XCAWorkflowV11.shared.currentAccount = ^NSString *{ return XCAAccountID() ?: @""; };
        __weak XCARuntime *weakRuntime = self;
        XCAWorkflowV11.shared.changed = ^{
            XCARuntime *runtime = weakRuntime;
            if ([runtime.analysisScenario hasPrefix:@"backend_arrival_"]) return;
            if ([runtime.analysisScenario isEqualToString:@"manual_native_chain_capture"]) return;
            runtime.analyzing = XCAWorkflowV11.shared.enabled;
        runtime.diag[@"workflow"] = XCAWorkflowV11.shared.diagnostics;
            runtime.detailsStatus = XCAWorkflowV11.shared.status;
        XCASetPhase(runtime, runtime.analyzing ? XCAAnalysisPhaseComment : XCAAnalysisPhaseIdle, XCAWorkflowV11.shared.status);
        };
        XCAWorkflowV11.shared.executionStep=^BOOL{
            XCARuntime *runtime=weakRuntime;
            if (!runtime.executionVerificationEnabled || !XCAActive(runtime)) return NO;
            if (XCASingleVerification.sharedVerification.busy) return YES;
            if (runtime.executionVerificationOffered) return NO;
            NSDictionary *selected=nil;
            for (NSDictionary *row in runtime.verificationRows.allValues) {
                if (![row[@"classification"] isEqual:@"eligible"] || ![row[@"freshForRun"] boolValue] ||
                    ![row[@"userID"] isEqual:@"6733706a000000001d02c75e"] ||
                    ![row[@"accountID"] isEqual:runtime.runAccountID] ||
                    [runtime.manualCandidateConflicts containsObject:row[@"commentID"]]) continue;
                if (!selected || [row[@"timestamp"] doubleValue]>[selected[@"timestamp"] doubleValue] ||
                    ([row[@"timestamp"] doubleValue]==[selected[@"timestamp"] doubleValue] && [row[@"commentID"] compare:selected[@"commentID"]]==NSOrderedDescending)) selected=row;
            }
            if (!selected) return NO;
            runtime.executionVerificationOffered=YES;
            NSDictionary *context=@{@"runID":runtime.runID,@"accountID":runtime.runAccountID,@"runStart":@(runtime.runStart)};
            NSDictionary *probe=[XCADependencyProbe.sharedProbe inspectCandidate:selected runContext:context];
            if (![probe[@"probeAccepted"] boolValue]) {
                [XCASingleVerification.sharedVerification recordSkippedCandidate:selected reason:probe[@"reason"] ?: @"dependencies_not_verified"];
                [runtime.verificationRows removeAllObjects];
                return NO;
            }
            NSString *text=XCAStore.shared.templates.firstObject;
            if (!text.length) {
                [XCASingleVerification.sharedVerification recordSkippedCandidate:selected reason:@"text_template_missing"];
                [runtime.verificationRows removeAllObjects];
                return NO;
            }
            NSError *error=nil; id card=nil;
            runtime.cardConstructionProbeActive=YES;
            @try { card=[XCACardCalibration.sharedCalibration prepareNativeCardForCandidate:selected
                nativeInteraction:selected[@"nativeInteractionObject"] runContext:context error:&error]; }
            @finally { runtime.cardConstructionProbeActive=NO; }
            if (!card) {
                [XCASingleVerification.sharedVerification recordSkippedCandidate:selected reason:error.userInfo[@"reason"] ?: @"card_preparation_failed"];
                [runtime.verificationRows removeAllObjects];
                return NO;
            }
            [XCASingleVerification.sharedVerification offerCandidate:selected facts:probe card:card text:text];
            [runtime.verificationRows removeAllObjects];
            return XCASingleVerification.sharedVerification.busy;
        };
        [XCANoteResolver.shared installPassiveHooks];
        [XCANativeCapture.shared install];
        [XCARouteCapture.shared install];
        XCARouteCapture.shared.originIdentityObserved=^(NSDictionary *identity) {
            XCARuntime *runtime=weakRuntime;
            if (!runtime.manualCaptureEnabled || !XCAActive(runtime) || runtime.selectedCandidateKey.length ||
                ![identity[@"runID"] isEqual:runtime.runID] || ![identity[@"accountID"] isEqual:runtime.runAccountID]) return;
            NSDictionary *candidate=runtime.manualCandidateFacts[identity[@"commentID"]];
            if (![candidate[@"userID"] isEqual:identity[@"userID"]] || ![candidate[@"noteID"] isEqual:identity[@"noteID"]]) return;
            XCABindManualFacts(candidate,@"profile_origin_exact_identity",NO);
        };
        self.diag[@"accountSelector"] = @"XYSessionManager.sharedManager.user.userId";
        [self.durableRestoreTimer invalidate];
        __weak XCARuntime *restoreRuntime = self;
        self.durableRestoreTimer = [NSTimer timerWithTimeInterval:2.0 repeats:YES block:^(__unused NSTimer *timer) {
            XCARuntime *runtime = restoreRuntime;
            if (!runtime || runtime.analyzing || !XCADurableInboxV33.shared.monitoringEnabled ||
                UIApplication.sharedApplication.applicationState != UIApplicationStateActive || !XCAAccountID().length) return;
            runtime.analysisScenario = @"backend_arrival_headless_read";
            [runtime startAnalysis];
        }];
        [NSRunLoop.mainRunLoop addTimer:self.durableRestoreTimer forMode:NSRunLoopCommonModes];
        XCAChanged(self);
    });
#endif
}
- (void)startAnalysis {
#if XCA_PRODUCTION_AUTOMATION
    dispatch_async(dispatch_get_main_queue(), ^{ [self startProductionV36:nil]; });
    return;
#else
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.analyzing) return;
        XCAStopInteractionDetailsV10();
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive || !XCAAccountID().length) {
            XCASetPhase(self, XCAAnalysisPhaseIdle, @"请在小红书前台并登录后开始采集。"); return;
        }
        if ([self.analysisScenario isEqual:@"backend_arrival_headless_read"] &&
            ![XCADurableInboxV33.shared beginAccount:XCAAccountID() now:NSDate.date.timeIntervalSince1970]) {
            XCASetPhase(self, XCAAnalysisPhaseIdle, @"账号监听状态保存失败"); return;
        }
        [self.probeKeys removeAllObjects]; [self.nativeResultKeys removeAllObjects]; [self.ingressIdentityKeys removeAllObjects]; self.diag[@"duplicateNativeResultCount"] = @0; @synchronized (self.followSignals) { [self.followSignals removeAllObjects]; } [self.sendOperations removeAllObjects]; [self.messageOperations removeAllObjects];
        self.selectedCandidateKey = nil;
        self.comparisonNavigated = NO;
        self.analyzing = YES; self.runStart = NSDate.date.timeIntervalSince1970; [self.seenCommentIDs removeAllObjects]; [self.seenReplyFilterKeys removeAllObjects];
        self.backendEvidenceContaminated = NO;
        self.backendSuspended=NO;
        self.backendPathHits=[NSMutableDictionary dictionary];
        self.backendPathSourceKeys=[NSMutableSet set];
        self.runID = NSUUID.UUID.UUIDString;
        self.runAccountID = XCAAccountID();
        [XCAArrivalIdentityV20.sharedAnalysis resetForRun:self.backendArrivalAnalysisEnabled ?
            @{@"runID":self.runID,@"accountID":self.runAccountID,@"runStart":@(self.runStart),@"scenario":self.analysisScenario} : nil];
        [XCASystemNotificationV21.shared startRun:@{@"runID":self.runID,@"accountID":self.runAccountID,
            @"runStart":@(self.runStart),@"scenario":self.analysisScenario}];
        [XCANetworkObservationV33.shared startRun:@{@"runID":self.runID,@"accountID":self.runAccountID,
            @"runStart":@(self.runStart),@"scenario":self.analysisScenario,
            @"calibrating":@(!self.lightweightIntakeEnabled)}];
        XCAResetReadResponseV22();
        XCAResetListCalibrationV23();
        XCAResetHostNetworkCalibrationV23();
        XCAResetListIdentityV33();
        XCAResetRequestConstructionV33();
        XCAResetHeadlessReadV33();
        XCAResetMessagePagingV33();
        [XCANoteResolver.shared reset];
        [self beginForegroundGuard];
        self.contextNoteID = nil; self.contextOwnerID = nil; self.pendingCommentID = nil; self.pendingUserID = nil; self.pendingNoteID = nil; self.profileUserID = nil; self.chatUserID = nil; self.diag[@"runStart"] = @(self.runStart); self.diag[@"sendObserved"] = @NO;
        self.diag[@"pluginVersion"] = XCAPluginVersion;
        self.diag[@"mediaAnalysis"] = @"photo/video note context";
        self.diag[@"currentAccountID"] = self.runAccountID ?: @"unverified";
        self.diag[@"runID"] = self.runID;
        for (NSString *key in @[@"targetUserID",@"targetCommentID",@"targetNoteID"]) [self.diag removeObjectForKey:key];
        self.diag[@"profileFollowActionObserved"] = @NO;
        self.diag[@"commentCardSendObserved"] = @NO;
        for (NSString *key in @[@"matchedFollowStateChangeObserved",@"comment_cardSubmitted",@"textSubmitted",@"comment_cardAckClassification",@"textAckClassification",@"captureMode",@"manualCaptureSummary"]) [self.diag removeObjectForKey:key];
        self.inboxCandidates = [NSMutableDictionary dictionary];
        self.manualCandidateFacts = [NSMutableDictionary dictionary];
        self.manualCandidateConflicts = [NSMutableSet set];
        self.dependencyPlans = [NSMutableDictionary dictionary];
        self.verificationRows=[NSMutableDictionary dictionary]; self.executionVerificationOffered=NO;
        [self.diag removeObjectForKey:@"dependencyInspectionSummary"];
        [self.diag removeObjectForKey:@"cardCalibrationSummary"];
        self.cardConstructionProbeActive=NO;
        [self.diag removeObjectForKey:@"lastDependencyProbeRejection"];
        [self.diag removeObjectForKey:@"lastTargetSelectionResult"];
        self.diag[@"nativeAvatarActionObserved"]=@NO;
        self.diag[@"matchedFollowCallStarted"]=@NO;
        [self.diag removeObjectForKey:@"noteCaptureDiagnostics"];
        [self.noteOwners removeAllObjects]; [self.conflictedNoteIDs removeAllObjects]; [self.filteredCandidateKeys removeAllObjects];
        [self.noteMedia removeAllObjects];
        [self.mediaObservationKeys removeAllObjects];
        [self.seenIngressKeys removeAllObjects];
        self.contextMediaKind = nil;
        self.pendingMediaInfo = nil;
        [self.verifiedOwnerNoteKeys removeAllObjects];
        self.lastCenterSnapshot = nil;
        self.pendingOwnershipVerified = NO;
        self.diag[@"ownershipVerified"] = @NO;
        self.diag[@"inboxCandidateCount"] = @0;
        self.diag[@"filteredReplyCount"] = @0;
        for (NSString *key in @[@"profileUserID", @"chatReceiverID", @"lastCommentID", @"lastCommentUserID", @"targetSource", @"followStepObserved", @"shareStepObserved", @"commentPageVisible", @"messageCenterObserved", @"messageCenterOwnerMatched", @"commentBadgeIncreaseObserved", @"commentAndMentionCount", @"mediaKind", @"mediaSource", @"mediaNoteID", @"chatUserModelObserved"]) [self.diag removeObjectForKey:key];
        self.diag[@"analysisScenario"] = self.analysisScenario;
        self.diag[@"detailsReplayReady"] = @NO;
        self.detailsStatus = @"使用消息页面现有原生入口读取评论列表";
        self.diag[@"startScreen"] = NSStringFromClass(XCATopController().class) ?: @"unknown";
        self.diag[@"navigation"] = XCANavigationDiagnostics();
        self.diag[@"businessActionsEnabled"] = @(self.executionVerificationEnabled);
        self.diag[@"pageIndependentObservation"] = @(self.backendArrivalAnalysisEnabled &&
            ![self.analysisScenario isEqual:@"backend_arrival_list_calibration"]);
        self.diag[@"navigationByAnalysis"] = @NO;
        XCAChanged(self);
        XCAEvent(self, @"analysis_started", @{ @"runStart":@(self.runStart), @"accountID":self.runAccountID,
            @"startScreen":self.diag[@"startScreen"], @"diagnostics":self.diag.copy });
        if (self.backendArrivalAnalysisEnabled) {
            [XCAWorkflowV11.shared stopWithReason:@"仅接收到达分析"];
            [XCANativeCapture.shared resetForRun:nil]; [XCARouteCapture.shared resetForRun:nil];
            [XCADependencyProbe.sharedProbe resetForRun:nil]; [XCACardCalibration.sharedCalibration resetForRun:nil];
            [XCASingleVerification.sharedVerification resetForRun:nil];
            [self configureNativeTestQueue];
            self.diag[@"businessActionsEnabled"]=@(self.nativeExecutionTestEnabled);
            self.diag[@"navigationByAnalysis"]=@NO;
            BOOL calibrating=[self.analysisScenario isEqual:@"backend_arrival_list_calibration"];
            BOOL headless=[self.analysisScenario isEqual:@"backend_arrival_headless_read"];
            self.detailsStatus=headless ? @"准备前台原生只读基线" :
                (calibrating ? @"等待原生评论列表加载与刷新" : @"仅观察原生新到达事件");
            XCAEvent(self,@"backend_arrival_analysis_started",@{@"pluginInitiatedFollowOrSend":@NO,
                @"navigationByAnalysis":@NO,@"caseLabelIsGroundTruthFromUser":@YES,@"caseLabelProvesClassification":@NO});
            if (calibrating) XCAEvent(self,@"backend_list_calibration_started",@{@"activeReadInvoked":@NO,
                @"pageIndependentIdentityProven":@NO,@"scenarioLabelIsClassificationProof":@NO});
            XCASetPhase(self,XCAAnalysisPhaseComment,calibrating ? @"列表入口校准已开启" : @"到达分析已开启，等待新评论");
            NSString *headlessRunID = self.runID.copy;
            if (headless) dispatch_async(dispatch_get_main_queue(), ^{
                if ([headlessRunID isEqual:self.runID] && self.backendArrivalAnalysisEnabled)
                    XCAHeadlessReadInitialProbeV33();
            });
            return;
        }
        if ([self.analysisScenario isEqualToString:@"manual_native_chain_capture"]) {
            [XCANativeCapture.shared resetForRun:@{@"runID":self.runID,@"accountID":self.runAccountID,@"runStart":@(self.runStart)}];
            [XCARouteCapture.shared resetForRun:@{@"runID":self.runID,@"accountID":self.runAccountID,@"runStart":@(self.runStart)}];
            self.diag[@"captureMode"]=@"passive_manual_native_chain";
            self.diag[@"captureContinuesAcrossManualNavigation"]=@YES;
            XCAEvent(self,@"manual_capture_started",@{@"pluginInitiatedFollowOrSend":@NO,@"autoListEntryAndReturn":@NO});
            XCASetPhase(self,XCAAnalysisPhaseComment,@"原生动作采集中，等待选择新一级评论");
            return;
        }
        [XCANativeCapture.shared resetForRun:nil];
        [XCARouteCapture.shared resetForRun:nil];
        [XCADependencyProbe.sharedProbe resetForRun:self.dependencyInspectionEnabled ?
            @{@"runID":self.runID,@"accountID":self.runAccountID,@"runStart":@(self.runStart)} : nil];
        [XCACardCalibration.sharedCalibration resetForRun:[@[@"native_card_calibration",@"single_native_verification"] containsObject:self.analysisScenario] ?
            @{@"runID":self.runID,@"accountID":self.runAccountID,@"runStart":@(self.runStart)} : nil];
        [XCASingleVerification.sharedVerification resetForRun:self.executionVerificationEnabled ?
            @{@"runID":self.runID,@"accountID":self.runAccountID,@"runStart":@(self.runStart)} : nil];
        [XCAWorkflowV11.shared startWithAccount:self.runAccountID];
        self.analyzing = XCAWorkflowV11.shared.enabled;
        if (!self.analyzing) { [self.foregroundGuard invalidate]; self.foregroundGuard = nil; }
        XCASetPhase(self, self.analyzing ? XCAAnalysisPhaseComment : XCAAnalysisPhaseIdle, XCAWorkflowV11.shared.status);
    });
#endif
}
- (void)stopAnalysis {
#if XCA_PRODUCTION_AUTOMATION
    dispatch_async(dispatch_get_main_queue(), ^{ [self stopProductionV36]; });
#else
    dispatch_async(dispatch_get_main_queue(), ^{
    [XCANativeTestQueueV33.shared stop];
    BOOL wasAnalyzing = self.analyzing;
    if (self.manualCaptureEnabled) self.diag[@"noteCaptureDiagnostics"]=
        [XCANoteResolver.shared diagnosticsForNoteID:self.pendingNoteID ?: @"" accountID:self.runAccountID ?: @""];
    [XCAWorkflowV11.shared stopWithReason:@"总开关已关闭"];
    if (wasAnalyzing) XCAEvent(self, @"analysis_stopped", @{ @"reason":@"user_stopped" });
    self.analyzing = NO; XCASetPhase(self, XCAAnalysisPhaseIdle, @"已停止，可导出本轮日志");
    [XCANativeCapture.shared resetForRun:nil];
    [XCARouteCapture.shared resetForRun:nil];
    [XCADependencyProbe.sharedProbe resetForRun:nil];
    [XCACardCalibration.sharedCalibration resetForRun:nil];
    [XCASingleVerification.sharedVerification resetForRun:nil]; [self.verificationRows removeAllObjects];
    [XCAArrivalIdentityV20.sharedAnalysis resetForRun:nil];
    [XCASystemNotificationV21.shared stopRun];
    [XCANetworkObservationV33.shared stopRun];
    XCAStopReadResponseV22();
    XCAStopListCalibrationV23();
    XCAStopHostNetworkCalibrationV23();
    XCAStopHeadlessReadV33();
    XCAStopRequestConstructionV33();
    XCAStopListIdentityV33();
    XCAStopMessagePagingV33();
    XCAStopInteractionDetailsV10();
    [self.foregroundGuard invalidate]; self.foregroundGuard = nil;
});
#endif
}
- (BOOL)setPersistentMonitoringEnabled:(BOOL)enabled error:(NSError **)error {
    if (![XCADurableInboxV33.shared setMonitoringEnabled:enabled error:error]) return NO;
    if (enabled) {
        if (!self.analyzing) { self.analysisScenario = @"backend_arrival_headless_read"; [self startAnalysis]; }
    } else [self stopAnalysis];
    return YES;
}
- (void)setAnalysisScenario:(NSString *)scenario {
    NSArray *allowed = @[@"backend_arrival_headless_read",@"backend_arrival_list_calibration",@"backend_arrival_own_root",@"backend_arrival_other_reply",@"backend_arrival_own_reply"];
    if (!NSThread.isMainThread || self.analyzing || ![allowed containsObject:scenario]) return;
    _analysisScenario = [scenario copy]; XCAChanged(self);
}
- (void)scanVisiblePage {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.analyzing && self.phase == XCAAnalysisPhaseComment) XCASetPhase(self, XCAAnalysisPhaseComment, @"分析中：等待另一台手机发来新评论，并打开自己的作品评论");
    });
}
- (void)readInteractionDetails {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([self.analysisScenario hasPrefix:@"backend_arrival_"]) return;
        if (self.manualCaptureEnabled) { XCASetPhase(self,self.phase,@"原生动作采集期间不自动切换页面"); return; }
        XCAReadDetailsV10();
    });
}
- (NSDictionary *)snapshotDiagnosticsForExport {
    if (!NSThread.isMainThread) {
        __block NSDictionary *snapshot;
        dispatch_sync(dispatch_get_main_queue(), ^{ snapshot = [self snapshotDiagnosticsForExport]; });
        return snapshot;
    }
#if XCA_AUTOMATION_TEST_V40
    NSMutableDictionary *snapshot = [XCATestDiagnosticsSnapshotV41(self) mutableCopy];
    // Full durable receipts are loaded only for an explicit export. Routine
    // UI publication stays cheap and may show a bounded recent-job window.
    snapshot[@"executionReceiptsV44"] = [XCANativeTestQueueV33.shared snapshot][@"durableExecutionReceipts"] ?: @[];
    snapshot[@"commentAuditCaptureFailuresV47"] = self.diag[@"commentAuditCaptureFailuresV47"] ?: @0;
    snapshot[@"timingSettingsV48"] = XCATimingSettingsV48.shared.diagnostics;
    return snapshot.copy;
#else
    return self.diagnostics;
#endif
}
@end

NSArray<UIWindow *> *XCAWindows(void) {
    NSMutableArray *result = [NSMutableArray array];
    if ([UIDevice.currentDevice.systemVersion compare:@"13.0" options:NSNumericSearch] != NSOrderedAscending) {
        NSMutableArray *active = [NSMutableArray array], *inactive = [NSMutableArray array];
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) if ([scene isKindOfClass:UIWindowScene.class]) {
            UIWindowScene *windowScene = (UIWindowScene *)scene;
            if (windowScene.activationState == UISceneActivationStateForegroundActive) [active addObjectsFromArray:windowScene.windows];
            else if (windowScene.activationState == UISceneActivationStateForegroundInactive) [inactive addObjectsFromArray:windowScene.windows];
        }
        if (active.count) [result addObjectsFromArray:active];
        else if (inactive.count) [result addObjectsFromArray:inactive];
    }
    else { [result addObjectsFromArray:UIApplication.sharedApplication.windows]; }
    return result;
}

UIViewController *XCATopController(void) {
    return XCANavigationTopController();
}
