#import "XCAProbe.h"

#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>

/* This file intentionally has no dependency on the app's private headers.
 * Every call is guarded by an exact arm64 Objective-C type encoding. */

typedef NS_ENUM(uint8_t, XCAProbeKind) {
    XCAProbeString,
    XCAProbeObjectValue,
    XCAProbeBool,
    XCAProbeInt,
    XCAProbeUInt,
    XCAProbeInt32,
};

typedef struct {
    __unsafe_unretained NSString *key;
    __unsafe_unretained NSString *selector;
    XCAProbeKind kind;
    __unsafe_unretained NSString *nestedRole;
} XCAProbeField;

static NSString *const XCAProbeAnyObjectEncoding = @"@16@0:8";
static NSString *const XCAProbeBoolEncoding = @"B16@0:8";
static NSString *const XCAProbeIntEncoding = @"q16@0:8";
static NSString *const XCAProbeUIntEncoding = @"Q16@0:8";
static NSString *const XCAProbeInt32Encoding = @"i16@0:8";
static const NSUInteger XCAProbeMaxString = 192;
static const NSUInteger XCAProbeMaxBytes = 4096;

#define F(k, s, t) { @k, @s, (t), nil }
#define FO(k, s, role) { @k, @s, XCAProbeObjectValue, @role }

/* Only identity, relation, and state fields are listed.  Text, credentials,
 * URLs, images, token-like fields, and arbitrary dictionaries are omitted. */
static const XCAProbeField XCAUserFields[] = {
    F("userid", "userid", XCAProbeString),
    F("userId", "userId", XCAProbeString),
    F("followed", "followed", XCAProbeBool),
    F("isFollowed", "isFollowed", XCAProbeBool),
    F("notFollowing", "notFollowing", XCAProbeBool),
    F("blocked", "blocked", XCAProbeBool),
    F("blocking", "blocking", XCAProbeBool),
    F("followStatus", "fstatus", XCAProbeString),
    F("currentUserFlag", "currentUserFlag", XCAProbeString),
    F("relationshipInfo", "relationshipInfo", XCAProbeString),
};

static const XCAProbeField XCACommentFields[] = {
    F("commentID", "commentId", XCAProbeString),
    F("objectID", "oid", XCAProbeString),
    F("isSubComment", "isSubComment", XCAProbeBool),
    FO("user", "user", "user"),
    F("createdAt", "time", XCAProbeInt),
    FO("targetComment", "targetComment", "comment"),
    FO("replyTargetInfo", "replyTargetInfo", "relation"),
    FO("forwardToNote", "forwardToNote", "note"),
    F("commentStatus", "commentStatus", XCAProbeInt),
    F("commentType", "commentType", XCAProbeInt),
    F("relatableToNote", "relatableToNote", XCAProbeBool),
    F("invalid", "invalid", XCAProbeBool),
};

static const XCAProbeField XCANoteFields[] = {
    F("noteID", "noteId", XCAProbeString),
    F("objectID", "oid", XCAProbeString),
    FO("user", "user", "user"),
    F("realUserID", "realUserId", XCAProbeString),
    F("noteType", "noteType", XCAProbeUInt),
    F("isSourceItem", "isSourceItem", XCAProbeBool),
    F("isGoodsNote", "isGoodsNote", XCAProbeBool),
};

static const XCAProbeField XCAChatFields[] = {
    F("userID", "userId", XCAProbeString),
    F("receiverID", "receiverId", XCAProbeString),
    F("ownerUserID", "ownerUserId", XCAProbeString),
    F("chatID", "chatId", XCAProbeString),
    F("isGroup", "isGroup", XCAProbeBool),
    F("unreadCount", "unreadCount", XCAProbeInt),
};

/* Chat-set rows are the message-center ingress envelope observed before the
 * comment list is opened.  Keep only routing identity and unread state. */
static const XCAProbeField XCAChatSetFields[] = {
    F("chatID", "chatId", XCAProbeString),
    F("chatsetID", "chatset_id", XCAProbeString),
    F("localChatsetID", "local_chatset_id", XCAProbeString),
    F("type", "type", XCAProbeString),
    F("bizType", "bizType", XCAProbeString),
    F("bizID", "bizId", XCAProbeString),
    F("lastMessageSenderID", "last_message_sender_id", XCAProbeString),
    F("unreadCount", "unread_count", XCAProbeInt),
    F("lastActivatedAt", "last_activated_at", XCAProbeInt),
    F("localLastViewAt", "local_last_view_at", XCAProbeInt),
    F("muted", "muted", XCAProbeBool),
    F("hasUnreadMessage", "has_unread_message", XCAProbeBool),
    F("isStickTop", "isStickTop", XCAProbeBool),
    FO("lastChat", "lastChat", "chat"),
};

static const XCAProbeField XCACardFields[] = {
    F("commentID", "commentId", XCAProbeString),
    F("noteID", "noteId", XCAProbeString),
    FO("forwardToNote", "forwardToNote", "note"),
    FO("user", "user", "user"),
    F("noteType", "noteType", XCAProbeString),
    F("messageType", "messageTypeStr", XCAProbeString),
    F("isAIAgent", "isAIAgent", XCAProbeBool),
    F("commentVersion", "commentVersion", XCAProbeObjectValue),
    FO("comment", "comment", "comment"),
};

