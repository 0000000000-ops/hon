#import "XCAArrivalIdentityV20.h"
#import "XCARuntime.h"
#import "XCAStore.h"
#import "XCAClassificationV11.h"
#import "XCAWorkflowPolicyV11.h"
#import "XCAVersion.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>
#import <string.h>

static NSString *AIText(id value, NSUInteger limit) {
    if (![value isKindOfClass:NSString.class] || ![(NSString *)value length] ||
        [(NSString *)value length] > limit) return @"";
    NSString *s = [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!s.length || [s rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return @"";
    return s;
}

static NSString *AIID(id value) {
    NSString *s = AIText(value, 192);
    if (!s.length || [s rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) return @"";
    return s;
}

static NSString *AISource(id value, NSString *fallback) {
    NSString *s = AIText(value, 256);
    return s.length ? s : (fallback ?: @"arrival");
}

static BOOL AIObjectABI(id object, NSString *name) {
    if (!object) return NO;
    Method method = class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name));
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    return encoding && strcmp(encoding, "@16@0:8") == 0;
}

static id AIObject(id object, NSString *name) {
    if (!AIObjectABI(object, name)) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *AIIDGetter(id object, NSString *name) { return AIID(AIObject(object, name)); }

static NSNumber *AIIntegerGetter(id object, NSString *name) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name)) : NULL;
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    @try {
        if (encoding && !strcmp(encoding, "q16@0:8")) return @(((int64_t (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)));
        if (encoding && !strcmp(encoding, "Q16@0:8")) return @(((uint64_t (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)));
        if (encoding && !strcmp(encoding, "i16@0:8")) return @(((int32_t (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)));
    } @catch (__unused NSException *exception) {}
    return nil;
}

static void AICollectCounts(NSDictionary *dictionary, NSString *path, NSMutableDictionary *output, NSUInteger depth) {
    if (depth > 3 || output.count >= 24 || ![dictionary isKindOfClass:NSDictionary.class]) return;
    for (NSString *key in @[@"total", @"count", @"commentAndMetionCount", @"commentAndMentionCount", @"comment_count", @"commentCount", @"you", @"likeAndCollectCount", @"followCount"]) {
        id value = dictionary[key];
        if ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]) && [value doubleValue] >= 0 && [value doubleValue] <= 9.2233720368547758e18)
            output[[path stringByAppendingFormat:@"/%@", key]] = value;
    }
    for (NSString *key in @[@"fields", @"payload", @"decodedFields", @"you", @"counts", @"updateInfo", @"data"])
        if ([dictionary[key] isKindOfClass:NSDictionary.class])
            AICollectCounts(dictionary[key], [path stringByAppendingFormat:@"/%@", key], output, depth + 1);
}

static NSString *AIAlias(NSDictionary *dict, NSArray<NSString *> *aliases, BOOL *conflict, BOOL *present) {
    NSString *answer = @"";
    BOOL seen = NO;
    for (NSString *key in aliases) {
        id value = dict[key];
        if (!value) continue;
        NSString *candidate = AIID(value);
        if (!candidate.length) {
            if (present) *present = YES;
            if (value != NSNull.null && conflict) *conflict = YES;
            continue;
        }
        if (present) *present = YES;
        if (!seen) { answer = candidate; seen = YES; }
        else if (![answer isEqual:candidate] && conflict) *conflict = YES;
    }
    return answer;
}

static NSString *AITextAlias(NSDictionary *dict, NSArray<NSString *> *aliases) {
    for (NSString *key in aliases) {
        NSString *value = AIText(dict[key], 4096);
        if (value.length) return value;
    }
    return @"";
}

static double AINumber(NSDictionary *dict, NSArray<NSString *> *aliases) {
    double result = 0;
    BOOL seen = NO;
    for (NSString *key in aliases) {
        id value = dict[key];
        if (!value || value == NSNull.null) continue;
        if ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue])) {
            double seconds = [value doubleValue];
            seconds = seconds > 1000000000000.0 ? seconds / 1000.0 : seconds;
            if (seen && result != seconds) return 0;
            result = seconds; seen = YES;
        } else return 0;
    }
    return result;
}

