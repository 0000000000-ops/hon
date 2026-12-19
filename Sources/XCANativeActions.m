#import "XCANativeActions.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>

NSString * const XCANativeActionsErrorDomain = @"com.xhs.comment-assistant.native-actions";

static BOOL XCAABI(id object, NSString *name, const char *encoding) {
    if (!object || !name.length) return NO;
    Method method = class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name));
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, encoding) == 0;
}

static id XCAObj(id object, NSString *name) {
    if (!XCAABI(object, name, "@16@0:8")) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name));
}

static id XCAObj1(id object, NSString *name, id argument) {
    if (!XCAABI(object, name, "@24@0:8@16")) return nil;
    return ((id (*)(id, SEL, id))objc_msgSend)(object, NSSelectorFromString(name), argument);
}

static id XCAObj2(id object, NSString *name, id first, id second) {
    if (!XCAABI(object, name, "@32@0:8@16@24")) return nil;
    return ((id (*)(id, SEL, id, id))objc_msgSend)(object, NSSelectorFromString(name), first, second);
}

static NSString *XCAString(id object, NSString *name) {
    id value = XCAObj(object, name);
    return [value isKindOfClass:NSString.class] ? value : nil;
}

static BOOL XCABool(id object, NSString *name, BOOL *known) {
    BOOL supported = XCAABI(object, name, "B16@0:8");
    if (known) *known = supported;
    return supported ? ((BOOL (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)) : NO;
}

static BOOL XCAIsClass(id object, NSString *className) {
    Class cls = NSClassFromString(className);
    return object && cls && [object isKindOfClass:cls];
}

static NSString *XCAFieldString(id object, NSString *name) {
    return XCAString(object, name);
}

static NSString *XCAUserID(id object) {
    return XCAString(object, @"userId") ?: XCAString(object, @"userid") ?: XCAString(object, @"user_id");
}

static NSString *XCACurrentAccount(void) {
    id session = XCAObj((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    return XCAUserID(XCAObj(session, @"user"));
}

static NSError *XCAError(NSString *reason) {
    return [NSError errorWithDomain:XCANativeActionsErrorDomain code:1
                          userInfo:@{NSLocalizedDescriptionKey:reason ?: @"native_action_unavailable",
                                     @"reason":reason ?: @"native_action_unavailable"}];
}

static BOOL XCAForeground(void) {
    return NSThread.isMainThread && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}

static BOOL XCAFollowResult(id value, NSString *userID) {
    if ([value isKindOfClass:NSString.class]) return [value isEqualToString:@"follows"];
    if ([value isKindOfClass:NSDictionary.class]) {
        id target = value[@"userId"] ?: value[@"userid"] ?: value[@"user_id"];
        if ([target isKindOfClass:NSString.class] && ![target isEqualToString:userID]) return NO;
        id status = value[@"fstatus"] ?: value[@"follow_status"];
        return [status isKindOfClass:NSString.class] && [status isEqualToString:@"follows"];
    }
    NSString *target = XCAUserID(value);
    if (target.length && ![target isEqualToString:userID]) return NO;
    BOOL known = NO;
    if (XCABool(value, @"followed", &known)) return YES;
    if (!known && XCABool(value, @"isFollowed", NULL)) return YES;
    return [XCAString(value, @"fstatus") isEqualToString:@"follows"];
}

@interface XCANativeActions ()
@property(nonatomic,strong) id followOnlyInteractor;
@property(nonatomic,strong) id observedProfileInteractor;
@property(nonatomic,strong) id followDisposable;
@property(nonatomic,strong) NSMapTable *chatAccounts;
@property(nonatomic,strong) NSMutableDictionary *preparedChats;
@property(nonatomic,strong) NSMutableDictionary *nativeNotes;
@property(nonatomic,strong) NSMutableDictionary *nativeCards;
@property(nonatomic,copy) NSString *learnedAccount;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL observingObjects;
- (nullable id)nativeChatForUserID:(NSString *)userID accountID:(NSString *)accountID;
- (void)pollChatForUserID:(NSString *)userID accountID:(NSString *)accountID
              generation:(NSUInteger)generation attempt:(NSUInteger)attempt
              completion:(void (^)(id _Nullable, NSError * _Nullable))completion;
@end

@implementation XCANativeActions

+ (instancetype)shared {
    static XCANativeActions *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [self new]; });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        _chatAccounts = [NSMapTable weakToStrongObjectsMapTable];
        _preparedChats = [NSMutableDictionary dictionary];
        _nativeNotes = [NSMutableDictionary dictionary];
        _nativeCards = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)install {
    @try {
    if (!self.followOnlyInteractor) {
        // This class has no custom initializer in the captured metadata. Its
        // explicit follow selector avoids the profile interactor's toggle.
        Class cls = NSClassFromString(@"XYUserFollowInteractor");
        if (cls && [cls isSubclassOfClass:NSObject.class]) self.followOnlyInteractor = [[cls alloc] init];
    }
    } @catch (NSException *exception) {
        self.followOnlyInteractor = nil;
    }
}

- (void)checkAccount {
    NSString *account = XCACurrentAccount();
    if (self.learnedAccount.length && ![self.learnedAccount isEqualToString:account]) {
        [self cancel];
        [self.preparedChats removeAllObjects];
        [self.chatAccounts removeAllObjects];
        [self.nativeNotes removeAllObjects];
        [self.nativeCards removeAllObjects];
        self.observedProfileInteractor = nil;
        self.followOnlyInteractor = nil;
    }
    self.learnedAccount = account;
}

- (void)observeObject:(id)object role:(NSString *)role {
    if (!XCAForeground() || !object || self.observingObjects) return;
    self.observingObjects = YES;
    @try {
    [self checkAccount];
    if (XCAIsClass(object, @"XYUserFollowInteractor")) self.followOnlyInteractor = object;
    if (XCAIsClass(object, @"XYPFProfileUserFollowInteractor")) self.observedProfileInteractor = object;
    NSString *userID = XCAUserID(object);
    NSString *account = XCACurrentAccount();
    if (XCAIsClass(object, @"XYPHBaseNote")) {
        NSString *noteID = XCAString(object, @"noteId");
        if (noteID.length && [XCAUserID(XCAObj(object, @"user")) isEqualToString:account]) {
            if (self.nativeNotes.count >= 64) [self.nativeNotes removeObjectForKey:self.nativeNotes.allKeys.firstObject];
            self.nativeNotes[noteID] = object;
        }
    }
    if (XCAIsClass(object, @"_TtC12XYMessageKit30ShareToMessageNoteCommentModel")) {
        NSString *commentID = XCAString(object, @"commentId");
        NSString *noteID = XCAString(object, @"noteId");
        if (commentID.length && noteID.length && account.length) {
            NSString *key = [NSString stringWithFormat:@"%@/%@/%@", account, noteID, commentID];
            if (self.nativeCards.count >= 64) [self.nativeCards removeObjectForKey:self.nativeCards.allKeys.firstObject];
            self.nativeCards[key] = object;
        }
    }
    if (XCAIsClass(object, @"XYPMMessageChatModel") &&
        [XCAString(object, @"ownerUserId") isEqualToString:account]) {
        id user = XCAObj(object, @"asUserModel");
        if (user && [XCAUserID(user) isEqualToString:userID]) {
            [self.chatAccounts setObject:account forKey:user];
            if (self.preparedChats.count < 64) self.preparedChats[userID] = user;
        }
    }
    (void)role;
    } @catch (NSException *exception) {
        (void)exception;
    } @finally {
        self.observingObjects = NO;
    }
}

- (void)observeFollowInteractor:(id)interactor user:(id)user source:(id)source interactionType:(NSInteger)type {
    [self observeObject:interactor role:@"followInteractor"];
    (void)user; (void)source; (void)type;
}

- (NSError *)actionGuardForAccount:(NSString *)account {
    if (!XCAForeground()) return XCAError(@"native_action_requires_active_foreground_main_thread");
    if (!account.length || ![XCACurrentAccount() isEqualToString:account]) return XCAError(@"native_action_account_changed");
    return nil;
}

- (id)makeCardForInteraction:(id)interaction commentID:(NSString *)commentID noteID:(NSString *)noteID
                   accountID:(NSString *)account error:(NSError **)error {
    @try {
        [self checkAccount];
        NSError *guard = [self actionGuardForAccount:account];
        if (guard || !commentID.length || !noteID.length) {
            if (error) *error = guard ?: XCAError(@"native_comment_card_requested_identity_missing");
            return nil;
        }
        NSString *key = [NSString stringWithFormat:@"%@/%@/%@", account, noteID, commentID];
        id card = self.nativeCards[key];
        if (XCAIsClass(interaction, @"_TtC12XYMessageKit30ShareToMessageNoteCommentModel")) card = interaction;
        if (card && [XCAString(card, @"commentId") isEqualToString:commentID] &&
            [XCAString(card, @"noteId") isEqualToString:noteID]) return card;
        id comment = XCAIsClass(interaction, @"XYPHNoteComment") ? interaction : XCAObj(interaction, @"mapContentToPHNoteComment");
        if (!XCAIsClass(comment, @"XYPHNoteComment") || ![XCAString(comment, @"commentId") isEqualToString:commentID]) {
            if (error) *error = XCAError(@"native_comment_card_mapped_comment_identity_missing");
            return nil;
        }
        id note = self.nativeNotes[noteID];
        for (id source in @[interaction, comment]) {
            if (note) break;
            for (NSString *name in @[@"baseNote", @"note", @"noteModel", @"forwardToNote"]) {
                id candidate = XCAObj(source, name);
                if (XCAIsClass(candidate, @"XYPHBaseNote") &&
                    [XCAString(candidate, @"noteId") isEqualToString:noteID] &&
                    [XCAUserID(XCAObj(candidate, @"user")) isEqualToString:account]) {
                    note = candidate;
                    break;
                }
            }
        }
        if (!note || ![XCAString(note, @"noteId") isEqualToString:noteID] ||
            ![XCAUserID(XCAObj(note, @"user")) isEqualToString:account]) {
            if (error) *error = XCAError(@"native_comment_card_note_context_missing");
            return nil;
        }
        Class cls = NSClassFromString(@"_TtC12XYMessageKit30ShareToMessageNoteCommentModel");
        id allocated = cls ? [cls alloc] : nil;
        card = XCAObj2(allocated, @"initWithCommentModel:noteModel:", comment, note);
        if (!XCAIsClass(card, @"_TtC12XYMessageKit30ShareToMessageNoteCommentModel") ||
            ![XCAString(card, @"commentId") isEqualToString:commentID] ||
            ![XCAString(card, @"noteId") isEqualToString:noteID]) {
            if (error) *error = XCAError(@"native_comment_card_constructor_identity_mismatch");
            return nil;
        }
        [self observeObject:card role:@"commentCard"];
        return card;
    } @catch (NSException *exception) {
        if (error) *error = XCAError([@"native_comment_card_build_exception:" stringByAppendingString:exception.name ?: @"unknown"]);
        return nil;
    }
}

- (BOOL)preflightForUserID:(NSString *)userID accountID:(NSString *)account card:(id)card error:(NSError **)error {
    @try {
    [self checkAccount];
    [self install];
    NSError *failure = [self actionGuardForAccount:account];
    id chat = self.preparedChats[userID];
    BOOL groupKnown = NO;
    BOOL group = XCABool(chat, @"isGroup", &groupKnown);
    if (!failure && (!userID.length || [userID isEqualToString:account])) failure = XCAError(@"native_target_user_invalid");
    if (!failure && (!chat || ![XCAUserID(chat) isEqualToString:userID] || !groupKnown || group ||
                     ![[self.chatAccounts objectForKey:chat] isEqualToString:account])) failure = XCAError(@"native_chat_not_prepared_for_account");
    NSString *cardCommentID = XCAFieldString(card, @"commentId");
    NSString *cardNoteID = XCAFieldString(card, @"noteId");
    if (!failure && (!XCAIsClass(card, @"_TtC12XYMessageKit30ShareToMessageNoteCommentModel") ||
                     !cardCommentID.length || !cardNoteID.length)) failure = XCAError(@"native_comment_card_missing_identity_or_note");
    if (!failure && !XCAABI(self.followOnlyInteractor, @"followWithId:", "@24@0:8@16")) failure = XCAError(@"native_follow_only_selector_unavailable");
    if (!failure && !XCAObj(self.followOnlyInteractor, @"userService")) failure = XCAError(@"native_follow_user_service_unavailable");
    Class signal = NSClassFromString(@"RACSignal");
    Method subscription = signal ? class_getInstanceMethod(signal, NSSelectorFromString(@"subscribeNext:error:completed:")) : NULL;
    if (!failure && (!subscription || strcmp(method_getTypeEncoding(subscription), "@40@0:8@?16@?24@?32") != 0)) failure = XCAError(@"native_follow_subscription_abi_unavailable");
    id sender = XCAObj((id)NSClassFromString(@"XYPMMessageSendManager"), @"sharedManager");
    if (!failure && !XCAABI(sender, @"sendNoteCommentWithComment:text:baseChatModel:", "@40@0:8@16@24@32")) failure = XCAError(@"native_comment_card_sender_unavailable");
    if (!failure && !XCAABI(sender, @"sendTextMessageWithText:chatUserModel:", "@32@0:8@16@24")) failure = XCAError(@"native_text_sender_unavailable");
    if (error) *error = failure;
    return failure == nil;
    } @catch (NSException *exception) {
        if (error) *error = XCAError([@"native_preflight_exception:" stringByAppendingString:exception.name ?: @"unknown"]);
        return NO;
    }
}

- (void)followUser:(id)user completion:(void (^)(NSError * _Nullable))completion {
    @try {
    NSString *account = XCACurrentAccount();
    NSError *guard = [self actionGuardForAccount:account];
    NSString *userID = XCAUserID(user);
    if (guard || !userID.length || [userID isEqualToString:account]) {
        completion(guard ?: XCAError(@"native_follow_target_invalid")); return;
    }
    BOOL known = NO;
    BOOL followed = XCABool(user, @"followed", &known);
    if (!known) followed = XCABool(user, @"isFollowed", &known);
    id preparedChat = self.preparedChats[userID];
    BOOL preparedBound = [[self.chatAccounts objectForKey:preparedChat] isEqualToString:account];
    if (followed || [XCAString(user, @"fstatus") isEqualToString:@"follows"] ||
        (preparedBound && [XCAString(preparedChat, @"follow_status") isEqualToString:@"follows"])) { completion(nil); return; }
    [self install];
    if (!XCAABI(self.followOnlyInteractor, @"followWithId:", "@24@0:8@16") ||
        !XCAObj(self.followOnlyInteractor, @"userService")) {
        completion(XCAError(@"native_follow_user_service_unavailable")); return;
    }
    NSUInteger generation = self.generation;
    __block BOOL finished = NO;
    __block BOOL positiveResult = NO;
    __weak XCANativeActions *weakSelf = self;
    void (^finish)(NSError *) = ^(NSError *failure) {
        dispatch_async(dispatch_get_main_queue(), ^{
            XCANativeActions *strongSelf = weakSelf;
            if (!strongSelf || finished) return;
            finished = YES;
            NSError *resultError = failure;
            if (generation != strongSelf.generation) {
                completion(XCAError(@"native_follow_cancelled"));
                return;
            }
            if (!resultError) resultError = [strongSelf actionGuardForAccount:account];
            id disposable = strongSelf.followDisposable;
            strongSelf.followDisposable = nil;
            if (XCAABI(disposable, @"dispose", "v16@0:8")) ((void (*)(id, SEL))objc_msgSend)(disposable, NSSelectorFromString(@"dispose"));
            completion(resultError);
        });
    };
    @try {
        id signal = XCAObj1(self.followOnlyInteractor, @"followWithId:", userID);
        if (!XCAABI(signal, @"subscribeNext:error:completed:", "@40@0:8@?16@?24@?32")) {
            completion(XCAError(@"native_follow_returned_no_subscribable_signal")); return;
        }
        void (^next)(id) = ^(id value) {
            BOOL result = XCAFollowResult(value, userID);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!finished) positiveResult = result;
            });
        };
        void (^failure)(NSError *) = ^(NSError *nativeError) {
            finish([nativeError isKindOfClass:NSError.class] ? nativeError : XCAError(@"native_follow_signal_error"));
        };
        void (^completed)(void) = ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                finish(positiveResult ? nil : XCAError(@"native_follow_completed_without_confirmed_result"));
            });
        };
        self.followDisposable = ((id (*)(id, SEL, id, id, id))objc_msgSend)(signal,
            NSSelectorFromString(@"subscribeNext:error:completed:"), next, failure, completed);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            finish(XCAError(@"native_follow_result_timeout"));
        });
    } @catch (NSException *exception) {
        finish(XCAError([@"native_follow_exception:" stringByAppendingString:exception.name ?: @"unknown"]));
    }
    } @catch (NSException *exception) {
        completion(XCAError([@"native_follow_preflight_exception:" stringByAppendingString:exception.name ?: @"unknown"]));
    }
}