static const XCAProbeField XCARelationFields[] = {
    F("ID", "id", XCAProbeString),
    F("userID", "userId", XCAProbeString),
    F("commentID", "commentId", XCAProbeString),
    F("noteID", "noteId", XCAProbeString),
    F("status", "status", XCAProbeInt),
    F("type", "type", XCAProbeInt),
    F("followed", "followed", XCAProbeBool),
    F("isFollowing", "isFollowing", XCAProbeBool),
    FO("replyUser", "replyUser", "user"),
};

static const XCAProbeField XCAInteractionFields[] = {
    F("ID", "id", XCAProbeString),
    F("type", "type", XCAProbeInt),
    F("timestamp", "timestamp", XCAProbeInt),
    FO("userInfo", "userInfo", "interactionUser"),
    FO("contentInfo", "contentInfo", "interactionContent"),
    FO("referenceInfo", "referenceInfo", "interactionReference"),
    FO("coverInfo", "coverInfo", "interactionCover"),
    /* The model exposes this as a typed NSDictionary.  The container reader
     * only retains explicit identity keys and approved native child models. */
    FO("rawJSONDictionary", "rawJSONDictionary", "ingress"),
};

static const XCAProbeField XCAInteractionUserFields[] = {
    F("userID", "userId", XCAProbeString),
    F("followStatus", "fstatus", XCAProbeString),
    F("isAIAgent", "isAiAgent", XCAProbeBool),
};

static const XCAProbeField XCAInteractionContentFields[] = {
    F("ID", "id", XCAProbeString),
    /* Content text is intentionally omitted. */
};

static const XCAProbeField XCAInteractionReferenceFields[] = {
    F("ID", "id", XCAProbeString),
    F("interceptType", "interceptType", XCAProbeString),
};

static const XCAProbeField XCAInteractionCoverFields[] = {
    F("ID", "id", XCAProbeString),
};

static const XCAProbeField XCAMessageFields[] = {
    F("messageID", "messageId", XCAProbeString),
    F("timestamp", "timeStamp", XCAProbeInt),
    F("type", "type", XCAProbeUInt),
    F("businessCategory", "businessCategory", XCAProbeInt),
    F("followStatus", "followStatue", XCAProbeInt),
    F("isOnline", "isOnline", XCAProbeBool),
    F("uuid", "uuid", XCAProbeString),
    F("message_id", "message_id", XCAProbeString),
    F("local_message_id", "local_message_id", XCAProbeString),
    F("receiver_id", "receiver_id", XCAProbeString),
    F("sender_id", "sender_id", XCAProbeString),
    F("chat_id", "chat_id", XCAProbeString),
    F("sendStatus", "sendStatus", XCAProbeInt),
    F("extraStatus", "extraStatus", XCAProbeInt),
    F("antiSpanReason", "antiSpanReason", XCAProbeString),
    FO("contentDictionary", "contentDictionary", "ingress"),
};

static const XCAProbeField XCAUpdateResponseFields[] = {
    F("updateType", "updateType", XCAProbeInt),
    FO("updateInfo", "updateInfo", "ingress"),
};

/* Typed comment-list responses are already present during an interaction
 * refresh.  Record list identity and pagination state; child arrays are
 * traversed through the existing bounded comment-role reader. */
static const XCAProbeField XCACommentResponseFields[] = {
    F("authorID", "authorId", XCAProbeString),
    FO("comments", "comments", "comment"),
    F("commentCount", "commentCount", XCAProbeInt),
    F("commentCountL1", "commentCountL1", XCAProbeInt),
    F("inited", "inited", XCAProbeBool),
    F("hasMore", "hasMore", XCAProbeBool),
    F("isNewFrame", "isNewFrame", XCAProbeBool),
    F("pageDataType", "pageDataType", XCAProbeString),
    F("hasLoadAll", "hasLoadAll", XCAProbeBool),
};

static const XCAProbeField XCACommentIntentResponseFields[] = {
    FO("comments", "comments", "comment"),
    F("hasMore", "hasMore", XCAProbeBool),
};

static const XCAProbeField XCACommentFocusResponseFields[] = {
    FO("rootComment", "rootComment", "comment"),
    FO("subComments", "subComments", "comment"),
    F("hasMore", "hasMore", XCAProbeBool),
};

static const XCAProbeField XCACommentListResponseFields[] = {
    FO("items", "items", "comment"),
    F("hasMore", "hasMore", XCAProbeBool),
};

static const XCAProbeField XCAMessageCacheFields[] = {
    F("chatID", "chatId", XCAProbeString),
    F("startID", "startId", XCAProbeInt),
    F("lastID", "lastId", XCAProbeInt),
    F("chatStartStoreID", "chatStartStoreId", XCAProbeInt),
    F("isGroup", "isGroup", XCAProbeBool),
    FO("messages", "messages", "message"),
};

static const XCAProbeField XCAMessageBoxListFields[] = {
    FO("messages", "messages", "message"),
    F("unreadCount", "unreadCount", XCAProbeInt),
    F("hasMore", "hasMore", XCAProbeBool),
};

static const XCAProbeField XCALatestMessageDataSourceFields[] = {
    F("chatID", "chatId", XCAProbeString),
    F("startID", "startId", XCAProbeInt),
    F("lastID", "lastId", XCAProbeInt),
    FO("messages", "messages", "message"),
    F("active", "active", XCAProbeBool),
    F("isFetching", "isFetching", XCAProbeBool),
};