static NSDictionary *AIContainer(NSDictionary *dict, NSArray<NSString *> *aliases, BOOL *conflict) {
    NSDictionary *result = nil;
    for (NSString *key in aliases) {
        id value = dict[key];
        if (!value || value == NSNull.null) continue;
        if (![value isKindOfClass:NSDictionary.class]) { if (conflict) *conflict = YES; continue; }
        if (!result) result = value;
        else if (![result isEqual:value] && conflict) *conflict = YES;
    }
    return result;
}

static NSString *AIMergeID(NSString *direct, NSString *nested, BOOL *conflict) {
    if (direct.length && nested.length && ![direct isEqual:nested] && conflict) *conflict = YES;
    return direct.length ? direct : nested;
}

static NSString *AINoteFromLink(NSString *link) {
    if (!link.length || link.length > 512) return @"";
    NSURLComponents *parts = [NSURLComponents componentsWithString:link];
    if (![parts.scheme.lowercaseString isEqual:@"xhsdiscover"] || ![parts.host.lowercaseString isEqual:@"item"] ||
        parts.user.length || parts.password.length || parts.port || parts.fragment.length ||
        ![parts.percentEncodedPath isEqual:parts.path] || ![parts.path hasPrefix:@"/discovery."]) return @"";
    NSString *note = [parts.path substringFromIndex:11];
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
    return note.length == 24 && [note rangeOfCharacterFromSet:bad].location == NSNotFound ? note.lowercaseString : @"";
}

static NSString *AIAccount(void) {
    Class managerClass = NSClassFromString(@"XYSessionManager");
    id manager = AIObject((id)managerClass, @"sharedManager");
    id user = AIObject(manager, @"user");
    NSString *account = AIIDGetter(user, @"userId");
    return account.length ? account : AIIDGetter(user, @"userid");
}

static NSString *AIClass(id object) { return object ? NSStringFromClass(object_getClass(object)) ?: @"unknown" : @"nil"; }

static BOOL AIContextCurrent(NSDictionary *context) {
    XCARuntime *runtime = XCARuntime.shared;
    NSString *scenario = runtime.analysisScenario ?: @"";
    NSString *run = AIID(context[@"runID"]), *account = AIID(context[@"accountID"]);
    NSString *runtimeRun = AIID(runtime.diagnostics[@"runID"]);
    BOOL mode = [scenario hasPrefix:@"backend_arrival_"];
    return NSThread.isMainThread && runtime.analyzing && mode &&
        ([runtime.analysisScenario hasPrefix:@"backend_arrival_"] || UIApplication.sharedApplication.applicationState == UIApplicationStateActive) &&
        run.length && account.length && [run isEqual:runtimeRun] && [account isEqual:AIAccount()] &&
        [context[@"runStart"] isKindOfClass:NSNumber.class] && isfinite([context[@"runStart"] doubleValue]) &&
        [context[@"runStart"] doubleValue] > 0;
}

static BOOL AICaptureCurrent(NSDictionary *context, NSTimeInterval at) {
    return AIContextCurrent(context) && isfinite(at) &&
        XCAWorkflowArrivalFresh(at, [context[@"runStart"] doubleValue], NSDate.date.timeIntervalSince1970);
}

static BOOL AIPageContaminated(BOOL supplied) {
    if (supplied) return YES;
    NSString *page = AIClass(XCATopController());
    return [page containsString:@"InteractCommentAndATViewConroller"] ||
        [page containsString:@"XYPFUser"];
}