- (id)nativeChatForUserID:(NSString *)userID accountID:(NSString *)account {
    id wrapper = self.preparedChats[userID];
    if (wrapper && [[self.chatAccounts objectForKey:wrapper] isEqualToString:account]) return wrapper;
    id chat = XCAObj1((id)NSClassFromString(@"XYPMMessageDataBaseManager"), @"chatWithChatUserId:", userID);
    if (XCAIsClass(chat, @"XYPMMessageChatModel") &&
        [XCAUserID(chat) isEqualToString:userID] && [XCAString(chat, @"ownerUserId") isEqualToString:account]) {
        wrapper = XCAObj(chat, @"asUserModel");
    }
    if (!wrapper) {
        id nativeUser = XCAObj1((id)NSClassFromString(@"XYPMUserDataManager"), @"userWithId:", userID);
        id buffer = XCAObj((id)NSClassFromString(@"XYPMMessageDataBufferManager"), @"sharedInstance");
        NSString *owner = XCAString(nativeUser, @"local_user_id");
        if (!owner.length) owner = XCAString(buffer, @"lastLoginUid");
        if (!XCAIsClass(nativeUser, @"XYPMMessageUserModel") ||
            ![XCAUserID(nativeUser) isEqualToString:userID] || ![owner isEqualToString:account]) return nil;
        Class cls = NSClassFromString(@"XYPMMessageChatUserModel");
        id allocated = cls ? [cls alloc] : nil;
        wrapper = XCAObj1(allocated, @"initWithUserModel:", nativeUser);
    }
    BOOL known = NO;
    BOOL group = XCABool(wrapper, @"isGroup", &known);
    if (!XCAIsClass(wrapper, @"XYPMMessageChatUserModel") || ![XCAUserID(wrapper) isEqualToString:userID] || !known || group) return nil;
    [self.chatAccounts setObject:account forKey:wrapper];
    if (self.preparedChats.count >= 64) [self.preparedChats removeObjectForKey:self.preparedChats.allKeys.firstObject];
    self.preparedChats[userID] = wrapper;
    return wrapper;
}