static const XCAProbeField XCALocateMessageDataSourceFields[] = {
    F("chatID", "chatId", XCAProbeString),
    F("startID", "startId", XCAProbeInt),
    F("lastID", "lastId", XCAProbeInt),
    F("locateStoreID", "locateStoreId", XCAProbeInt),
    FO("messages", "messages", "message"),
    F("isLoading", "isLoading", XCAProbeBool),
    F("isGroup", "isGroup", XCAProbeBool),
};

static const XCAProbeField XCAEnvironmentFields[] = {
    F("noteID", "noteId", XCAProbeString),
    F("authorID", "authorId", XCAProbeString),
    FO("baseNote", "baseNote", "note"),
    F("noteFeedType", "noteFeedType", XCAProbeInt32),
    F("noteType", "noteType", XCAProbeString),
    F("isRelatedNote", "isRelatedNote", XCAProbeBool),
    F("isInSecondaryCommentPage", "isInSecondaryCommentPage", XCAProbeBool),
    F("isFromCommentPage", "isFromCommentPage", XCAProbeBool),
    F("modernContainer", "modernContainer", XCAProbeBool),
};

static const XCAProbeField XCAMessageCenterFields[] = {
    F("localAccountID", "local_user_id", XCAProbeString),
    F("commentAndMentionCount", "commentAndMetionCount", XCAProbeInt),
    F("lastInteractionTimestamp", "lastUserInteractionTimeStamp", XCAProbeInt),
};

static const XCAProbeField XCAInteractionCellFields[] = {
    FO("raw", "raw", "interaction"),
    F("userID", "userId", XCAProbeString),
    F("muted", "muted", XCAProbeBool),
};

static BOOL XCAProbeRole(NSString *role, const XCAProbeField **fields, NSUInteger *count) {
    if (![role isKindOfClass:NSString.class]) return NO;
    if ([role isEqualToString:@"comment"]) { *fields = XCACommentFields; *count = sizeof(XCACommentFields) / sizeof(*XCACommentFields); return YES; }
    if ([role isEqualToString:@"note"]) { *fields = XCANoteFields; *count = sizeof(XCANoteFields) / sizeof(*XCANoteFields); return YES; }
    if ([role isEqualToString:@"user"]) { *fields = XCAUserFields; *count = sizeof(XCAUserFields) / sizeof(*XCAUserFields); return YES; }
    if ([role isEqualToString:@"chat"]) { *fields = XCAChatFields; *count = sizeof(XCAChatFields) / sizeof(*XCAChatFields); return YES; }
    if ([role isEqualToString:@"chatSet"]) { *fields = XCAChatSetFields; *count = sizeof(XCAChatSetFields) / sizeof(*XCAChatSetFields); return YES; }
    if ([role isEqualToString:@"card"]) { *fields = XCACardFields; *count = sizeof(XCACardFields) / sizeof(*XCACardFields); return YES; }
    if ([role isEqualToString:@"relation"]) { *fields = XCARelationFields; *count = sizeof(XCARelationFields) / sizeof(*XCARelationFields); return YES; }
    if ([role isEqualToString:@"interaction"]) { *fields = XCAInteractionFields; *count = sizeof(XCAInteractionFields) / sizeof(*XCAInteractionFields); return YES; }
    if ([role isEqualToString:@"interactionUser"]) { *fields = XCAInteractionUserFields; *count = sizeof(XCAInteractionUserFields) / sizeof(*XCAInteractionUserFields); return YES; }
    if ([role isEqualToString:@"interactionContent"]) { *fields = XCAInteractionContentFields; *count = sizeof(XCAInteractionContentFields) / sizeof(*XCAInteractionContentFields); return YES; }
    if ([role isEqualToString:@"interactionReference"]) { *fields = XCAInteractionReferenceFields; *count = sizeof(XCAInteractionReferenceFields) / sizeof(*XCAInteractionReferenceFields); return YES; }
    if ([role isEqualToString:@"interactionCover"]) { *fields = XCAInteractionCoverFields; *count = sizeof(XCAInteractionCoverFields) / sizeof(*XCAInteractionCoverFields); return YES; }
    if ([role isEqualToString:@"message"]) { *fields = XCAMessageFields; *count = sizeof(XCAMessageFields) / sizeof(*XCAMessageFields); return YES; }
    if ([role isEqualToString:@"updateResponse"]) { *fields = XCAUpdateResponseFields; *count = sizeof(XCAUpdateResponseFields) / sizeof(*XCAUpdateResponseFields); return YES; }
    if ([role isEqualToString:@"commentResponse"]) { *fields = XCACommentResponseFields; *count = sizeof(XCACommentResponseFields) / sizeof(*XCACommentResponseFields); return YES; }
    if ([role isEqualToString:@"commentIntentResponse"]) { *fields = XCACommentIntentResponseFields; *count = sizeof(XCACommentIntentResponseFields) / sizeof(*XCACommentIntentResponseFields); return YES; }
    if ([role isEqualToString:@"commentFocusResponse"]) { *fields = XCACommentFocusResponseFields; *count = sizeof(XCACommentFocusResponseFields) / sizeof(*XCACommentFocusResponseFields); return YES; }
    if ([role isEqualToString:@"commentListResponse"]) { *fields = XCACommentListResponseFields; *count = sizeof(XCACommentListResponseFields) / sizeof(*XCACommentListResponseFields); return YES; }
    if ([role isEqualToString:@"messageCache"]) { *fields = XCAMessageCacheFields; *count = sizeof(XCAMessageCacheFields) / sizeof(*XCAMessageCacheFields); return YES; }
    if ([role isEqualToString:@"messageBoxList"]) { *fields = XCAMessageBoxListFields; *count = sizeof(XCAMessageBoxListFields) / sizeof(*XCAMessageBoxListFields); return YES; }
    if ([role isEqualToString:@"latestMessageDataSource"]) { *fields = XCALatestMessageDataSourceFields; *count = sizeof(XCALatestMessageDataSourceFields) / sizeof(*XCALatestMessageDataSourceFields); return YES; }
    if ([role isEqualToString:@"locateMessageDataSource"]) { *fields = XCALocateMessageDataSourceFields; *count = sizeof(XCALocateMessageDataSourceFields) / sizeof(*XCALocateMessageDataSourceFields); return YES; }
    if ([role isEqualToString:@"environment"]) { *fields = XCAEnvironmentFields; *count = sizeof(XCAEnvironmentFields) / sizeof(*XCAEnvironmentFields); return YES; }
    if ([role isEqualToString:@"messageCenter"]) { *fields = XCAMessageCenterFields; *count = sizeof(XCAMessageCenterFields) / sizeof(*XCAMessageCenterFields); return YES; }
    if ([role isEqualToString:@"interactionCell"]) { *fields = XCAInteractionCellFields; *count = sizeof(XCAInteractionCellFields) / sizeof(*XCAInteractionCellFields); return YES; }
    return NO;
}