static NSArray<NSString *> *AIMissingFields(NSString *comment, NSString *note, NSString *user,
    BOOL fresh, BOOL semantics, BOOL cardFields, BOOL conflict, BOOL contaminated) {
    NSMutableArray *missing = [NSMutableArray array];
    if (!comment.length) [missing addObject:@"commentID"];
    if (!note.length) [missing addObject:@"noteID"];
    if (!user.length) [missing addObject:@"commenterID"];
    if (!fresh) [missing addObject:@"freshNativeTimestamp"];
    if (!semantics) [missing addObject:@"nativeOwnRootSemanticProof"];
    if (!cardFields) [missing addObject:@"cardFieldsFromSameEnvelope"];
    if (conflict) [missing addObject:@"nonconflictingAliases"];
    if (contaminated) [missing addObject:@"upstreamObservationBeforeOpeningCommentOrProfilePage"];
    return missing.copy;
}

static NSDictionary *AIURLShape(NSString *link, NSString *noteID) {
    NSURLComponents *parts = link.length ? [NSURLComponents componentsWithString:link] : nil;
    return @{@"present":@(link.length > 0), @"length":@(link.length),
        @"scheme":AIText(parts.scheme, 32), @"host":AIText(parts.host, 128), @"path":AIText(parts.path, 256),
        @"parsedNoteID":noteID ?: @"", @"queryPresent":@(parts.query.length > 0), @"queryRecorded":@NO};
}

@interface XCAArrivalIdentityV20 ()
@property(nonatomic, copy) NSDictionary *context;
@property(nonatomic, strong) NSMutableArray *observations;
@property(nonatomic, strong) NSMutableSet *signatures;
@property(nonatomic, strong) NSMutableDictionary *latest;
@property(nonatomic) NSUInteger identityCount;
@property(nonatomic) NSUInteger gapCount;
@property(nonatomic) NSUInteger eventCount;
@property(nonatomic) NSUInteger nativeCount;
@property(nonatomic) NSUInteger dictionaryCount;
@property(nonatomic) NSUInteger eligibleCount;
@end

@implementation XCAArrivalIdentityV20
+ (instancetype)sharedAnalysis {
    static XCAArrivalIdentityV20 *shared; static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        _context = @{}; _observations = [NSMutableArray array]; _signatures = [NSMutableSet set];
        _latest = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)resetForRun:(NSDictionary *)context {
    if (!NSThread.isMainThread) return;
    self.context = context ? @{@"runID":AIID(context[@"runID"]) ?: @"",
                               @"accountID":AIID(context[@"accountID"]) ?: @"",
                               @"runStart":context[@"runStart"] ?: @0} : @{};
    if (context) {
        [self.observations removeAllObjects]; [self.signatures removeAllObjects]; [self.latest removeAllObjects];
        self.identityCount = self.gapCount = self.eventCount = self.nativeCount = self.dictionaryCount = self.eligibleCount = 0;
    }
}

- (void)appendObservation:(NSDictionary *)observation identity:(BOOL)identity {
    if (self.observations.count >= 256 || (!identity && self.gapCount >= 192)) return;
    NSMutableDictionary *signatureFields = [observation mutableCopy];
    [signatureFields removeObjectForKey:@"capturedAt"];
    NSData *signatureData = [NSJSONSerialization dataWithJSONObject:signatureFields options:NSJSONWritingSortedKeys error:NULL];
    NSString *sig = signatureData ? [[NSString alloc] initWithData:signatureData encoding:NSUTF8StringEncoding] : nil;
    if (!sig.length) return;
    if ([self.signatures containsObject:sig]) return;
    [self.signatures addObject:sig];
    NSMutableDictionary *scoped = [observation mutableCopy];
    scoped[@"runID"] = self.context[@"runID"] ?: @"";
    scoped[@"accountID"] = self.context[@"accountID"] ?: @"";
    scoped[@"scenario"] = XCARuntime.shared.analysisScenario ?: @"";
    scoped[@"pluginVersion"]=XCAPluginVersion;
    scoped[@"observedApplicationState"]=@(UIApplication.sharedApplication.applicationState);
    scoped[@"userSelectedCaseIsClassificationProof"] = @NO;
    scoped[@"followOrSendInvoked"] = @NO;
    scoped[@"navigationInvoked"] = @NO;
    scoped[@"networkInvoked"] = @NO;
    scoped[@"subscriptionsInstalled"] = @NO;
    scoped[@"cardConstructed"] = @NO;
    scoped[@"crossEnvelopeIdentityJoin"] = @NO;
    scoped[@"timeBasedIdentityJoin"] = @NO;
    NSDictionary *record = scoped.copy;
    [self.observations addObject:record];
    self.latest = scoped; self.eventCount++;
    if ([record[@"identityEligibilityVerified"] boolValue]) self.eligibleCount++;
    if (identity) {
        self.identityCount++;
        [XCAStore.shared appendEvent:@"backend_arrival_identity_observed" detail:record];
    } else {
        self.gapCount++;
        [XCAStore.shared appendEvent:@"backend_arrival_gap_observed" detail:record];
    }
}