- (void)prepareChatForUserID:(NSString *)userID accountID:(NSString *)account completion:(void (^)(id _Nullable, NSError * _Nullable))completion {
    @try {
    [self checkAccount];
    NSError *guard = [self actionGuardForAccount:account];
    if (guard || !userID.length || [userID isEqualToString:account]) { completion(nil, guard ?: XCAError(@"native_chat_target_invalid")); return; }
        id wrapper = [self nativeChatForUserID:userID accountID:account];
        if (wrapper) { completion(wrapper, nil); return; }
        id network = XCAObj((id)NSClassFromString(@"XYPMMessageNetworkManager"), @"sharedManager");
        // Use the native request that refreshes its own user store. Its callback
        // ABI was not captured, so polling avoids guessing the block shape.
        if (!XCAABI(network, @"fetchUserInfoWithUserIds:", "v24@0:8@16")) {
            completion(nil, XCAError(@"native_chat_user_not_cached_and_reader_unavailable")); return;
        }
        ((void (*)(id, SEL, id))objc_msgSend)(network, NSSelectorFromString(@"fetchUserInfoWithUserIds:"), @[userID]);
        [self pollChatForUserID:userID accountID:account generation:self.generation attempt:0 completion:completion];
    } @catch (NSException *exception) {
        completion(nil, XCAError([@"native_chat_exception:" stringByAppendingString:exception.name ?: @"unknown"]));
    }
}