static NSString *XCAProbeEncoding(XCAProbeKind kind) {
    switch (kind) {
        case XCAProbeBool: return XCAProbeBoolEncoding;
        case XCAProbeInt: return XCAProbeIntEncoding;
        case XCAProbeUInt: return XCAProbeUIntEncoding;
        case XCAProbeInt32: return XCAProbeInt32Encoding;
        case XCAProbeString:
        case XCAProbeObjectValue: return XCAProbeAnyObjectEncoding;
    }
    return @"";
}

static NSString *XCAProbeSafeString(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    if ([(NSString *)value length] > XCAProbeMaxString) return [(NSString *)value substringToIndex:XCAProbeMaxString];
    return value;
}

static NSString *XCAProbePropertyType(NSString *attributes) {
    if (!attributes.length || ![attributes hasPrefix:@"T"]) return nil;
    NSString *type = [[attributes componentsSeparatedByString:@","] firstObject];
    return type.length > 1 && type.length <= 80 ? [type substringFromIndex:1] : nil;
}

static id XCAProbeObjectSend(id object, SEL selector) {
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

static BOOL XCAProbeBoolSend(id object, SEL selector) {
    return ((BOOL (*)(id, SEL))objc_msgSend)(object, selector);
}

static int64_t XCAProbeIntSend(id object, SEL selector) {
    return ((int64_t (*)(id, SEL))objc_msgSend)(object, selector);
}

static uint64_t XCAProbeUIntSend(id object, SEL selector) {
    return ((uint64_t (*)(id, SEL))objc_msgSend)(object, selector);
}

static int32_t XCAProbeInt32Send(id object, SEL selector) {
    return ((int32_t (*)(id, SEL))objc_msgSend)(object, selector);
}

static BOOL XCAProbeJSONSizeOK(NSDictionary *result) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:result options:0 error:NULL];
    return data && data.length <= XCAProbeMaxBytes;
}

static NSDictionary *XCAProbeBuild(id object, NSString *role, NSUInteger depth);

static NSArray<NSString *> *XCAProbeClassNames(NSString *role) {
    NSDictionary *names = @{
        @"user":@[@"XYPHUser", @"XYPFUser"],
        @"comment":@[@"XYPHNoteComment"],
        @"card":@[@"XYPHNoteComment", @"_TtC12XYMessageKit30ShareToMessageNoteCommentModel"],
        @"note":@[@"XYPHBaseNote"],
        @"chat":@[@"XYPMMessageChatModel", @"XYPMMessageChatUserModel", @"XYPMMessageChatGroupModel"],
        @"chatSet":@[@"XYPMMessageChatSetModel"],
        @"relation":@[@"XYCommentReplyTargetInfo"],
        @"interaction":@[@"_TtC12XYMessageKit20InteractMessageModel"],
        @"interactionUser":@[@"_TtCC12XYMessageKit20InteractMessageModel8UserInfo"],
        @"interactionContent":@[@"_TtCC12XYMessageKit20InteractMessageModel15InteractContent"],
        @"interactionReference":@[@"_TtCC12XYMessageKit20InteractMessageModel16ReferenceContent"],
        @"interactionCover":@[@"_TtCC12XYMessageKit20InteractMessageModel9CoverInfo"],
        @"interactionCell":@[@"_TtC14XYMessageUIKit24InteractMessageCellModel"],
        @"message":@[@"XYIANotificationMessage", @"XYPMMessageMessageModel"],
        @"updateResponse":@[@"XYPMMessageUpdateResponse"],
        @"commentResponse":@[@"_TtC11XYNoteBasic24NoteCommentResponseModel"],
        @"commentIntentResponse":@[@"_TtC11XYNoteBasic30NoteCommentIntentResponseModel"],
        @"commentFocusResponse":@[@"_TtC11XYNoteBasic29NoteCommentFocusResponseModel"],
        @"commentListResponse":@[@"_TtC12XYNoteModels21XYCommentListResponse"],
        @"messageCache":@[@"_TtC12XYMessageKit17MessageCacheModel"],
        @"messageBoxList":@[@"MessageBoxListInfo"],
        @"latestMessageDataSource":@[@"_TtC14XYMessageUIKit24LastestMessageDataSource"],
        @"locateMessageDataSource":@[@"_TtC14XYMessageUIKit23LocateMessageDataSource"],
        @"environment":@[@"XYCommentEnvironment"],
        @"messageCenter":@[@"XYPMMessageCenterModel"]
    };
    return names[role] ?: @[];
}