- (NSDictionary *)nativeObservation:(id)object source:(NSString *)source path:(NSString *)path
                          capturedAt:(NSTimeInterval)at contaminated:(BOOL)contaminated {
    NSString *account = self.context[@"accountID"] ?: @"";
    Class nativeClass = NSClassFromString(@"_TtC12XYMessageKit20InteractMessageModel");
    if (!nativeClass || ![object isKindOfClass:nativeClass]) {
        NSMutableDictionary *counts = [NSMutableDictionary dictionary];
        if ([AIClass(object) isEqual:@"XYPHMessageDetectUserMessage"])
            for (NSString *selector in @[@"commentAndMetionCount", @"likeAndCollectCount", @"followCount"]) {
                NSNumber *value = AIIntegerGetter(object, selector);
                if (value) counts[selector] = value;
            }
        return @{@"eventSource":source, @"payloadPath":path, @"capturedAt":@(at),
            @"objectClass":AIClass(object), @"schemaProvenance":@"native_transport_object_class_only",
            @"commentID":@"", @"noteID":@"", @"userID":@"", @"identityComplete":@NO,
            @"classification":@"unknown", @"classificationProven":@NO, @"identityEligibilityVerified":@NO,
            @"counts":counts.copy, @"pageContaminated":@(contaminated),
            @"reason":counts.count ? @"native_count_without_comment_identity" : @"native_transport_without_approved_identity_schema"};
    }
    NSDictionary *facts = XCAClassifyInteractionV11(object, nil, account);
    NSString *user = AIID(facts[@"userID"]), *comment = AIID(facts[@"commentID"]), *note = AIID(facts[@"noteID"]);
    BOOL fresh = [facts[@"timestampAvailable"] boolValue] &&
        XCAWorkflowCommentFresh([facts[@"timestamp"] doubleValue], [self.context[@"runStart"] doubleValue], NSDate.date.timeIntervalSince1970);
    BOOL nativeOwnRoot = [facts[@"classification"] isEqual:@"eligible"] && [facts[@"ownershipVerified"] boolValue] &&
        [facts[@"firstLevelVerified"] boolValue];
    BOOL ownRoot = nativeOwnRoot && !contaminated && fresh;
    id userInfo = AIObject(object, @"userInfo"), content = AIObject(object, @"contentInfo"), cover = AIObject(object, @"coverInfo");
    NSString *nickname = AIText(AIObject(userInfo, @"nickname"), 256);
    NSString *commentText = AIText(AIObject(content, @"content"), 4096);
    NSString *link = AIText(AIObject(content, @"link"), 512);
    NSString *image = AIText(AIObject(cover, @"image"), 1024);
    NSString *linkNote = AINoteFromLink(link);
    BOOL cardFields = user.length && comment.length && note.length && nickname.length && commentText.length &&
        linkNote.length && [linkNote isEqual:note] && image.length;
    NSMutableDictionary *out = [@{@"eventSource":source ?: @"arrival", @"payloadPath":path ?: @"$",
        @"capturedAt":@(at), @"observationSource":@"native_interact_model_getters",
        @"schemaProvenance":@"XCAClassifyInteractionV11+InteractMessageModel.verified_getters",
        @"objectClass":AIClass(object), @"commentID":comment, @"noteID":note, @"userID":user,
        @"identityComplete":@(user.length && comment.length && note.length),
        @"classification":facts[@"classification"] ?: @"unknown", @"classificationProven":@(ownRoot),
        @"nativeOwnRootSemanticProven":@(nativeOwnRoot), @"ownRootSemanticProven":@(nativeOwnRoot && !contaminated),
        @"identityEligibilityVerified":@(ownRoot && user.length && comment.length && note.length),
        @"fresh":@(fresh), @"freshTimestamp":facts[@"timestamp"] ?: @0,
        @"pageContaminated":@(contaminated), @"nativeReferencePresent":facts[@"nativeReferencePresent"] ?: @NO,
        @"referenceID":facts[@"referenceID"] ?: @"", @"ownershipSource":facts[@"ownershipSource"] ?: @"",
        @"nicknameAvailable":@(nickname.length > 0), @"commentTextAvailable":@(commentText.length > 0),
        @"linkAvailable":@(link.length > 0), @"coverImageAvailable":@(image.length > 0),
        @"parsedLinkNoteID":linkNote, @"linkMatchesNote":@(linkNote.length && [linkNote isEqual:note]),
        @"linkShape":AIURLShape(link, linkNote),
        @"cardFieldsSufficient":@(cardFields), @"cardFieldsProvenance":@"userInfo.nickname/contentInfo.content+link/coverInfo.image",
        @"missingFields":AIMissingFields(comment, note, user, fresh, nativeOwnRoot, cardFields, NO, contaminated),
        @"reason":ownRoot ? (cardFields ? @"fresh_own_root_card_fields_sufficient" : @"fresh_own_root_card_fields_missing") :
            (contaminated ? @"page_contaminated_diagnostic_only" : (fresh ? (facts[@"reason"] ?: @"semantic_unproven") : @"stale_or_missing_timestamp"))} mutableCopy];
    if (contaminated) out[@"classificationProven"] = @NO;
    return out;
}