- (void)pollChatForUserID:(NSString *)userID accountID:(NSString *)account generation:(NSUInteger)generation
                 attempt:(NSUInteger)attempt completion:(void (^)(id _Nullable, NSError * _Nullable))completion {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSError *guard = [self actionGuardForAccount:account];
        if (generation != self.generation || guard) { completion(nil, guard ?: XCAError(@"native_chat_prepare_cancelled")); return; }
        @try {
            id wrapper = [self nativeChatForUserID:userID accountID:account];
            if (wrapper) { completion(wrapper, nil); return; }
            if (attempt >= 19) { completion(nil, XCAError(@"native_chat_user_reader_timeout_or_owner_unknown")); return; }
            [self pollChatForUserID:userID accountID:account generation:generation attempt:attempt + 1 completion:completion];
        } @catch (NSException *exception) {
            completion(nil, XCAError([@"native_chat_exception:" stringByAppendingString:exception.name ?: @"unknown"]));
        }
    });
}

- (BOOL)validateChat:(id)chat error:(NSError **)error {
    @try {
    NSString *account = chat ? [self.chatAccounts objectForKey:chat] : nil;
    NSError *failure = [self actionGuardForAccount:account];
    BOOL known = NO;
    BOOL group = XCABool(chat, @"isGroup", &known);
    if (!failure && (!XCAIsClass(chat, @"XYPMMessageChatUserModel") || !XCAUserID(chat).length || !known || group)) failure = XCAError(@"native_chat_invalid_or_unbound");
    if (error) *error = failure;
    return !failure;
    } @catch (NSException *exception) {
        if (error) *error = XCAError([@"native_chat_validation_exception:" stringByAppendingString:exception.name ?: @"unknown"]);
        return NO;
    }
}