static BOOL XCAProbeTrustedClass(id object, NSString *role) {
    NSArray<NSString *> *names = XCAProbeClassNames(role);
    Class cls = object_getClass(object);
    /* Traversing runtime metadata has no effect on the host object. */
    for (NSUInteger i = 0; cls && i < 32; i++, cls = class_getSuperclass(cls)) {
        for (NSString *name in names) {
            /* Swift NSStringFromClass can use a demangled display name. Class
             * identity from its verified mangled runtime name is authoritative. */
            if (cls == NSClassFromString(name)) return YES;
        }
    }
    return NO;
}

static NSString *XCAProbeDetectedRole(id object) {
    if (!object) return @"ingress";
    for (NSString *role in @[@"interaction", @"interactionCell", @"messageCenter", @"message", @"updateResponse", @"commentResponse", @"commentIntentResponse", @"commentFocusResponse", @"commentListResponse", @"messageCache", @"messageBoxList", @"latestMessageDataSource", @"locateMessageDataSource", @"comment", @"note", @"chatSet", @"chat", @"user", @"relation"]) {
        if (XCAProbeTrustedClass(object, role)) return role;
    }
    return @"ingress";
}

static id XCAProbeFoundationValue(id value, NSUInteger depth, BOOL allowScalar) {
    if (!value || value == NSNull.null) return @{ @"returnedNil":@YES };
    NSString *text = XCAProbeSafeString(value);
    if (text) return allowScalar ? (id)text : @{ @"class":@"NSString", @"contentOmitted":@YES };
    if ([value isKindOfClass:NSNumber.class]) {
        if (!allowScalar) return @{ @"class":@"NSNumber", @"valueOmitted":@YES };
        return isfinite([value doubleValue]) ? value : @"nonfinite";
    }
    if (depth >= 2) return @{ @"class":NSStringFromClass(object_getClass(value)) ?: @"", @"depthLimited":@YES };
    return XCAProbeBuild(value, XCAProbeDetectedRole(value), depth + 1);
}

static NSDictionary *XCAProbeContainer(id object, NSString *role, NSUInteger depth) {
    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:@{
        @"class":NSStringFromClass(object_getClass(object)) ?: @"", @"role":role ?: @"", @"depth":@(depth)
    }];
    if ([object isKindOfClass:NSArray.class]) {
        NSArray *array = object;
        result[@"count"] = @(array.count);
        NSMutableArray *items = [NSMutableArray array];
        for (NSUInteger i = 0; i < MIN(array.count, 3U); i++) {
            NSString *itemRole = XCAProbeDetectedRole(array[i]);
            /* Collection membership is not a native model relationship; keep
             * one level available for a comment's approved user/parent IDs. */
            if (![itemRole isEqualToString:@"ingress"] && depth < 2) [items addObject:XCAProbeBuild(array[i], itemRole, depth)];
            else [items addObject:XCAProbeFoundationValue(array[i], depth, NO)];
        }
        result[@"samples"] = [items copy];
        result[@"omittedCount"] = @(array.count - items.count);
    } else {
        NSDictionary *dictionary = object;
        result[@"count"] = @(dictionary.count);
        NSMutableDictionary *fields = [NSMutableDictionary dictionary];
        /* No allKeys/description dump, and no arbitrary key traversal. */
        NSArray *approvedKeys = @[@"id", @"comment_id", @"commentId", @"note_id", @"noteId", @"user_id", @"userId",
            @"author_id", @"authorId", @"local_user_id", @"message_id", @"messageId", @"local_message_id", @"uuid",
            @"timestamp", @"timeStamp", @"type", @"sendStatus", @"extraStatus", @"data", @"userInfo", @"contentInfo",
            @"referenceInfo", @"coverInfo", @"note", @"comment", @"user", @"author", @"payload",
            @"user_info", @"content_info", @"reference_info", @"cover_info",
            @"items", @"messages", @"rawJSONDictionary", @"contentDictionary", @"updateInfo"];
        for (NSString *key in approvedKeys) {
            id value = dictionary[key];
            BOOL allowScalar = ![@[@"data", @"userInfo", @"contentInfo", @"referenceInfo", @"coverInfo", @"note", @"comment",
                @"user", @"author", @"payload", @"items", @"messages", @"rawJSONDictionary", @"contentDictionary", @"updateInfo"] containsObject:key];
            if ([@[@"user_info", @"content_info", @"reference_info", @"cover_info"] containsObject:key]) allowScalar = NO;
            if (value) fields[key] = XCAProbeFoundationValue(value, depth, allowScalar);
        }
        result[@"fields"] = [fields copy];
        result[@"omittedOtherKeys"] = @YES;
        if (depth < 2) {
            /* Returned wrappers have not supplied verified key names. Inspect
             * at most sixteen existing dictionary values, and preserve only
             * values whose runtime class is an approved native identity model.
             * Do not record arbitrary keys, strings, or unknown objects. */
            NSMutableArray *nativeValues = [NSMutableArray array];
            NSUInteger examined = 0;
            for (id key in dictionary) {
                if (examined++ >= 16 || nativeValues.count >= 2) break;
                id value = dictionary[key];
                NSString *nativeRole = XCAProbeDetectedRole(value);
                if ([nativeRole isEqualToString:@"ingress"]) continue;
                NSDictionary *snapshot = XCAProbeBuild(value, nativeRole, depth + 1);
                [nativeValues addObject:snapshot];
            }
            if (nativeValues.count) result[@"nativeValues"] = [nativeValues copy];
            result[@"examinedValueLimit"] = @16;
        }
    }
    return [result copy];
}