- (void)observeNativeObject:(id)object source:(NSString *)source path:(NSString *)path
                 capturedAt:(NSTimeInterval)at pageContaminated:(BOOL)contaminated {
    if (!object || !AICaptureCurrent(self.context, at) || self.observations.count >= 256) return;
    NSString *className = AIClass(object);
    Class nativeClass = NSClassFromString(@"_TtC12XYMessageKit20InteractMessageModel");
    if ((!nativeClass || ![object isKindOfClass:nativeClass]) &&
        ![path isEqual:@"$"] && ![className isEqual:@"XYPHMessageDetectUserMessage"]) return;
    self.nativeCount++;
    NSString *safeSource = AISource(source, @"native_arrival"), *safePath = AISource(path, @"$");
    contaminated = AIPageContaminated(contaminated);
    NSDictionary *observation = [self nativeObservation:object source:safeSource path:safePath capturedAt:at contaminated:contaminated];
    [self appendObservation:observation identity:[observation[@"identityComplete"] boolValue]];
}

- (void)observeDictionary:(NSDictionary *)dict source:(NSString *)source path:(NSString *)path
               capturedAt:(NSTimeInterval)at pageContaminated:(BOOL)contaminated {
    if (![dict isKindOfClass:NSDictionary.class] || !AICaptureCurrent(self.context, at) || self.observations.count >= 256) return;
    self.dictionaryCount++;
    contaminated = AIPageContaminated(contaminated);
    NSString *safeSource = AISource(source, @"dictionary_arrival"), *safePath = AISource(path, @"$");
    BOOL cConflict = NO, nConflict = NO, uConflict = NO, cPresent = NO, nPresent = NO, uPresent = NO;
    NSString *comment = AIAlias(dict, @[@"comment_id", @"commentId", @"commentID"], &cConflict, &cPresent);
    NSString *note = AIAlias(dict, @[@"note_id", @"noteId", @"noteID"], &nConflict, &nPresent);
    NSString *user = AIAlias(dict, @[@"user_id", @"userId", @"userID", @"comment_user_id"], &uConflict, &uPresent);
    NSString *mapping = @"explicit_same_dictionary";
    BOOL containerConflict = NO;
    NSDictionary *userInfo = AIContainer(dict, @[@"user_info", @"userInfo"], &containerConflict);
    NSDictionary *contentInfo = AIContainer(dict, @[@"content_info", @"contentInfo"], &containerConflict);
    NSDictionary *coverInfo = AIContainer(dict, @[@"cover_info", @"coverInfo"], &containerConflict);
    BOOL nested = userInfo && contentInfo && coverInfo;
    BOOL nc = NO, nn = NO, nu = NO, ncp = NO, nnp = NO, nup = NO;
    NSString *nestedUser = nested ? AIAlias(userInfo, @[@"user_id", @"userId", @"id"], &nu, &nup) : @"";
    NSString *nestedComment = nested ? AIAlias(contentInfo, @[@"comment_id", @"commentId", @"id"], &nc, &ncp) : @"";
    NSString *nestedNote = nested ? AIAlias(coverInfo, @[@"note_id", @"noteId", @"id"], &nn, &nnp) : @"";
    if (nested) {
        comment = AIMergeID(comment, nestedComment, &cConflict);
        note = AIMergeID(note, nestedNote, &nConflict);
        user = AIMergeID(user, nestedUser, &uConflict);
        mapping = @"interaction_user_content_cover_fields_same_envelope";
    }
    NSString *authorCandidate = AIAlias(dict, @[@"note_author_id", @"noteAuthorId"], NULL, NULL);
    NSString *genericAuthor = AIAlias(dict, @[@"author_id", @"authorId"], NULL, NULL);
    NSString *label = AITextAlias(dict, @[@"semanticLabel", @"semantic_label", @"label", @"desc"]);
    NSString *reference = AIAlias(dict, @[@"reference_id", @"referenceId", @"parent_id", @"parentId"], NULL, NULL);
    NSString *link = AITextAlias(dict, @[@"link", @"url", @"noteLink"]);
    NSString *commentText = AITextAlias(dict, @[@"comment", @"comment_text", @"commentText", @"content"]);
    NSString *nickname = AITextAlias(dict, @[@"nickname", @"nickName", @"user_nickname"]);
    NSString *image = AITextAlias(dict, @[@"cover", @"cover_url", @"coverUrl", @"image", @"imageUrl"]);
    if (nested) {
        nickname = AITextAlias(userInfo, @[@"nickname", @"nickName"]);
        commentText = AITextAlias(contentInfo, @[@"content", @"comment_text", @"commentText"]);
        link = AITextAlias(contentInfo, @[@"link"]);
        image = AITextAlias(coverInfo, @[@"image"]);
        NSDictionary *desc = AIContainer(dict, @[@"descInfo", @"desc_info"], &containerConflict);
        if (!label.length) label = AITextAlias(desc, @[@"content"]);
    }
    NSString *linkNote = AINoteFromLink(link);
    double timestamp = AINumber(dict, @[@"timestamp", @"timeStamp", @"comment_time", @"commentTime", @"time"]);
    BOOL fresh = timestamp > 0 && XCAWorkflowCommentFresh(timestamp, [self.context[@"runStart"] doubleValue], NSDate.date.timeIntervalSince1970);
    BOOL complete = comment.length && note.length && user.length;
    BOOL conflict = cConflict || nConflict || uConflict || nc || nn || nu || containerConflict ||
        (linkNote.length && note.length && ![linkNote isEqual:note]);
    BOOL candidateRoot = [label isEqual:@"评论了你的笔记"];
    BOOL cardFields = complete && nickname.length && commentText.length && linkNote.length && [linkNote isEqual:note] && image.length;
    NSMutableDictionary *counts = [NSMutableDictionary dictionary];
    AICollectCounts(dict, @"$", counts, 0);
    if (!complete && !cPresent && !nPresent && !uPresent && !nested && !counts.count && ![safePath isEqual:@"$"]) return;
    NSMutableDictionary *observation = [@{@"eventSource":safeSource, @"payloadPath":safePath, @"capturedAt":@(at),
        @"observationSource":@"dictionary_same_envelope_fields", @"schemaProvenance":mapping,
        @"commentID":comment ?: @"", @"noteID":note ?: @"", @"userID":user ?: @"",
        @"identityComplete":@(complete), @"aliasConflict":@(conflict), @"classification":candidateRoot ? @"eligible_candidate" : @"unknown",
        @"classificationProven":@NO, @"ownRootSemanticProven":@NO, @"identityEligibilityVerified":@NO,
        @"ownRootCandidate":@(candidateRoot),
        @"fresh":@(fresh), @"freshTimestamp":@(timestamp), @"pageContaminated":@(contaminated),
        @"noteAuthorCandidateID":authorCandidate ?: @"", @"genericAuthorCandidateID":genericAuthor ?: @"",
        @"genericAuthorRoleKnown":@NO, @"authorCandidateIsProof":@NO,
        @"referencePresent":@(reference.length > 0), @"referenceID":reference ?: @"",
        @"nicknameAvailable":@(nickname.length > 0), @"commentTextAvailable":@(commentText.length > 0),
        @"linkAvailable":@(link.length > 0), @"coverImageAvailable":@(image.length > 0),
        @"parsedLinkNoteID":linkNote, @"linkMatchesNote":@(linkNote.length && [linkNote isEqual:note]),
        @"linkShape":AIURLShape(link, linkNote),
        @"cardFieldsSufficient":@(cardFields), @"classificationCandidateOnly":@YES,
        @"counts":counts.copy,
        @"missingFields":AIMissingFields(comment, note, user, fresh, NO, cardFields, conflict, contaminated),
        @"reason":conflict ? @"same_envelope_alias_conflict" : (contaminated ? @"page_contaminated_diagnostic_only" :
            (!complete ? @"same_envelope_identity_missing" : (!fresh ? @"fresh_timestamp_missing_or_stale" : @"dictionary_semantics_unproven")))} mutableCopy];
    [self appendObservation:observation identity:complete && !conflict];
}

