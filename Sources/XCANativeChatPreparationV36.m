#import "XCANativeChatPreparationV36.h"
#import "XCANativeChatPreparationPolicyV36.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

typedef id (*NCPInitIMP40)(id __attribute__((ns_consumed)),SEL) __attribute__((ns_returns_retained));

static BOOL NCPABI(id object, NSString *name, const char *encoding) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, encoding) == 0;
}
static id NCPObject(id object, NSString *name) {
    if (!NCPABI(object, name, "@16@0:8")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}
static id NCPLookup(id object, NSString *name, id target) {
    if (!NCPABI(object, name, "@24@0:8@16")) return nil;
    @try { return ((id (*)(id, SEL, id))objc_msgSend)(object, NSSelectorFromString(name), target); }
    @catch (__unused NSException *exception) { return nil; }
}
static NSString *NCPID(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] != 24) return @"";
    NSCharacterSet *invalid = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
    return [value rangeOfCharacterFromSet:invalid].location == NSNotFound ? value : @"";
}
static BOOL NCPClass(id object, NSString *name) {
    Class cls = NSClassFromString(name); return cls && [object isKindOfClass:cls];
}
static BOOL NCPBool(id object, NSString *name, BOOL *known) {
    *known = NCPABI(object, name, "B16@0:8");
    if (!*known) return NO;
    @try { return ((BOOL (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { *known = NO; return NO; }
}
static BOOL NCPContext(NSString *account, NSString *target) {
    id manager = NCPObject((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    id user = NCPObject(manager, @"user");
    NSString *current = NCPID(NCPObject(user, @"userId"));
    if (!current.length) current = NCPID(NCPObject(user, @"userid"));
    return NSThread.isMainThread && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        NCPID(account).length && NCPID(target).length && ![account isEqual:target] && [current isEqual:account];
}
static NSError *NCPError(NSString *reason) {
    return [NSError errorWithDomain:@"XHSNativeChatPreparationV36" code:1
        userInfo:@{NSLocalizedDescriptionKey:reason ?: @"native_chat_pending", @"reason":reason ?: @"native_chat_pending"}];
}
static BOOL NCPChatValid(id chat, NSString *target, NSString *account) {
    BOOL ownerKnown = NO, groupKnown = NO, wrapperGroupKnown = NO;
    BOOL owner = NCPBool(chat,@"ownerUserCorrect",&ownerKnown), group = NCPBool(chat,@"isGroup",&groupKnown);
    id wrapper = NCPObject(chat, @"asUserModel");
    BOOL wrapperGroup = NCPBool(wrapper,@"isGroup",&wrapperGroupKnown);
    return XCAV36NativeChatVerified(NCPClass(chat,@"XYPMMessageChatModel"),
        [NCPID(NCPObject(chat,@"userId")) isEqual:target], [NCPID(NCPObject(chat,@"ownerUserId")) isEqual:account],
        ownerKnown,owner,groupKnown,group,NCPClass(wrapper,@"XYPMMessageChatUserModel"),
        [NCPID(NCPObject(wrapper,@"userId")) isEqual:target],wrapperGroupKnown,wrapperGroup);
}

@interface XCANativeChatPreparationV36 ()
@property(nonatomic, strong) NSMutableDictionary<NSString *,id> *prepared;
- (nullable id)resolveUser:(NSString *)target account:(NSString *)account evidence:(NSMutableDictionary *)evidence;
- (nullable id)chatFromFetchedUser:(id)user target:(NSString *)target account:(NSString *)account
                 contextValidator:(BOOL (^)(void))contextValidator evidence:(NSMutableDictionary *)evidence;
@end

@implementation XCANativeChatPreparationV36
+ (instancetype)shared { static id instance; static dispatch_once_t once; dispatch_once(&once,^{ instance = [self new]; }); return instance; }
- (instancetype)init { if ((self = [super init])) _prepared = [NSMutableDictionary dictionary]; return self; }
- (id)verifiedChatForUserID:(NSString *)userID accountID:(NSString *)accountID {
    if (!NCPContext(accountID,userID)) return nil;
    id chat = NCPLookup((id)NSClassFromString(@"XYPMMessageDataBaseManager"), @"chatWithChatUserId:",userID);
    if (NCPChatValid(chat,userID,accountID)) return chat;
    NSString *key = [NSString stringWithFormat:@"%@/%@",accountID,userID];
    chat = self.prepared[key];
    if (NCPChatValid(chat,userID,accountID)) return chat;
    [self.prepared removeObjectForKey:key]; return nil;
}
- (void)releaseUserID:(NSString *)userID accountID:(NSString *)accountID {
    if (!NSThread.isMainThread) return;
    [self.prepared removeObjectForKey:[NSString stringWithFormat:@"%@/%@",accountID,userID]];
}
- (id)resolveUser:(NSString *)target account:(NSString *)account evidence:(NSMutableDictionary *)evidence {
    if (!NCPContext(account,target)) { evidence[@"reason"] = @"native_chat_context_changed"; return nil; }
    id chat = [self verifiedChatForUserID:target accountID:account];
    if (chat) { evidence[@"chatSource"] = @"verified_existing_native_chat"; return chat; }
    id buffer = NCPObject((id)NSClassFromString(@"XYPMMessageDataBufferManager"),@"sharedInstance");
    BOOL bufferOwner = [NCPID(NCPObject(buffer,@"lastLoginUid")) isEqual:account];
    BOOL getChat = NCPABI(buffer,@"getChat:","@24@0:8@16");
    evidence[@"nativeBufferAccountIdentityBound"] = @(bufferOwner);
    evidence[@"nativeGetChatABIVerified"] = @(getChat);
    evidence[@"lookupArgumentClass"] = @"NSString";
    evidence[@"lookupArgumentContract"] = @"runtime_captured_NSString_target_user_id";
    evidence[@"dependencyStage"] = @"native_chat_string_lookup";
    if (!XCAV37NativeStringLookupMayRun(1,NCPContext(account,target),![account isEqual:target],bufferOwner,getChat)) {
        evidence[@"reason"] = !bufferOwner ? @"native_chat_buffer_account_unverified" : @"native_chat_string_lookup_abi_missing";
        return nil;
    }
    @try {
        // Two captured host calls passed an NSString user ID to getChat:, not a send wrapper.
        chat = ((id (*)(id, SEL, id))objc_msgSend)(buffer,NSSelectorFromString(@"getChat:"),target);
        evidence[@"nativeGetChatReturnedClass"] = NSStringFromClass([chat class]) ?: @"nil";
        if (!NCPChatValid(chat,target,account)) {
            evidence[@"reason"] = !chat ? @"native_chat_string_lookup_returned_nil" : @"native_chat_owner_recipient_or_wrapper_unverified";
            return nil;
        }
        self.prepared[[NSString stringWithFormat:@"%@/%@",account,target]] = chat;
        evidence[@"chatSource"] = @"native_getChat_NSString_user_id_asUserModel";
        evidence[@"nativeChatIdentityVerified"] = @YES;
        evidence[@"dependencyStage"] = @"native_private_chat_ready";
        [evidence removeObjectForKey:@"reason"];
        return chat;
    } @catch (__unused NSException *exception) { evidence[@"reason"] = @"native_chat_prepare_exception"; return nil; }
}
- (void)prepareUserID:(NSString *)userID accountID:(NSString *)accountID contextValidator:(BOOL (^)(void))contextValidator
          completion:(XCANativeChatCompletionV36)completion {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self prepareUserID:userID accountID:accountID contextValidator:contextValidator completion:completion]; }); return; }
    NSMutableDictionary *evidence = [@{@"feature":@"XCA_NATIVE_CHAT_PREPARATION_V40",@"navigationInvoked":@NO,
        @"identitySettersInvoked":@NO,@"rawUserValuesRecorded":@NO,@"nativeCacheInsertInvoked":@NO} mutableCopy];
    if (!contextValidator || !contextValidator() || !NCPContext(accountID,userID)) { completion(nil,evidence.copy,NCPError(@"native_chat_context_changed")); return; }
    id chat = [self resolveUser:userID account:accountID evidence:evidence];
    if (chat) {
        if (!contextValidator() || !NCPContext(accountID,userID)) { completion(nil,evidence.copy,NCPError(@"native_chat_context_changed")); return; }
        completion(chat,evidence.copy,nil); return;
    }
    id network = NCPObject((id)NSClassFromString(@"XYPMMessageNetworkManager"),@"sharedManager");
    BOOL callbackABI = NCPABI(network,@"fetchUserInfoWithUserIds:completionBlock:","v32@0:8@16@?24");
    evidence[@"nativeUserFetchCompletionABIVerified"] = @(callbackABI);
    evidence[@"nativeUserCallbackContract"] = @"runtime_captured_three_object_arrays_error";
    evidence[@"dependencyStage"] = @"native_chat_user_info_read";
    if (!callbackABI) {
        evidence[@"dependencyStage"] = @"native_chat_user_info_read";
        evidence[@"reason"] = @"native_chat_user_reader_abi_missing";
        completion(nil,evidence.copy,NCPError(@"native_chat_user_reader_abi_missing")); return;
    }
    __block BOOL finished = NO;
    void (^finish)(id,NSError *) = ^(id prepared,NSError *failure) {
        if (finished) return;
        BOOL current = contextValidator() && NCPContext(accountID,userID);
        BOOL verified = prepared && current && NCPChatValid(prepared,userID,accountID);
        if (!XCAV40PrepareMayFinish(finished,current,verified,failure != nil,0)) return;
        finished = YES;
        NSError *finalError = failure;
        if (!current) finalError = NCPError(@"native_chat_context_changed");
        if (!verified && !finalError) finalError = NCPError(@"native_chat_created_owner_or_recipient_unverified");
        if (verified && !finalError) {
            self.prepared[[NSString stringWithFormat:@"%@/%@",accountID,userID]] = prepared;
            evidence[@"nativeChatIdentityVerified"] = @YES;
            evidence[@"dependencyStage"] = @"native_private_chat_ready";
            [evidence removeObjectForKey:@"reason"];
        } else {
            evidence[@"reason"] = finalError.localizedDescription ?: @"native_chat_dependency_pending";
            evidence[@"nativeErrorDomain"] = finalError.domain ?: @"";
            evidence[@"nativeErrorCode"] = @(finalError.code);
        }
        completion(verified && !finalError ? prepared : nil,evidence.copy,finalError);
    };
    // V39 captured this exact three-object block signature on the native user-info reader.
    void (^callback)(NSArray *,NSArray *,NSError *) = ^(NSArray *users,NSArray *secondary,NSError *error) {
        dispatch_async(dispatch_get_main_queue(),^{
            if (finished) return;
            evidence[@"nativeUserInfoCallbackObserved"] = @YES;
            if (!contextValidator() || !NCPContext(accountID,userID)) { finish(nil,NCPError(@"native_chat_context_changed")); return; }
            if (error) { finish(nil,[error isKindOfClass:NSError.class] ? error : NCPError(@"native_user_info_callback_error_shape")); return; }
            evidence[@"dependencyStage"] = @"native_chat_user_info_callback";
            id selected = nil; NSUInteger matched = 0;
            for (id list in @[users ?: NSNull.null,secondary ?: NSNull.null]) {
                if (list == NSNull.null) continue;
                if (![list isKindOfClass:NSArray.class] || [list count] > 128) { finish(nil,NCPError(@"native_user_info_callback_array_shape_unverified")); return; }
                for (id value in list) {
                    if (!NCPClass(value,@"XYPMMessageUserModel") || ![NCPID(NCPObject(value,@"userId")) isEqual:userID]) continue;
                    if (selected && selected != value) { finish(nil,NCPError(@"native_user_info_callback_target_model_conflict")); return; }
                    if (!selected) { selected = value; matched++; }
                }
            }
            evidence[@"matchingNativeUserModelCount"] = @(matched);
            evidence[@"nativeUserClassVerified"] = @(selected != nil);
            if (!selected) { finish(nil,NCPError(@"native_user_info_callback_target_missing")); return; }
            id newlyCached = [self verifiedChatForUserID:userID accountID:accountID];
            if (newlyCached) { evidence[@"chatSource"] = @"native_cache_populated_after_user_info_callback"; finish(newlyCached,nil); return; }
            id prepared = [self chatFromFetchedUser:selected target:userID account:accountID contextValidator:contextValidator evidence:evidence];
            finish(prepared,prepared ? nil : NCPError(evidence[@"reason"] ?: @"native_chat_model_preparation_failed"));
        });
    };
    @try {
        evidence[@"nativeUserInfoReadRequested"] = @YES;
        ((void (*)(id,SEL,id,id))objc_msgSend)(network,NSSelectorFromString(@"fetchUserInfoWithUserIds:completionBlock:"),@[userID],callback);
    } @catch (__unused NSException *exception) { finish(nil,NCPError(@"native_chat_user_reader_exception")); }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(10.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if (!finished) { evidence[@"nativeUserInfoReadTimedOut"] = @YES; finish(nil,NCPError(@"native_user_info_callback_timeout")); }
    });
}
- (id)chatFromFetchedUser:(id)user target:(NSString *)target account:(NSString *)account
        contextValidator:(BOOL (^)(void))contextValidator evidence:(NSMutableDictionary *)evidence {
    evidence[@"dependencyStage"] = @"native_chat_model_construction";
    Class cls = NSClassFromString(@"XYPMMessageChatModel");
    id allocated = cls && [cls isSubclassOfClass:NSObject.class] ? [cls alloc] : nil;
    BOOL initABI = NCPABI(allocated,@"init","@16@0:8");
    BOOL updateABI = NCPABI(allocated,@"updateWithUserModel:","v24@0:8@16");
    BOOL chatIDSetterABI = NCPABI(allocated,@"setChat_id:","v24@0:8@16");
    BOOL ownerABI = NCPABI(allocated,@"setOwnerUserId:","v24@0:8@16");
    NSString *nativeUserID = NCPID(NCPObject(user,@"user_id"));
    NSString *nativeUserIDAlias = NCPID(NCPObject(user,@"userId"));
    BOOL nativeUserIDMatched = nativeUserID.length && [nativeUserID isEqual:target] &&
        [nativeUserID isEqual:nativeUserIDAlias];
    NSString *nativeOwner = NCPID(NCPObject(user,@"local_user_id"));
    BOOL ownerConflict = nativeOwner.length && ![nativeOwner isEqual:account];
    evidence[@"nativeChatConstructorABIVerified"] = @(initABI);
    evidence[@"nativeChatUserUpdateABIVerified"] = @(updateABI);
    evidence[@"nativeChatIDSetterABIVerified"] = @(chatIDSetterABI);
    evidence[@"nativeUserIDABIAndTargetMatched"] = @(nativeUserIDMatched);
    evidence[@"nativeChatOwnerSetterABIVerified"] = @(ownerABI);
    evidence[@"nativeUserOwnerConflict"] = @(ownerConflict);
    if (!XCAV40FetchedUserMayBuildChat(contextValidator() && NCPContext(account,target),
        NCPClass(user,@"XYPMMessageUserModel"),[NCPID(NCPObject(user,@"userId")) isEqual:target],0,
        ownerConflict,initABI,updateABI,ownerABI)) { evidence[@"reason"] = @"native_chat_user_or_constructor_contract_unverified"; return nil; }
    if (!XCAV40FetchedUserMayBindChatID(contextValidator() && NCPContext(account,target),
        NCPClass(user,@"XYPMMessageUserModel"),[NCPID(NCPObject(user,@"userId")) isEqual:target],
        NCPABI(user,@"user_id","@16@0:8"),nativeUserIDMatched,chatIDSetterABI)) {
        evidence[@"reason"] = @"native_chat_identity_binding_contract_unverified"; return nil;
    }
    @try {
        id chat = ((NCPInitIMP40)objc_msgSend)(allocated,@selector(init));
        if (!NCPClass(chat,@"XYPMMessageChatModel") ||
            !NCPABI(chat,@"setChat_id:","v24@0:8@16") ||
            !NCPABI(chat,@"updateWithUserModel:","v24@0:8@16") ||
            !NCPABI(chat,@"setOwnerUserId:","v24@0:8@16") ||
            !contextValidator() || !NCPContext(account,target)) {
            evidence[@"reason"] = @"native_chat_constructor_context_or_class_changed"; return nil;
        }
        // The host update method does not initialize chat_id. Bind it from
        // the validated native model before invoking the update route.
        evidence[@"identitySettersInvoked"] = @YES;
        evidence[@"userIdentitySetterInvoked"] = @NO;
        ((void (*)(id,SEL,id))objc_msgSend)(chat,NSSelectorFromString(@"setChat_id:"),nativeUserID);
        evidence[@"nativeChatIDBoundFromFetchedUser"] = @YES;
        ((void (*)(id,SEL,id))objc_msgSend)(chat,NSSelectorFromString(@"updateWithUserModel:"),user);
        if (![NCPID(NCPObject(chat,@"userId")) isEqual:target] || !contextValidator() || !NCPContext(account,target)) {
            evidence[@"reason"] = @"native_chat_updated_user_identity_unverified"; return nil;
        }
        evidence[@"dependencyStage"] = @"native_chat_owner_binding";
        ((void (*)(id,SEL,id))objc_msgSend)(chat,NSSelectorFromString(@"setOwnerUserId:"),account);
        evidence[@"pluginOwnedChatObjectConstructed"] = @YES;
        evidence[@"nativeOwnerSetterInvoked"] = @YES;
        evidence[@"identitySettersInvoked"] = @YES;
        evidence[@"userIdentitySetterInvoked"] = @NO;
        evidence[@"nativeUserIDDerivedFromFetchedModel"] = @YES;
        if (!contextValidator() || !NCPContext(account,target) || !NCPChatValid(chat,target,account)) {
            evidence[@"reason"] = @"native_chat_created_owner_or_recipient_unverified"; return nil;
        }
        evidence[@"chatSource"] = @"plugin_owned_native_chat_from_fetched_user";
        return chat;
    } @catch (__unused NSException *exception) { evidence[@"reason"] = @"native_chat_model_construction_exception"; return nil; }
}
@end