- (id)sendCard:(id)card chat:(id)chat error:(NSError **)error {
    @try {
    if (![self validateChat:chat error:error]) return nil;
    if (!XCAIsClass(card, @"_TtC12XYMessageKit30ShareToMessageNoteCommentModel") ||
        !XCAString(card, @"commentId").length || !XCAString(card, @"noteId").length) {
        if (error) *error = XCAError(@"native_comment_card_identity_missing"); return nil;
    }
    id sender = XCAObj((id)NSClassFromString(@"XYPMMessageSendManager"), @"sharedManager");
    NSString *name = @"sendNoteCommentWithComment:text:baseChatModel:";
    if (!XCAABI(sender, name, "@40@0:8@16@24@32")) { if (error) *error = XCAError(@"native_comment_card_sender_unavailable"); return nil; }
        id message = ((id (*)(id, SEL, id, id, id))objc_msgSend)(sender, NSSelectorFromString(name), card, @"", chat);
        if (!message && error) *error = XCAError(@"native_comment_card_submission_returned_nil");
        return message;
    } @catch (NSException *exception) {
        if (error) *error = XCAError([@"native_comment_card_exception:" stringByAppendingString:exception.name ?: @"unknown"]);
        return nil;
    }
}

- (id)sendText:(NSString *)text chat:(id)chat error:(NSError **)error {
    @try {
    if (![self validateChat:chat error:error]) return nil;
    if (![text isKindOfClass:NSString.class] || !text.length) { if (error) *error = XCAError(@"native_text_is_empty"); return nil; }
    id sender = XCAObj((id)NSClassFromString(@"XYPMMessageSendManager"), @"sharedManager");
    NSString *name = @"sendTextMessageWithText:chatUserModel:";
    if (!XCAABI(sender, name, "@32@0:8@16@24")) { if (error) *error = XCAError(@"native_text_sender_unavailable"); return nil; }
        id message = ((id (*)(id, SEL, id, id))objc_msgSend)(sender, NSSelectorFromString(name), text, chat);
        if (!message && error) *error = XCAError(@"native_text_submission_returned_nil");
        return message;
    } @catch (NSException *exception) {
        if (error) *error = XCAError([@"native_text_exception:" stringByAppendingString:exception.name ?: @"unknown"]);
        return nil;
    }
}

- (void)cancel {
    self.generation += 1;
    id disposable = self.followDisposable;
    self.followDisposable = nil;
    @try {
        if (XCAABI(disposable, @"dispose", "v16@0:8")) ((void (*)(id, SEL))objc_msgSend)(disposable, NSSelectorFromString(@"dispose"));
    } @catch (NSException *exception) {
        (void)exception;
    }
}

@end
