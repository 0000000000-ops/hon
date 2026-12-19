#import "XCADependencyProbe.h"
#import "XCADependencyABI.h"
#import "XCAWorkflowPolicyV11.h"
#import "XCARuntime.h"
#import "XCAStore.h"
#import "XCAVersion.h"
#import <objc/message.h>
#import <objc/runtime.h>

static NSString *XCDClass(id object) {
    return object ? NSStringFromClass(object_getClass(object)) ?: @"unknown" : @"nil";
}

static const char *XCDEncoding(id object, NSString *name) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name)) : NULL;
    return method ? method_getTypeEncoding(method) : NULL;
}

static BOOL XCDABI(id object, NSString *name, XCADependencyABIKind kind) {
    return XCADependencyEncodingMatches(XCDEncoding(object, name), kind);
}

static NSDictionary *XCDCatalog(id object, NSArray<NSString *> *names) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (NSString *name in names) {
        const char *encoding = XCDEncoding(object, name);
        result[name] = encoding ? [NSString stringWithUTF8String:encoding] : @"missing";
    }
    return result.copy;
}

static NSString *XCDInstanceEncoding(NSString *className, NSString *selector) {
    Method method = class_getInstanceMethod(NSClassFromString(className), NSSelectorFromString(selector));
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    return encoding ? [NSString stringWithUTF8String:encoding] : @"missing";
}

static id XCDObject(id object, NSString *name) {
    if (!XCDABI(object, name, XCADependencyObjectGetter)) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}

static id XCDLookup(id object, NSString *name, NSString *identity, BOOL *invoked) {
    if (invoked) *invoked = NO;
    if (!XCDABI(object, name, XCADependencyObjectLookup)) return nil;
    @try {
        if (invoked) *invoked = YES;
        return ((id (*)(id, SEL, id))objc_msgSend)(object, NSSelectorFromString(name), identity);
    } @catch (__unused NSException *exception) { return nil; }
}