static id XCAProbeNestedValue(id value, NSString *nestedRole, NSUInteger depth) {
    if (!value || value == NSNull.null) return nil;
    if (depth >= 2) return @{ @"class":NSStringFromClass(object_getClass(value)) ?: @"", @"depthLimited":@YES };
    return XCAProbeBuild(value, nestedRole, depth + 1);
}

static NSDictionary *XCAProbeBuild(id object, NSString *role, NSUInteger depth) {
    const XCAProbeField *fields = NULL;
    NSUInteger count = 0;
    NSString *className = object ? NSStringFromClass(object_getClass(object)) : @"nil";
    if ([object isKindOfClass:NSArray.class] || [object isKindOfClass:NSDictionary.class]) return XCAProbeContainer(object, role, depth);
    if ([role isEqualToString:@"ingress"]) role = XCAProbeDetectedRole(object);
    if (!XCAProbeRole(role, &fields, &count)) {
        return @{ @"supported":@NO, @"role":role ?: @"", @"class":className ?: @"" };
    }
    if (!object) return @{ @"supported":@YES, @"role":role ?: @"", @"class":@"nil", @"objectNil":@YES };

    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:@{
        @"supported":@YES, @"role":role ?: @"", @"class":className ?: @"", @"depth":@(depth)
    }];
    NSMutableDictionary *fieldResults = [NSMutableDictionary dictionary];
    Class cls = object_getClass(object);
    BOOL classApproved = XCAProbeTrustedClass(object, role);
    result[@"classApproved"] = @(classApproved);
    for (NSUInteger i = 0; i < count; i++) {
        XCAProbeField field = fields[i];
        SEL selector = NSSelectorFromString(field.selector);
        Method method = class_getInstanceMethod(cls, selector);
        const char *encodingC = method ? method_getTypeEncoding(method) : NULL;
        NSString *encoding = encodingC ? [NSString stringWithUTF8String:encodingC] : @"";
        NSString *expected = XCAProbeEncoding(field.kind);
        BOOL exists = method != NULL;
        BOOL signatureOK = exists && [encoding isEqualToString:expected];
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        if (![field.key isEqualToString:field.selector]) entry[@"selector"] = field.selector;
        if (exists) {
            entry[@"encoding"] = encoding.length <= 96 ? encoding : @"oversize";
            entry[@"signatureOK"] = @(signatureOK);
        } else entry[@"exists"] = @NO;
        objc_property_t property = class_getProperty(cls, field.selector.UTF8String);
        const char *propertyC = property ? property_getAttributes(property) : NULL;
        NSString *attributes = propertyC ? [NSString stringWithUTF8String:propertyC] : nil;
        NSString *propertyType = XCAProbePropertyType(attributes);
        if (propertyType) entry[@"propertyType"] = propertyType;
        if (attributes.length) entry[@"propertyReadonly"] = @([[attributes componentsSeparatedByString:@","] containsObject:@"R"]);
        if (exists && !classApproved) entry[@"read"] = @NO;
        if (signatureOK && classApproved) {
            @try {
                if (field.kind == XCAProbeBool) {
                    entry[@"value"] = @(XCAProbeBoolSend(object, selector));
                    entry[@"returnedNil"] = @NO;
                } else if (field.kind == XCAProbeInt) {
                    entry[@"value"] = @(XCAProbeIntSend(object, selector));
                    entry[@"returnedNil"] = @NO;
                } else if (field.kind == XCAProbeUInt) {
                    entry[@"value"] = @(XCAProbeUIntSend(object, selector));
                    entry[@"returnedNil"] = @NO;
                } else if (field.kind == XCAProbeInt32) {
                    entry[@"value"] = @(XCAProbeInt32Send(object, selector));
                    entry[@"returnedNil"] = @NO;
                } else {
                    id value = XCAProbeObjectSend(object, selector);
                    entry[@"returnedNil"] = @(value == nil);
                    if (value) {
                        entry[@"returnedNil"] = @NO;
                        if (field.nestedRole.length) {
                            entry[@"value"] = XCAProbeNestedValue(value, field.nestedRole, depth);
                        } else {
                            NSString *string = XCAProbeSafeString(value);
                            if (string) entry[@"value"] = string;
                            else if ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue])) entry[@"value"] = value;
                            else entry[@"valueClass"] = NSStringFromClass(object_getClass(value)) ?: @"";
                        }
                    }
                }
            } @catch (__unused NSException *exception) {
                entry[@"error"] = @"exception";
                [entry removeObjectForKey:@"returnedNil"];
            }
        }
        fieldResults[field.key] = [entry copy];
    }
    result[@"fields"] = [fieldResults copy];
    return [result copy];
}

