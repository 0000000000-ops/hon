#import "XCAClassificationV11.h"
#import "XCAInteractionPolicyV12.h"

#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>

/* This translation unit only calls selectors whose arm64 ABI is checked at
 * runtime. Swift's private model classes are intentionally not declared. */
static const char *XCAObjABI = "@16@0:8";
static const char *XCAIntABI = "q16@0:8";
static BOOL XCAHasABI(id object, SEL selector, const char *encoding) {
    if (!object || ![object respondsToSelector:selector]) return NO;
    Method method = class_getInstanceMethod([object class], selector);
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && encoding && strcmp(actual, encoding) == 0;
}

static id XCAObj(id object, SEL selector) {
    if (!XCAHasABI(object, selector, XCAObjABI)) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

static BOOL XCAInt(id object, SEL selector, int64_t *value) {
    if (!XCAHasABI(object, selector, XCAIntABI)) return NO;
    if (value) *value = ((int64_t (*)(id, SEL))objc_msgSend)(object, selector);
    return YES;
}

static NSString *XCAString(id value, NSUInteger limit) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSString *s = [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!s.length) return @"";
    return s.length > limit ? [s substringToIndex:limit] : s;
}

static NSString *XCAIdentity(id value, NSUInteger limit) {
    if (![value isKindOfClass:NSString.class] || ![(NSString *)value length] || [(NSString *)value length] > limit) return @"";
    NSString *s = value;
    if ([s rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) return @"";
    return s;
}

static NSString *XCANormalizeLabel(NSString *label) {
    if (!label.length) return @"";
    NSMutableString *s = [label mutableCopy];
    [s replaceOccurrencesOfString:@"\u00a0" withString:@"" options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"\u3000" withString:@"" options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"\n" withString:@"" options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"\r" withString:@"" options:0 range:NSMakeRange(0, s.length)];
    return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSDictionary *XCAEmptyResult(NSString *reason, NSString *label) {
    return @{ @"classification": @"unknown", @"eligible": @NO,
              @"reason": reason ?: @"unknown", @"semanticLabel": label ?: @"",
              @"nativeSemanticLabel": label ?: @"",
              @"ownershipVerified": @NO, @"identityComplete": @NO };
}

static NSDictionary *XCAClassifyInteraction(id raw, id cellModel, NSString *accountID) {
    /* Some cell models carry the raw interaction behind an explicit raw
     * getter. Do not use KVC or Swift ivar offsets. */
    id model = raw;
    if (!model && cellModel) model = XCAObj(cellModel, @selector(raw));
    if (!model) return XCAEmptyResult(@"raw_model_unavailable", @"");
    Class nativeModel = NSClassFromString(@"_TtC12XYMessageKit20InteractMessageModel");
    if (!nativeModel) nativeModel = NSClassFromString(@"XYMessageKit.InteractMessageModel");
    if (!nativeModel || ![model isKindOfClass:nativeModel]) {
        return XCAEmptyResult(@"unapproved_interaction_model", @"");
    }
    if (cellModel && XCAHasABI(cellModel, @selector(raw), XCAObjABI) &&
        XCAObj(cellModel, @selector(raw)) != model) {
        return XCAEmptyResult(@"cell_raw_model_mismatch", @"");
    }

    id userInfo = XCAObj(model, @selector(userInfo));
    id contentInfo = XCAObj(model, @selector(contentInfo));
    id coverInfo = XCAObj(model, @selector(coverInfo));
    if (!userInfo || !contentInfo || !coverInfo) {
        return XCAEmptyResult(@"required_identity_container_missing", @"");
    }

    NSString *userID = XCAIdentity(XCAObj(userInfo, @selector(userId)), 128);
    NSString *commentID = XCAIdentity(XCAObj(contentInfo, @selector(id)), 192);
    NSString *noteID = XCAIdentity(XCAObj(coverInfo, @selector(id)), 192);
    if (!userID.length || !commentID.length || !noteID.length) {
        NSMutableDictionary *result = [XCAEmptyResult(@"required_identity_missing", @"") mutableCopy];
        result[@"userID"] = userID ?: @"";
        result[@"commentID"] = commentID ?: @"";
        result[@"noteID"] = noteID ?: @"";
        return result;
    }

    id descInfo = XCAObj(model, @selector(descInfo));
    NSString *label = XCANormalizeLabel(XCAString(XCAObj(descInfo, @selector(content)), 512));
    NSString *labelSource = label.length ? @"InteractMessageModel.descInfo.content" : @"unavailable";
    NSString *renderedLabel = @"";
    if (cellModel) {
        id attributed = XCAObj(cellModel, @selector(descAttribuedText));
        if ([attributed isKindOfClass:NSAttributedString.class]) {
            renderedLabel = XCANormalizeLabel([(NSAttributedString *)attributed string]);
            if (!label.length && renderedLabel.length) {
                label = renderedLabel;
                labelSource = @"InteractMessageCellModel.descAttribuedText";
            }
        }
    }

    BOOL referenceGetterValid = XCAHasABI(model, @selector(referenceInfo), XCAObjABI);
    id reference = XCAObj(model, @selector(referenceInfo));
    id renderedReference = XCAObj(cellModel, @selector(referenceAttribuedText));
    BOOL renderedReferencePresent = [renderedReference isKindOfClass:NSAttributedString.class] && [(NSAttributedString *)renderedReference length] > 0;
    NSString *referenceID = XCAIdentity(XCAObj(reference, @selector(id)), 192);
    NSString *commentText = XCAString(XCAObj(contentInfo, @selector(content)), 4096);
    NSString *nickname = XCAString(XCAObj(userInfo, @selector(nickname)), 256);
    int64_t timestamp = 0;
    BOOL timestampAvailable = XCAInt(model, @selector(timestamp), &timestamp);
    int64_t modelType = 0;
    BOOL typeAvailable = XCAInt(model, @selector(type), &modelType);
    NSString *notificationID = XCAString(XCAObj(model, @selector(id)), 192);

    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:@{
        @"classification": @"unknown", @"eligible": @NO,
        @"reason": @"semantic_label_unavailable", @"semanticLabel": label ?: @"",
        @"nativeSemanticLabel": label ?: @"", @"semanticLabelSource": labelSource,
        @"renderedSemanticLabel": renderedLabel,
        @"userID": userID, @"commentID": commentID, @"noteID": noteID,
        @"commentText": commentText ?: @"", @"nickname": nickname ?: @"",
        @"referencePresent": @(reference != nil), @"nativeReferencePresent": @(reference != nil),
        @"renderedReferencePresent": @(renderedReferencePresent),
        @"referenceGetterValid": @(referenceGetterValid), @"referenceID": referenceID ?: @"",
        @"ownershipVerified": @NO, @"firstLevelVerified": @NO,
        @"classificationProven": @NO, @"identityComplete": @YES,
        @"accountID": accountID ?: @"",
        @"timestamp": @(timestamp > 1000000000000LL ? timestamp / 1000.0 : timestamp),
        @"timestampAvailable": @(timestampAvailable && timestamp > 0),
        @"modelType": @(modelType), @"modelTypeAvailable": @(typeAvailable),
        @"notificationID": notificationID ?: @""
    }];

    if (!accountID.length) {
        result[@"reason"] = @"current_account_unavailable";
        return result;
    }
    if ([userID isEqualToString:accountID]) {
        result[@"classification"] = @"excluded";
        result[@"reason"] = @"current_account_is_commenter";
        return result;
    }
    if (reference || renderedReferencePresent) {
        result[@"classification"] = @"excluded";
        result[@"reason"] = reference ? @"reference_info_present_secondary_or_reply" : @"rendered_parent_reference_present";
        return result;
    }
    if (!referenceGetterValid) {
        result[@"reason"] = @"reference_getter_unavailable_or_abi_mismatch";
        return result;
    }
    if (renderedLabel.length && ![renderedLabel isEqualToString:label]) {
        result[@"reason"] = @"native_and_rendered_semantic_label_conflict";
        return result;
    }
    if (!timestampAvailable || timestamp <= 0) {
        result[@"reason"] = @"valid_comment_timestamp_unavailable";
        return result;
    }
    if (!label.length) return result;
    /* The phrase is the rendered native semantic label.  Enum 166/168 is
     * deliberately ignored: logs show the same enum on root and secondary
     * rows. Unknown wording remains blocked until observed and calibrated. */
    XCAInteractionSemantic semantic = XCAInteractionLabel(label.UTF8String);
    BOOL direct = semantic == XCAInteractionOwnComment;
    BOOL reply = semantic == XCAInteractionReply;
    if (reply) {
        result[@"classification"] = @"excluded";
        result[@"reason"] = @"semantic_reply_label";
    } else if (direct) {
        result[@"classification"] = @"eligible";
        result[@"eligible"] = @YES;
        result[@"reason"] = @"direct_comment_label_without_reference";
        result[@"ownershipVerified"] = @YES;
        result[@"firstLevelVerified"] = @YES;
        result[@"classificationProven"] = @YES;
        result[@"ownershipSource"] = @"native_semantic_own_note_label";
        result[@"authorID"] = accountID;
    } else {
        result[@"reason"] = @"semantic_label_not_calibrated";
    }
    return result;
}

NSDictionary *XCAClassifyInteractionV11(id raw, id cellModel, NSString *accountID) {
    @try { return XCAClassifyInteraction(raw, cellModel, accountID); }
    @catch (NSException *exception) {
        return XCAEmptyResult([@"native_getter_exception:" stringByAppendingString:exception.name ?: @"unknown"], @"");
    }
}

id XCAMapInteractionCommentV11(id raw) {
    SEL selector = @selector(mapContentToPHNoteComment);
    if (!XCAHasABI(raw, selector, XCAObjABI)) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(raw, selector); }
    @catch (__unused NSException *exception) { return nil; }
}