static BOOL XCDBool(id object, NSString *name, BOOL *known) {
    if (known) *known = NO;
    if (!XCDABI(object, name, XCADependencyBoolGetter)) return NO;
    @try {
        BOOL result = ((BOOL (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name));
        if (known) *known = YES;
        return result;
    } @catch (__unused NSException *exception) { return NO; }
}

static NSString *XCDIdentity(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 192) return @"";
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-:."];
    return [value rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound ? [value copy] : @"";
}

static NSString *XCDText(id value, NSUInteger limit) {
    if (![value isKindOfClass:NSString.class] || [value length] > limit) return @"";
    return [value copy];
}

static NSString *XCDID(id object, NSString *name) { return XCDIdentity(XCDObject(object, name)); }

static NSString *XCDAccount(void) {
    id manager = XCDObject((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    id user = XCDObject(manager, @"user");
    NSString *identity = XCDID(user, @"userId");
    return identity.length ? identity : XCDID(user, @"userid");
}

static BOOL XCDIsClass(id object, NSString *name) {
    Class expected = NSClassFromString(name);
    return expected && object && [object isKindOfClass:expected];
}

static BOOL XCDAllowedScreen(void) {
    id controller = XCATopController();
    return XCDIsClass(controller, @"XYPMMessageCenterViewController") ||
        XCDIsClass(controller, @"_TtC14XYMessageUIKit33InteractCommentAndATViewConroller") ||
        XCDIsClass(controller, @"XYMessageUIKit.InteractCommentAndATViewConroller");
}

static NSDictionary *XCDFollowState(id object, NSString *field) {
    NSString *state = XCDText(XCDObject(object, field), 48);
    BOOL known = [state isEqual:@"none"] || [state isEqual:@"follows"];
    return @{@"known":@(known), @"followed":@([state isEqual:@"follows"]),
        @"nativeState":state, @"sourceClass":XCDClass(object), @"sourceField":field,
        @"getterEncoding":XCDCatalog(object, @[field])[field]};
}

static NSString *XCDLinkNoteID(NSString *link) {
    if (!link.length || link.length > 512) return @"";
    NSURLComponents *parts = [NSURLComponents componentsWithString:link];
    if (![parts.scheme.lowercaseString isEqual:@"xhsdiscover"] || ![parts.host.lowercaseString isEqual:@"item"] ||
        parts.user.length || parts.password.length || parts.port || parts.fragment.length ||
        ![parts.percentEncodedPath isEqual:parts.path] || ![parts.path hasPrefix:@"/discovery."]) return @"";
    NSString *note = [parts.path substringFromIndex:[@"/discovery." length]];
    NSCharacterSet *nonHex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
    return note.length == 24 && [note rangeOfCharacterFromSet:nonHex].location == NSNotFound ? note.lowercaseString : @"";
}

static NSDictionary *XCDURLShape(NSString *value) {
    NSURLComponents *parts = value.length ? [NSURLComponents componentsWithString:value] : nil;
    return @{@"present":@(value.length > 0), @"length":@(value.length),
        @"scheme":XCDIdentity(parts.scheme), @"host":XCDText(parts.host, 256),
        @"path":XCDText(parts.path, 512), @"queryPresent":@(parts.query.length > 0),
        @"queryRecorded":@NO, @"fragmentRecorded":@NO, @"userinfoRecorded":@NO};
}

@interface XCADependencyProbe ()
@property(nonatomic, copy) NSDictionary *context;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *snapshots;
@property(nonatomic, copy) NSDictionary *latest;
@property(nonatomic) BOOL inspecting;
@property(nonatomic) NSUInteger observationCount;
@end

@implementation XCADependencyProbe
+ (instancetype)sharedProbe {
    static id shared; static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; }); return shared;
}

- (instancetype)init {
    if ((self = [super init])) { _context = @{}; _snapshots = [NSMutableDictionary dictionary]; _latest = @{}; }
    return self;
}

- (void)resetForRun:(NSDictionary *)context {
    if (!NSThread.isMainThread) return;
    self.context = context ? @{@"runID":XCDIdentity(context[@"runID"]),
        @"accountID":XCDIdentity(context[@"accountID"]), @"runStart":context[@"runStart"] ?: @0} : @{};
    if (context) { [self.snapshots removeAllObjects]; self.latest = @{}; self.observationCount = 0; }
}

- (NSDictionary *)diagnostics {
    return @{@"mode":@"native_dependency_dry_run", @"activeRun":self.context ?: @{},
        @"observedCandidates":@(self.snapshots.count), @"observedSnapshots":@(self.observationCount),
        @"capacity":@128, @"latest":self.latest ?: @{},
        @"businessActionsEnabled":@NO, @"pluginInitiatedRequest":@NO,
        @"localCacheReadsOnly":@YES, @"retainsNativeObjects":@NO};
}

- (BOOL)contextCurrent:(NSDictionary *)context {
    XCARuntime *runtime = XCARuntime.shared;
    return NSThread.isMainThread && runtime.analyzing && runtime.dependencyInspectionEnabled &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive && XCDAllowedScreen() &&
        XCDIdentity(context[@"runID"]).length && XCDIdentity(context[@"accountID"]).length &&
        [context[@"runID"] isEqual:self.context[@"runID"]] &&
        [context[@"accountID"] isEqual:self.context[@"accountID"]] &&
        [context[@"runID"] isEqual:runtime.diagnostics[@"runID"]] &&
        [context[@"accountID"] isEqual:XCDAccount()] &&
        [context[@"runStart"] isKindOfClass:NSNumber.class] &&
        [context[@"runStart"] isEqual:self.context[@"runStart"]];
}

- (NSDictionary *)inspectCandidate:(NSDictionary *)candidate runContext:(NSDictionary *)context {
    if (self.inspecting || ![self contextCurrent:context]) return @{@"probeAccepted":@NO, @"reason":@"inactive_run_account_or_screen"};
    NSString *userID = XCDIdentity(candidate[@"userID"]), *commentID = XCDIdentity(candidate[@"commentID"]);
    NSString *noteID = XCDIdentity(candidate[@"noteID"]), *account = XCDIdentity(context[@"accountID"]);
    BOOL fresh = XCAWorkflowCommentFresh([candidate[@"timestamp"] doubleValue], [context[@"runStart"] doubleValue], NSDate.date.timeIntervalSince1970);
    if (!userID.length || !commentID.length || !noteID.length || [userID isEqual:account] ||
        ![candidate[@"classification"] isEqual:@"eligible"] || ![candidate[@"freshForRun"] boolValue] || !fresh ||
        ![candidate[@"identityComplete"] boolValue] || ![candidate[@"firstLevelVerified"] boolValue] ||
        ![candidate[@"accountID"] isEqual:account] || ![candidate[@"runID"] isEqual:context[@"runID"]])
        return @{@"probeAccepted":@NO, @"reason":@"candidate_scope_unverified"};
    NSString *key = [NSString stringWithFormat:@"%@/%@/%@", userID, commentID, noteID];
    NSDictionary *previous = self.snapshots[key];
    if (self.observationCount >= 128 || (!previous && self.snapshots.count >= 128))
        return previous ?: @{@"probeAccepted":@NO, @"reason":@"probe_capacity"};
    self.inspecting = YES;
    @try {
        id raw = candidate[@"nativeInteractionObject"];
        id cell = candidate[@"nativeCellModel"];
        if (!raw) raw = XCDObject(cell, @"raw");
        if (!XCDIsClass(raw, @"_TtC12XYMessageKit20InteractMessageModel") ||
            (cell && XCDABI(cell, @"raw", XCADependencyObjectGetter) && XCDObject(cell, @"raw") != raw))
            return @{@"probeAccepted":@NO, @"reason":@"native_row_unverified"};
        id rowUser = XCDObject(raw, @"userInfo"), content = XCDObject(raw, @"contentInfo"), cover = XCDObject(raw, @"coverInfo");
        BOOL rawIdentityMatches = [XCDID(rowUser, @"userId") isEqual:userID] &&
            [XCDID(content, @"id") isEqual:commentID] && [XCDID(cover, @"id") isEqual:noteID];
        if (!rawIdentityMatches) return @{@"probeAccepted":@NO, @"reason":@"native_row_identity_conflict"};

        BOOL userInvoked = NO, chatInvoked = NO;
        id userManager = (id)NSClassFromString(@"XYPMUserDataManager");
        id database = (id)NSClassFromString(@"XYPMMessageDataBaseManager");
        id user = XCDLookup(userManager, @"userWithId:", userID, &userInvoked);
        id chat = XCDLookup(database, @"chatWithChatUserId:", userID, &chatInvoked);
        BOOL userMatches = XCDIsClass(user, @"XYPMMessageUserModel") && [XCDID(user, @"userId") isEqual:userID];
        BOOL chatClassApproved = XCDIsClass(chat, @"XYPMMessageChatModel");
        NSString *chatUser = XCDID(chat, @"userId"), *owner = XCDID(chat, @"ownerUserId");
        BOOL ownerCorrectKnown = NO, groupKnown = NO;
        BOOL ownerCorrect = XCDBool(chat, @"ownerUserCorrect", &ownerCorrectKnown);
        BOOL group = XCDBool(chat, @"isGroup", &groupKnown);
        BOOL chatAccountCorrect = chatClassApproved && [owner isEqual:account] && ownerCorrectKnown && ownerCorrect;
        BOOL chatIdentityMatches = chatClassApproved && [chatUser isEqual:userID];
        id wrapper = nil;
        // This is the native local model conversion already observed in V16.
        if (chatAccountCorrect && chatIdentityMatches && groupKnown && !group)
            wrapper = XCDObject(chat, @"asUserModel");
        BOOL wrapperGroupKnown = NO;
        BOOL wrapperGroup = XCDBool(wrapper, @"isGroup", &wrapperGroupKnown);
        BOOL wrapperAvailable = XCDIsClass(wrapper, @"XYPMMessageChatUserModel") &&
            [XCDID(wrapper, @"userId") isEqual:userID] && wrapperGroupKnown && !wrapperGroup;

        NSMutableArray<NSDictionary *> *states = [NSMutableArray arrayWithObject:XCDFollowState(rowUser, @"fstatus")];
        NSDictionary *cachedUserFollowState=userMatches ? XCDFollowState(user,@"follow_status") : @{};
        if (chatAccountCorrect && chatIdentityMatches && groupKnown && !group) [states addObject:XCDFollowState(chat, @"follow_status")];
        BOOL followKnown = NO, followed = NO, conflict = NO;
        for (NSDictionary *state in states) {
            if (![state[@"known"] boolValue]) continue;
            BOOL observed = [state[@"followed"] boolValue];
            if (followKnown && observed != followed) conflict = YES;
            followed = observed; followKnown = YES;
        }
        if (conflict) followKnown = NO;
        NSString *contentLink = XCDText(XCDObject(content, @"link"), 512);
        NSString *linkNote = XCDLinkNoteID(contentLink);
        NSString *coverImage = XCDText(XCDObject(cover, @"image"), 1024);
        NSString *followABI = XCDInstanceEncoding(@"XYUserFollowInteractor", @"followWithId:scene:subScene:parentSource:");
        NSString *cardABI = XCDInstanceEncoding(@"XYPMMessageSendManager", @"sendNoteCommentWithComment:text:baseChatModel:");
        NSString *textABI = XCDInstanceEncoding(@"XYPMMessageSendManager", @"sendTextMessageWithText:chatUserModel:");
        NSDictionary *cardFields = @{@"commentID":commentID, @"noteID":noteID, @"userID":userID,
            @"commentText":XCDText(XCDObject(content, @"content"), 4096),
            @"nickname":XCDText(XCDObject(rowUser, @"nickname"), 256),
            @"coverImage":XCDURLShape(coverImage), @"contentLink":XCDURLShape(contentLink),
            @"contentLinkNoteID":linkNote, @"contentLinkMatchesNote":@(linkNote.length && [linkNote isEqual:noteID]),
            @"noteTitleGetterPresent":@(XCDABI(cover, @"title", XCADependencyObjectGetter)),
            @"source":@"already_populated_native_comment_row", @"isConstructedSendCard":@NO};

        NSMutableDictionary *snapshot = [@{@"probeAccepted":@YES, @"pluginVersion":XCAPluginVersion,
            @"scenario":XCARuntime.shared.analysisScenario, @"runID":context[@"runID"], @"accountID":account,
            @"userID":userID, @"commentID":commentID, @"noteID":noteID,
            @"observedScreen":XCDClass(XCATopController()), @"capturedAt":@(NSDate.date.timeIntervalSince1970),
            @"followStateKnown":@(followKnown), @"followed":@(followKnown && followed),
            @"followStateConflict":@(conflict), @"followStateObservations":states.copy,
            @"followIdentityVerified":@(rawIdentityMatches), @"followStateSource":@"native_row_and_same_account_cache_snapshots",
            @"cachedUserExists":@(user != nil), @"cachedUserMatchesCandidate":@(userMatches),
            @"cachedUserFollowState":cachedUserFollowState,@"cachedUserFollowStateUsedForDecision":@NO,
            @"cachedUserAccountOwnershipVerified":@NO,
            @"nativeUserClass":XCDClass(user), @"userLookupInvoked":@(userInvoked), @"chatLookupInvoked":@(chatInvoked),
            @"chatExists":@(chat != nil), @"nativeChatClass":XCDClass(chat), @"chatUserID":chatUser,
            @"chatOwnerAccountID":owner, @"chatOwnerAccountKnown":@(owner.length > 0),
            @"chatOwnerID":owner,
            @"chatAccountCorrect":@(chatAccountCorrect), @"chatUserMatchesCandidate":@(chatIdentityMatches),
            @"chatOwnerCorrectKnown":@(ownerCorrectKnown), @"chatOwnerCorrect":@(ownerCorrect),
            @"chatIsGroupKnown":@(groupKnown), @"chatIsGroup":@(group),
            @"chatUserModelAvailable":@(wrapperAvailable), @"nativeChatUserModelClass":XCDClass(wrapper),
            @"chatUserModelUserID":XCDID(wrapper, @"userId"), @"cardIdentityAvailable":@(rawIdentityMatches),
            @"cardCommentID":commentID, @"cardNoteID":noteID, @"cardLinkNoteID":linkNote,
            @"cardFieldsComplete":@NO, @"cardMissingFields":@[@"native_card_constructor_unverified"],
            @"optionalCardFieldsUnavailable":@[@"native_card_note_title"],@"noteTitleRequirementVerified":@NO,
            @"explicitFollowEntryAvailable":@([followABI isEqual:@"@48@0:8@16@24@32@40"]),
            @"cardSendEntryAvailable":@([cardABI isEqual:@"@40@0:8@16@24@32"]),
            @"textSendEntryAvailable":@([textABI isEqual:@"@32@0:8@16@24"]),
            @"actionSelectorEncodings":@{@"followWithId:scene:subScene:parentSource:":followABI,
                @"sendNoteCommentWithComment:text:baseChatModel:":cardABI,
                @"sendTextMessageWithText:chatUserModel:":textABI},
            @"nativeCardFields":cardFields, @"businessActionsEnabled":@NO,
            @"pluginInitiatedRequest":@NO, @"subscriptionByObserver":@NO, @"navigationByProbe":@NO,
            @"retainsNativeObjects":@NO, @"recipientDeliveryProven":@NO,
            @"getterCatalog":@{@"userManager":XCDCatalog(userManager, @[@"userWithId:"]),
                @"chatDatabase":XCDCatalog(database, @[@"chatWithChatUserId:"]),
                @"chat":XCDCatalog(chat, @[@"userId", @"ownerUserId", @"ownerUserCorrect", @"isGroup", @"follow_status", @"asUserModel"]),
                @"chatUser":XCDCatalog(wrapper, @[@"userId", @"isGroup", @"follow_status"]),
                @"raw":XCDCatalog(raw, @[@"userInfo", @"contentInfo", @"coverInfo"]),
                @"content":XCDCatalog(content, @[@"id", @"content", @"link"]),
                @"cover":XCDCatalog(cover, @[@"id", @"image", @"title"])}} mutableCopy];
        if (![self contextCurrent:context]) return @{@"probeAccepted":@NO, @"reason":@"context_changed_during_probe"};
        NSDictionary *result = snapshot.copy;
        if (previous) {
            NSMutableDictionary *oldShape = [previous mutableCopy], *newShape = [result mutableCopy];
            [oldShape removeObjectForKey:@"capturedAt"]; [newShape removeObjectForKey:@"capturedAt"];
            if ([oldShape isEqual:newShape]) return previous;
        }
        self.snapshots[key] = result; self.latest = result;
        self.observationCount++;
        [XCAStore.shared appendEvent:@"native_dependency_probe_observed" detail:result];
        return result;
    } @catch (__unused NSException *exception) {
        return @{@"probeAccepted":@NO, @"reason":@"native_dependency_read_exception"};
    } @finally { self.inspecting = NO; }
}
@end