static NSDictionary *XCAProbeCompactSnapshot(NSDictionary *snapshot, NSUInteger depth) {
    NSMutableDictionary *compact = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"class", @"role", @"supported", @"classApproved", @"count", @"omittedCount"]) {
        if (snapshot[key]) compact[key] = snapshot[key];
    }
    if (depth >= 5) { compact[@"depthLimited"] = @YES; return compact; }
    NSDictionary *fields = [snapshot[@"fields"] isKindOfClass:NSDictionary.class] ? snapshot[@"fields"] : nil;
    NSMutableDictionary *kept = [NSMutableDictionary dictionary];
    NSArray *identities = @[@"ID", @"id", @"commentID", @"noteID", @"objectID", @"userid", @"userId", @"userID", @"authorID", @"ownerUserID",
        @"comment_id", @"commentId", @"note_id", @"noteId", @"user_id", @"author_id", @"authorId", @"local_user_id",
        @"messageID", @"uuid", @"message_id", @"local_message_id", @"receiver_id", @"sender_id", @"chat_id", @"chatID",
        @"isSubComment", @"commentType", @"commentStatus", @"createdAt", @"timestamp", @"type", @"sendStatus", @"extraStatus",
        @"followed", @"isFollowed", @"followStatus", @"hasMore", @"commentCount", @"commentCountL1", @"unreadCount", @"updateType"];
    NSArray *relations = @[@"user", @"userInfo", @"contentInfo", @"referenceInfo", @"coverInfo", @"targetComment", @"replyTargetInfo",
        @"rootComment", @"comments", @"subComments", @"items", @"messages", @"rawJSONDictionary", @"contentDictionary", @"updateInfo",
        @"user_info", @"content_info", @"reference_info", @"cover_info", @"note", @"comment", @"author", @"payload", @"data"];
    for (NSString *key in identities) {
        id entry = fields[key];
        id value = [entry isKindOfClass:NSDictionary.class] ? entry[@"value"] : entry;
        if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class]) kept[key] = @{ @"value":value };
    }
    for (NSString *key in relations) {
        id entry = fields[key];
        id value = [entry isKindOfClass:NSDictionary.class] && entry[@"value"] ? entry[@"value"] : entry;
        if ([value isKindOfClass:NSDictionary.class]) kept[key] = @{ @"value":XCAProbeCompactSnapshot(value, depth + 1) };
    }
    if (kept.count) compact[@"fields"] = kept;
    for (NSString *key in @[@"samples", @"nativeValues"]) {
        NSArray *values = [snapshot[key] isKindOfClass:NSArray.class] ? snapshot[key] : nil;
        NSMutableArray *samples = [NSMutableArray array];
        for (id value in values) {
            if (samples.count >= 3) break;
            if ([value isKindOfClass:NSDictionary.class]) [samples addObject:XCAProbeCompactSnapshot(value, depth + 1)];
        }
        if (samples.count) compact[key] = samples;
    }
    return compact;
}

