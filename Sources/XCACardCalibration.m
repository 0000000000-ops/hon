#import "XCACardCalibration.h"
#import "XCARuntime.h"
#import "XCAWorkflowPolicyV11.h"
#import "XCAClassificationV11.h"
#import "XCAStore.h"
#import "XCAVersion.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>

static NSString *const CCCardClass = @"_TtC12XYMessageKit30ShareToMessageNoteCommentModel";
typedef id (*CCInitIMP)(id __attribute__((ns_consumed)), SEL) __attribute__((ns_returns_retained));

static NSString *CCClass(id object) {
    return object ? NSStringFromClass(object_getClass(object)) ?: @"unknown" : @"nil";
}

static const char *CCEncoding(id object, NSString *name) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name)) : NULL;
    return method ? method_getTypeEncoding(method) : NULL;
}

static BOOL CCABI(id object, NSString *name, const char *expected) {
    const char *actual = CCEncoding(object, name);
    return actual && strcmp(actual, expected) == 0;
}

static id CCObject(id object, NSString *name) {
    if (!CCABI(object, name, "@16@0:8")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *CCText(id value, NSUInteger limit) {
    return [value isKindOfClass:NSString.class] && [value length] <= limit ? [value copy] : @"";
}

static NSString *CCIdentity(id value) {
    NSString *text = CCText(value, 192);
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-:."];
    return text.length && [text rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound ? text : @"";
}

static NSString *CCID(id object, NSString *name) { return CCIdentity(CCObject(object, name)); }

static BOOL CCIsClass(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return object && cls && [object isKindOfClass:cls];
}

static NSString *CCAccount(void) {
    id manager = CCObject((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    id user = CCObject(manager, @"user");
    NSString *account = CCID(user, @"userId");
    return account.length ? account : CCID(user, @"userid");
}

static NSString *CCLinkNoteID(NSString *link) {
    if (!link.length || link.length > 512) return @"";
    NSURLComponents *parts = [NSURLComponents componentsWithString:link];
    if (![parts.scheme.lowercaseString isEqual:@"xhsdiscover"] || ![parts.host.lowercaseString isEqual:@"item"] ||
        parts.user.length || parts.password.length || parts.port || parts.fragment.length ||
        ![parts.percentEncodedPath isEqual:parts.path] || ![parts.path hasPrefix:@"/discovery."]) return @"";
    NSString *note = [parts.path substringFromIndex:[@"/discovery." length]];
    NSCharacterSet *nonHex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
    return note.length == 24 && [note rangeOfCharacterFromSet:nonHex].location == NSNotFound ? note.lowercaseString : @"";
}

static NSDictionary *CCURLShape(NSString *value) {
    NSURLComponents *parts = value.length ? [NSURLComponents componentsWithString:value] : nil;
    return @{@"present":@(value.length > 0), @"length":@(value.length),
        @"scheme":CCText(parts.scheme, 64), @"host":CCText(parts.host, 256), @"path":CCText(parts.path, 512),
        @"queryPresent":@(parts.query.length > 0), @"queryRecorded":@NO, @"userinfoRecorded":@NO};
}

static NSDictionary *CCSerializedIdentity(id serialized) {
    NSMutableDictionary *result = [@{@"parsed":@NO, @"returnedClass":CCClass(serialized),
        @"commentID":@"", @"noteID":@"", @"type":@"", @"keys":@[], @"rawSerializationRecorded":@NO} mutableCopy];
    if (![serialized isKindOfClass:NSString.class]) return result.copy;
    result[@"length"] = @([serialized length]);
    if ([serialized length] > 65536) { result[@"overLimit"] = @YES; return result.copy; }
    id json = [NSJSONSerialization JSONObjectWithData:[serialized dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    if (![json isKindOfClass:NSDictionary.class] || [json count] > 64) return result.copy;
    NSMutableArray *keys = [NSMutableArray array];
    for (id key in [json allKeys]) if ([key isKindOfClass:NSString.class] && [key length] <= 128) [keys addObject:key];
    result[@"parsed"] = @YES; result[@"keys"] = [keys sortedArrayUsingSelector:@selector(compare:)];
    result[@"commentID"] = CCIdentity(json[@"commentId"] ?: json[@"comment_id"]);
    result[@"noteID"] = CCIdentity(json[@"noteId"] ?: json[@"note_id"]);
    result[@"type"] = CCText(json[@"type"], 64);
    return result.copy;
}

static NSArray<NSString *> *CCSetterNames(void) {
    return @[@"setCommentId:", @"setNoteId:", @"setComment:", @"setCommentVersion:", @"setChannel:",
        @"setNoteType:", @"setMessageTypeStr:", @"setLink:", @"setCover:", @"setCommentContent:",
        @"setRealCommentContent:", @"setNoteTitle:", @"setNickname:", @"setCommentImageUrl:",
        @"setCommentImageWidth:", @"setCommentImageHeight:"];
}

static NSDictionary *CCCardABICatalog(Class cardClass, NSMutableArray *unsupported) {
    NSMutableDictionary *catalog = [NSMutableDictionary dictionary];
    NSMutableDictionary *expected = [@{@"init":@"@16@0:8", @"associateCommentJsonString":@"@16@0:8"} mutableCopy];
    for (NSString *selector in CCSetterNames()) expected[selector] = @"v24@0:8@16";
    for (NSString *selector in expected) {
        Method method = cardClass ? class_getInstanceMethod(cardClass, NSSelectorFromString(selector)) : NULL;
        const char *encoding = method ? method_getTypeEncoding(method) : NULL;
        NSString *actual = encoding ? [NSString stringWithUTF8String:encoding] : @"missing";
        catalog[selector] = actual;
        if (![actual isEqual:expected[selector]]) [unsupported addObject:selector];
    }
    Method typed = cardClass ? class_getInstanceMethod(cardClass, NSSelectorFromString(@"initWithCommentModel:noteModel:")) : NULL;
    const char *typedEncoding = typed ? method_getTypeEncoding(typed) : NULL;
    catalog[@"initWithCommentModel:noteModel:"] = typedEncoding ? [NSString stringWithUTF8String:typedEncoding] : @"missing";
    return catalog.copy;
}

static BOOL CCOwnRootMatchesCandidate(id interaction, NSDictionary *candidate, NSDictionary *context) {
    NSDictionary *native = XCAClassifyInteractionV11(interaction, nil, context[@"accountID"]);
    return [native[@"classification"] isEqual:@"eligible"] &&
        [native[@"ownershipVerified"] boolValue] && [native[@"firstLevelVerified"] boolValue] &&
        [native[@"identityComplete"] boolValue] &&
        [native[@"userID"] isEqual:candidate[@"userID"]] &&
        [native[@"commentID"] isEqual:candidate[@"commentID"]] &&
        [native[@"noteID"] isEqual:candidate[@"noteID"]] &&
        [native[@"timestamp"] isEqual:candidate[@"timestamp"]] &&
        XCAWorkflowCommentFresh([native[@"timestamp"] doubleValue], [context[@"runStart"] doubleValue],
                                NSDate.date.timeIntervalSince1970);
}

static NSError *CCPreparationError(NSInteger code, NSString *reason) {
    return [NSError errorWithDomain:@"XCACardCalibration" code:code userInfo:@{@"reason":reason}];
}

@interface XCACardCalibration ()
@property(nonatomic, copy) NSDictionary *context;
@property(nonatomic, strong) NSMutableDictionary *snapshots;
@property(nonatomic, strong) NSMutableArray *hostEvidence;
@property(nonatomic, copy) NSDictionary *latest;
@property(nonatomic) BOOL inspecting;
@property(nonatomic, copy) NSString *mode;
- (BOOL)contextCurrent:(NSDictionary *)context;
- (NSString *)candidateRejection:(NSDictionary *)candidate runContext:(NSDictionary *)context;
- (id)buildLocalCardForCandidate:(NSDictionary *)candidate
              nativeInteraction:(id)interaction
                     runContext:(NSDictionary *)context
                   verification:(BOOL)verification
                       evidence:(NSDictionary * __autoreleasing *)output;
@end

@implementation XCACardCalibration
+ (instancetype)sharedCalibration {
    static id shared; static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; }); return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        _context = @{}; _snapshots = [NSMutableDictionary dictionary];
        _hostEvidence = [NSMutableArray array]; _latest = @{};
        _mode = @"native_card_calibration";
    }
    return self;
}

- (void)resetForRun:(NSDictionary *)context {
    if (!NSThread.isMainThread) return;
    self.context = context ? @{@"runID":CCIdentity(context[@"runID"]), @"accountID":CCIdentity(context[@"accountID"]),
        @"runStart":context[@"runStart"] ?: @0} : @{};
    if (context) {
        self.mode = XCARuntime.shared.analysisScenario ?: @"native_card_calibration";
        [self.snapshots removeAllObjects]; [self.hostEvidence removeAllObjects]; self.latest = @{};
    }
}

- (BOOL)contextCurrent:(NSDictionary *)context {
    XCARuntime *runtime = XCARuntime.shared;
    id top = XCATopController();
    BOOL allowedScreen = CCIsClass(top, @"XYPMMessageCenterViewController") ||
        CCIsClass(top, @"_TtC14XYMessageUIKit33InteractCommentAndATViewConroller");
    BOOL allowedMode = [@[@"native_card_calibration", @"single_native_verification"] containsObject:runtime.analysisScenario];
    return NSThread.isMainThread && runtime.analyzing && allowedMode &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive && allowedScreen &&
        CCIdentity(context[@"runID"]).length && CCIdentity(context[@"accountID"]).length &&
        [context[@"runID"] isEqual:self.context[@"runID"]] &&
        [context[@"accountID"] isEqual:self.context[@"accountID"]] &&
        [context[@"runID"] isEqual:runtime.diagnostics[@"runID"]] &&
        [context[@"accountID"] isEqual:CCAccount()] &&
        [context[@"runStart"] isKindOfClass:NSNumber.class] && [context[@"runStart"] isEqual:self.context[@"runStart"]];
}

- (NSString *)candidateRejection:(NSDictionary *)candidate runContext:(NSDictionary *)context {
    NSString *comment = CCIdentity(candidate[@"commentID"]), *note = CCIdentity(candidate[@"noteID"]);
    NSString *user = CCIdentity(candidate[@"userID"]), *account = CCIdentity(context[@"accountID"]);
    if (!comment.length || !note.length || !user.length || [user isEqual:account] ||
        ![candidate[@"classification"] isEqual:@"eligible"] || ![candidate[@"identityComplete"] boolValue] ||
        ![candidate[@"firstLevelVerified"] boolValue] || ![candidate[@"freshForRun"] boolValue] ||
        ![candidate[@"accountID"] isEqual:account] || ![candidate[@"runID"] isEqual:context[@"runID"]] ||
        !XCAWorkflowCommentFresh([candidate[@"timestamp"] doubleValue], [context[@"runStart"] doubleValue], NSDate.date.timeIntervalSince1970))
        return @"candidate_scope_unverified";
    return @"";
}

- (NSDictionary *)inspectCandidate:(NSDictionary *)candidate nativeInteraction:(id)interaction runContext:(NSDictionary *)context {
    if (self.inspecting || ![self contextCurrent:context])
        return @{@"probeAccepted":@NO, @"reason":@"inactive_run_account_or_screen"};
    NSString *rejection = [self candidateRejection:candidate runContext:context];
    if (rejection.length) return @{@"probeAccepted":@NO, @"reason":rejection};
    NSString *comment = CCIdentity(candidate[@"commentID"]), *note = CCIdentity(candidate[@"noteID"]);
    NSString *user = CCIdentity(candidate[@"userID"]);
    NSString *key = [NSString stringWithFormat:@"%@/%@/%@", user, comment, note];
    if (self.snapshots[key]) return self.snapshots[key];
    if (self.snapshots.count >= 64) return @{@"probeAccepted":@NO, @"reason":@"card_calibration_capacity"};
    self.inspecting = YES;
    @try {
        NSDictionary *result = nil;
        [self buildLocalCardForCandidate:candidate nativeInteraction:interaction runContext:context
                           verification:NO evidence:&result];
        if (!result) return @{@"probeAccepted":@NO, @"reason":@"native_card_row_read_exception"};
        if (![self contextCurrent:context]) return @{@"probeAccepted":@NO, @"reason":@"context_changed_during_card_calibration"};
        if (![result[@"probeAccepted"] boolValue]) return result;
        self.snapshots[key] = result; self.latest = result;
        [XCAStore.shared appendEvent:@"native_card_calibration_observed" detail:result];
        return result;
    } @finally { self.inspecting = NO; }
}

- (id)prepareNativeCardForCandidate:(NSDictionary *)candidate
                   nativeInteraction:(id)interaction
                          runContext:(NSDictionary *)context
                               error:(NSError **)error {
    if (error) *error = nil;
    if (self.inspecting || ![self contextCurrent:context] ||
        ![XCARuntime.shared.analysisScenario isEqual:@"single_native_verification"]) {
        if (error) *error = CCPreparationError(1, @"inactive_run_account_or_screen");
        return nil;
    }
    NSString *rejection = [self candidateRejection:candidate runContext:context];
    if (rejection.length) {
        if (error) *error = CCPreparationError(2, rejection);
        return nil;
    }
    self.inspecting = YES;
    NSDictionary *evidence = nil;
    id card = nil;
    @try {
        card = [self buildLocalCardForCandidate:candidate nativeInteraction:interaction
                                      runContext:context verification:YES evidence:&evidence];
        if (!card || !evidence || ![evidence[@"nativeSerializationIdentityVerified"] boolValue]) {
            if (error) *error = CCPreparationError(3, evidence[@"reason"] ?: @"native_card_materialization_unverified");
            return nil;
        }
        if (![self contextCurrent:context] || !CCOwnRootMatchesCandidate(interaction, candidate, context)) {
            if (error) *error = CCPreparationError(4, @"context_or_native_row_changed_during_preparation");
            return nil;
        }
        NSMutableDictionary *event = [evidence mutableCopy];
        event[@"preparedForVerification"] = @YES;
        event[@"preparedNotSent"] = @YES;
        event[@"pluginInitiatedRequest"] = @NO;
        [XCAStore.shared appendEvent:@"native_card_prepared_for_verification" detail:event.copy];
        self.latest = event.copy;
        return card;
    } @catch (__unused NSException *exception) {
        if (error) *error = CCPreparationError(5, @"native_card_preparation_exception");
        return nil;
    } @finally {
        self.inspecting = NO;
    }
}

- (id)buildLocalCardForCandidate:(NSDictionary *)candidate nativeInteraction:(id)interaction
                     runContext:(NSDictionary *)context verification:(BOOL)verification
                       evidence:(NSDictionary * __autoreleasing *)output {
    NSString *comment = CCIdentity(candidate[@"commentID"]), *note = CCIdentity(candidate[@"noteID"]);
    NSString *user = CCIdentity(candidate[@"userID"]), *account = CCIdentity(context[@"accountID"]);
    id preparedCard = nil;
    @try {
        if (!CCIsClass(interaction, @"_TtC12XYMessageKit20InteractMessageModel"))
            { if (output) *output = @{@"probeAccepted":@NO, @"reason":@"native_row_unverified"}; return nil; }
        if (verification && (!CCOwnRootMatchesCandidate(interaction, candidate, context) ||
            ![candidate[@"ownershipVerified"] boolValue])) {
            if (output) *output = @{@"probeAccepted":@NO, @"reason":@"native_own_root_scope_unverified"};
            return nil;
        }
        id rowUser = CCObject(interaction, @"userInfo"), content = CCObject(interaction, @"contentInfo");
        id cover = CCObject(interaction, @"coverInfo");
        if (![CCID(rowUser, @"userId") isEqual:user] || ![CCID(content, @"id") isEqual:comment] ||
            ![CCID(cover, @"id") isEqual:note])
            { if (output) *output = @{@"probeAccepted":@NO, @"reason":@"native_row_identity_conflict"}; return nil; }
        NSString *link = CCText(CCObject(content, @"link"), 512), *linkNote = CCLinkNoteID(link);
        NSString *commentText = CCText(CCObject(content, @"content"), 4096);
        NSString *image = CCText(CCObject(cover, @"image"), 1024), *nickname = CCText(CCObject(rowUser, @"nickname"), 256);
        NSMutableDictionary *evidence = [@{@"probeAccepted":@YES,
            @"scenario":verification ? @"single_native_verification" : @"native_card_calibration",
            @"pluginVersion":XCAPluginVersion, @"runID":context[@"runID"], @"accountID":account,
            @"userID":user, @"commentID":comment, @"noteID":note, @"rowIdentityComplete":@YES,
            @"parsedLinkNoteID":linkNote, @"linkMatchesNote":@([linkNote isEqual:note]),
            @"contentLink":CCURLShape(link), @"coverImage":CCURLShape(image),
            @"noteTitleGetterPresent":@(CCABI(cover, @"title", "@16@0:8")),
            @"noteTitleAvailable":@NO, @"noteTitleValue":@"", @"noteTitleRequiredByCalibration":@NO,
            @"constructionSource":@"temporary_local_card_from_already_populated_row",
            @"constructorSelector":@"init", @"typedCommentNoteConstructorInvoked":@NO,
            @"hostConstructedCard":@NO, @"pluginConstructedCardForDryRun":@NO,
            @"pluginConstructedCardForVerification":@NO,
            @"preparedForVerification":@NO,
            @"nativeCardConstructed":@NO, @"serializationInvokedByProbe":@NO,
            @"sent":@NO, @"followOrSendInvoked":@NO, @"pluginInitiatedRequest":@NO,
            @"subscriptionByObserver":@NO, @"navigationByProbe":@NO, @"persistentNativeObjectRetention":@NO,
            @"temporaryCaptureRetentionPossible":@YES,
            @"cardIdentityComplete":@NO, @"sendReadinessVerified":@NO, @"recipientDeliveryProven":@NO,
            @"capturedAt":@(NSDate.date.timeIntervalSince1970)} mutableCopy];
        Class cardClass = NSClassFromString(CCCardClass);
        NSMutableArray *unsupported = [NSMutableArray array];
        evidence[@"selectorEncodings"] = CCCardABICatalog(cardClass, unsupported);
        evidence[@"unsupportedSelectors"] = unsupported.copy;
        if (!cardClass || unsupported.count) evidence[@"reason"] = @"native_card_abi_unsupported";
        else if (![linkNote isEqual:note]) evidence[@"reason"] = @"native_card_link_identity_conflict";
        else {
            @try {
                id card = ((CCInitIMP)objc_msgSend)([cardClass alloc], @selector(init));
                evidence[@"nativeCardConstructed"] = @(CCIsClass(card, CCCardClass));
                evidence[@"pluginConstructedCardForDryRun"] = @(!verification && card != nil);
                evidence[@"pluginConstructedCardForVerification"] = @(verification && card != nil);
                if (!CCIsClass(card, CCCardClass)) evidence[@"reason"] = @"native_card_initializer_returned_unexpected_object";
                else {
                    // Match the observed native card path, including an empty direct noteId.
                    NSArray *values = @[comment, NSNull.null, NSNull.null, @0, @6, @"normal", @"interactive_Lenovo_comments",
                        link, image, commentText, @"", @"", nickname, @"", @0, @0];
                    NSArray *names = CCSetterNames();
                    NSMutableArray *invoked = [NSMutableArray array];
                    for (NSUInteger index = 0; index < names.count; index++) {
                        id value = values[index] == NSNull.null ? nil : values[index];
                        ((void (*)(id, SEL, id))objc_msgSend)(card, NSSelectorFromString(names[index]), value);
                        [invoked addObject:names[index]];
                    }
                    evidence[@"invokedSetterSelectors"] = invoked.copy;
                    NSString *cardComment = CCID(card, @"commentId"), *nativeNote = CCID(card, @"noteId");
                    NSString *cardLinkNote = CCLinkNoteID(CCText(CCObject(card, @"link"), 512));
                    evidence[@"nativeCommentID"] = cardComment; evidence[@"nativeNoteID"] = nativeNote;
                    evidence[@"nativeCardLinkNoteID"] = cardLinkNote;
                    evidence[@"nativeCardClass"] = CCClass(card);
                    evidence[@"nativeTitleGetterPresent"] = @(CCABI(card, @"noteTitle", "@16@0:8"));
                    evidence[@"nativeTitleValue"] = CCText(CCObject(card, @"noteTitle"), 4096);
                    BOOL identity = [cardComment isEqual:comment] && [cardLinkNote isEqual:note] &&
                        (!nativeNote.length || [nativeNote isEqual:note]);
                    evidence[@"cardIdentityComplete"] = @(identity);
                    id serialized = ((id (*)(id, SEL))objc_msgSend)(card, NSSelectorFromString(@"associateCommentJsonString"));
                    evidence[@"serializationInvokedByProbe"] = @YES;
                    NSDictionary *serializedIdentity = CCSerializedIdentity(serialized);
                    evidence[@"serializedIdentity"] = serializedIdentity;
                    BOOL serialMatches = [serializedIdentity[@"parsed"] boolValue] &&
                        [serializedIdentity[@"commentID"] isEqual:comment] &&
                        (![serializedIdentity[@"noteID"] length] || [serializedIdentity[@"noteID"] isEqual:note]) &&
                        (!verification || [serializedIdentity[@"type"] isEqual:@"shareComment"]);
                    evidence[@"serializationIdentityMatches"] = @(serialMatches);
                    evidence[@"nativeSerializationIdentityVerified"] = @(identity && serialMatches);
                    evidence[@"serializedTypeRequiredByCalibration"]=@NO;
                    evidence[@"serializedTypeRequiredByVerification"]=@(verification);
                    evidence[@"cardTransportVerified"]=@NO;
                    evidence[@"reason"] = identity && serialMatches ? @"local_card_identity_and_serialization_verified" :
                        @"local_card_identity_or_serialization_unverified";
                    if (identity && serialMatches) preparedCard = card;
                }
            } @catch (NSException *exception) {
                evidence[@"reason"] = @"native_card_construction_exception";
                evidence[@"exceptionName"] = CCText(exception.name, 128);
                evidence[@"exceptionMessageRecorded"] = @NO;
            }
        }
        evidence[@"preparedForVerification"] = @(verification && preparedCard != nil);
        if (output) *output = evidence.copy;
        return preparedCard;
    } @catch (__unused NSException *exception) {
        if (output) *output = @{@"probeAccepted":@NO, @"reason":@"native_card_row_read_exception"};
        return nil;
    }
}

- (void)observeHostCardEvidence:(NSDictionary *)evidence {
    if (!NSThread.isMainThread || self.hostEvidence.count >= 64 ||
        ![evidence[@"runID"] isEqual:self.context[@"runID"]] ||
        ![evidence[@"accountID"] isEqual:self.context[@"accountID"]] ||
        [evidence[@"pluginConstructedCardForDryRun"] boolValue] ||
        [evidence[@"pluginConstructedCardForVerification"] boolValue] || [evidence[@"cardConstructionByProbe"] boolValue]) return;
    [self.hostEvidence addObject:evidence.copy];
}

- (NSDictionary *)diagnostics {
    return @{@"mode":self.mode ?: @"native_card_calibration", @"activeRun":self.context ?: @{},
        @"observedCandidates":@(self.snapshots.count), @"capacity":@64, @"latest":self.latest ?: @{},
        @"snapshots":self.snapshots.allValues ?: @[], @"hostCardEvidence":self.hostEvidence.copy,
        @"temporaryLocalConstructionOnly":@YES, @"businessActionsEnabled":@NO,
        @"followOrSendInvoked":@NO, @"pluginInitiatedRequest":@NO, @"subscriptionByObserver":@NO,
        @"navigationByProbe":@NO, @"persistentNativeObjectRetention":@NO,
        @"temporaryCaptureRetentionPossible":@YES, @"sendReadinessVerified":@NO};
}
@end