- (void)observeEvent:(NSString *)kind detail:(NSDictionary *)detail {
    if (![detail isKindOfClass:NSDictionary.class] || !AIContextCurrent(self.context)) return;
    if ([kind hasPrefix:@"backend_arrival_"] ||
        ![@[@"arrival_payload_decoded", @"arrival_transport_observed", @"arrival_protobuf_observed",
            @"ingress_native_observed", @"ingress_identity_observed", @"comment_badge_changed",
            @"message_arrival_source_candidate", @"message_arrival_candidate", @"message_center_observed"] containsObject:kind]) return;
    NSString *source = AISource(detail[@"eventSource"] ?: detail[@"source"], kind ?: @"arrival_event");
    NSString *path = AISource(detail[@"payloadPath"] ?: detail[@"path"], @"$");
    NSTimeInterval at = [detail[@"capturedAt"] isKindOfClass:NSNumber.class] ? [detail[@"capturedAt"] doubleValue] : NSDate.date.timeIntervalSince1970;
    BOOL contaminated = [detail[@"pageContaminated"] boolValue];
    [self observeDictionary:detail source:source path:path capturedAt:at pageContaminated:contaminated];
}

- (NSDictionary *)diagnostics {
    return @{@"mode":@"backend_multi_path_identity_v21", @"activeRun":self.context ?: @{},
        @"eventCount":@(self.eventCount), @"identityCount":@(self.identityCount), @"gapCount":@(self.gapCount),
        @"nativeObjectCount":@(self.nativeCount), @"dictionaryObservationCount":@(self.dictionaryCount),
        @"eligibleOwnRootCount":@(self.eligibleCount),
        @"observationCapacity":@256, @"signatureCapacity":@256, @"observations":self.observations.copy ?: @[],
        @"observationCapacityReached":@(self.observations.count >= 256),
        @"latest":self.latest.copy ?: @{}, @"passiveOnly":@YES, @"objectRetention":@NO,
        @"navigationInvoked":@NO, @"actionsInvoked":@NO, @"networkInvoked":@NO,
        @"subscriptionsInstalled":@NO};
}
@end