NSDictionary *XCAProbeObject(id object, NSString *role) {
    NSDictionary *result = XCAProbeBuild(object, role ?: @"", 0);
    if (XCAProbeJSONSizeOK(result)) return result;

    /* A list response can exceed the budget from repeated getter diagnostics.
     * Compact before dropping child samples so comment/user/parent identities
     * survive as ordinary probe fields for the same downstream parser. */
    NSMutableDictionary *compact = [XCAProbeCompactSnapshot(result, 0) mutableCopy];
    compact[@"truncated"] = @YES;
    if (XCAProbeJSONSizeOK(compact)) return compact;

    /* The allow-list is already small, but a class can expose unexpectedly
     * long type encodings. Preserve field presence/signature diagnostics while
     * dropping values and nested snapshots if the hard JSON budget is hit. */
    NSMutableDictionary *bounded = [NSMutableDictionary dictionaryWithDictionary:@{
        @"supported":result[@"supported"] ?: @NO,
        @"role":result[@"role"] ?: @"",
        @"class":result[@"class"] ?: @"",
        @"truncated":@YES
    }];
    NSDictionary *fields = [result[@"fields"] isKindOfClass:NSDictionary.class] ? result[@"fields"] : nil;
    NSMutableDictionary *minimal = [NSMutableDictionary dictionary];
    [fields enumerateKeysAndObjectsUsingBlock:^(id key, NSDictionary *entry, BOOL *stop) {
        if (minimal.count >= 32) { *stop = YES; return; }
        if ([entry isKindOfClass:NSString.class] || [entry isKindOfClass:NSNumber.class]) {
            minimal[key] = entry;
            return;
        }
        if (![entry isKindOfClass:NSDictionary.class]) return;
        NSMutableDictionary *trimmed = [NSMutableDictionary dictionary];
        for (NSString *diagnostic in @[@"exists", @"signatureOK", @"returnedNil", @"read", @"encoding", @"error"]) {
            if (entry[diagnostic]) trimmed[diagnostic] = entry[diagnostic];
        }
        id value = entry[@"value"];
        if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class]) trimmed[@"value"] = value;
        else if ([value isKindOfClass:NSDictionary.class]) {
            NSMutableDictionary *nested = [NSMutableDictionary dictionary];
            nested[@"class"] = value[@"class"] ?: @"";
            NSDictionary *nestedFields = value[@"fields"];
            NSMutableDictionary *identities = [NSMutableDictionary dictionary];
            for (NSString *identity in @[@"commentID", @"noteID", @"userid", @"userId", @"userID", @"ownerUserID", @"followed", @"isFollowed", @"followStatus",
                @"id", @"comment_id", @"commentId", @"note_id", @"noteId", @"user_id", @"author_id", @"authorId", @"local_user_id",
                @"chatsetID", @"localChatsetID", @"bizID", @"lastMessageSenderID", @"unreadCount", @"lastActivatedAt", @"type", @"timestamp", @"updateType"]) {
                id candidate = nestedFields[identity];
                if ([candidate isKindOfClass:NSDictionary.class] && candidate[@"value"]) identities[identity] = candidate[@"value"];
                else if ([candidate isKindOfClass:NSString.class] || [candidate isKindOfClass:NSNumber.class]) identities[identity] = candidate;
            }
            nested[@"identityAndState"] = identities;
            NSDictionary *relatedUser = nestedFields[@"user"];
            NSDictionary *relatedUserValue = [relatedUser isKindOfClass:NSDictionary.class] ? relatedUser[@"value"] : nil;
            NSDictionary *relatedUserFields = [relatedUserValue isKindOfClass:NSDictionary.class] ? relatedUserValue[@"fields"] : nil;
            if ([relatedUserFields isKindOfClass:NSDictionary.class]) {
                NSMutableDictionary *userIdentity = [NSMutableDictionary dictionary];
                for (NSString *identity in @[@"userid", @"userId", @"followed", @"isFollowed", @"followStatus"]) {
                    NSDictionary *candidate = relatedUserFields[identity];
                    if ([candidate isKindOfClass:NSDictionary.class] && candidate[@"value"]) userIdentity[identity] = candidate[@"value"];
                }
                if (userIdentity.count) nested[@"relatedUser"] = userIdentity;
            }
            trimmed[@"value"] = nested;
        }
        minimal[key] = [trimmed copy];
    }];
    bounded[@"fields"] = [minimal copy];
    NSArray *nativeValues = result[@"nativeValues"];
    if ([nativeValues isKindOfClass:NSArray.class]) {
        NSMutableArray *identities = [NSMutableArray array];
        for (NSDictionary *snapshot in nativeValues) {
            if (![snapshot isKindOfClass:NSDictionary.class]) continue;
            NSDictionary *nativeFields = snapshot[@"fields"];
            NSMutableDictionary *nativeIdentity = [NSMutableDictionary dictionary];
            for (NSString *key in @[@"uuid", @"message_id", @"local_message_id", @"receiver_id", @"sender_id", @"chat_id", @"sendStatus", @"extraStatus"]) {
                NSDictionary *entry = nativeFields[key];
                if ([entry isKindOfClass:NSDictionary.class] && entry[@"value"]) nativeIdentity[key] = entry[@"value"];
            }
            [identities addObject:@{ @"class":snapshot[@"class"] ?: @"", @"identityAndState":nativeIdentity }];
        }
        if (identities.count) bounded[@"nativeValues"] = [identities copy];
    }
    NSArray *samples = result[@"samples"];
    if ([samples isKindOfClass:NSArray.class]) {
        NSMutableArray *minimalSamples = [NSMutableArray array];
        for (NSDictionary *sample in samples) {
            if (![sample isKindOfClass:NSDictionary.class]) continue;
            NSDictionary *sampleFields = sample[@"fields"];
            NSMutableDictionary *identity = [NSMutableDictionary dictionary];
            for (NSString *key in @[@"uuid", @"message_id", @"local_message_id", @"sendStatus", @"extraStatus", @"commentID", @"noteID", @"userid", @"userId", @"userID"]) {
                NSDictionary *entry = sampleFields[key];
                if ([entry isKindOfClass:NSDictionary.class] && entry[@"value"]) identity[key] = entry[@"value"];
            }
            [minimalSamples addObject:@{ @"class":sample[@"class"] ?: @"", @"identityAndState":identity }];
        }
        if (minimalSamples.count) bounded[@"samples"] = minimalSamples;
        if (result[@"count"]) bounded[@"count"] = result[@"count"];
        if (result[@"omittedCount"]) bounded[@"omittedCount"] = result[@"omittedCount"];
    }
    if (XCAProbeJSONSizeOK(bounded)) return [bounded copy];
    /* Last-resort hard bound even for unexpected runtime class names. */
    return @{ @"supported":result[@"supported"] ?: @NO, @"truncated":@YES, @"reason":@"snapshot_size_limit" };
}

#undef F
#undef FO
