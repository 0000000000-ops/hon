#import "XCAProductionMentionsV36.h"
#import "XCAMentionsResponseV33.h"
#import <math.h>

static NSDictionary *P36Dictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}

static NSDictionary *P36Extra(id value) {
    if ([value isKindOfClass:NSDictionary.class]) return value;
    if (![value isKindOfClass:NSString.class] || [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 16384) return @{};
    NSData *data = [value dataUsingEncoding:NSUTF8StringEncoding];
    return P36Dictionary(data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil);
}

static NSString *P36ID(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 192) return @"";
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-:."].invertedSet;
    return [value rangeOfCharacterFromSet:bad].location == NSNotFound ? value : @"";
}

NSArray<NSDictionary *> *XCAProductionMentionsV36(id payload, NSString *accountID, NSError **error) {
    NSArray *messages = XCAMentionsMessagesV33(payload);
    if (!messages || messages.count > 128 || !P36ID(accountID).length) {
        if (error) *error = [NSError errorWithDomain:@"XCAProductionMentionsV36" code:1
            userInfo:@{NSLocalizedDescriptionKey:@"mentions_payload_invalid"}];
        return nil;
    }
    NSMutableArray *rows = [NSMutableArray arrayWithCapacity:messages.count];
    for (id value in messages) {
        NSDictionary *raw = P36Dictionary(value);
        NSString *interaction = P36ID(raw[@"id"]);
        if (!interaction.length) {
            if (error) *error = [NSError errorWithDomain:@"XCAProductionMentionsV36" code:2
                userInfo:@{NSLocalizedDescriptionKey:@"mentions_row_identity_invalid"}];
            return nil;
        }
        NSDictionary *content = P36Dictionary(raw[@"main_content_info"]);
        NSDictionary *background = P36Dictionary(raw[@"background_info"]);
        NSDictionary *user = P36Dictionary(raw[@"user_info"]);
        NSDictionary *extra = P36Extra(raw[@"extra_info"]);
        NSDictionary *reference = P36Dictionary(raw[@"reference_info"]);
        NSString *comment = P36ID(content[@"biz_id"]), *note = P36ID(background[@"biz_id"]);
        NSString *author = P36ID(user[@"user_id"]), *owner = P36ID(extra[@"noteUserId"]);
        NSString *extraNote = P36ID(extra[@"noteId"]);
        BOOL referencePresent = raw[@"reference_info"] && raw[@"reference_info"] != NSNull.null;
        BOOL conflict = extraNote.length && note.length && ![extraNote isEqual:note];
        BOOL selfComment = [author isEqual:accountID];
        BOOL complete = comment.length && note.length && author.length;
        BOOL ownerOwn = owner.length && [owner isEqual:accountID];
        double type = XCAM27FiniteNumber(raw[@"type"]) ? [raw[@"type"] doubleValue] : 0;
        double time = XCAM27FiniteNumber(raw[@"timestamp"]) ? [raw[@"timestamp"] doubleValue] : 0;
        if (time >= 1000000000000.0) time /= 1000.0;
        if (!isfinite(time) || time < 946684800.0 || time > 4102444800.0) time = 0;
        BOOL ownRoot = complete && ownerOwn && !referencePresent && type == 166 && !selfComment && !conflict;
        NSString *classification = ownRoot ? @"own_note_root_structural_candidate" :
            (ownerOwn && referencePresent ? @"own_note_reference_present_excluded" :
                (owner.length && !ownerOwn ? @"other_owner_note_candidate" : @"structure_excluded"));
        [rows addObject:@{ @"accountID":accountID, @"interactionID":interaction,
            @"commentID":comment, @"noteID":note, @"userID":author,
            @"ownerID":owner, @"extraNoteID":extraNote, @"parentCommentIDCandidate":P36ID(reference[@"biz_id"]),
            @"timestampSecondsCandidate":@(time), @"type":@(type), @"identityComplete":@(complete),
            @"ownerKnown":@(owner.length > 0), @"ownerMatchedCurrentAccount":@(ownerOwn),
            @"referencePresent":@(referencePresent), @"referenceFieldPresenceVerified":@YES,
            @"referenceRelationState":@(referencePresent ? 1 : 0), @"selfComment":@(selfComment),
            @"noteIdentityConflict":@(conflict), @"titleCategoryContradiction":@NO,
            @"ownRootStructuralCandidate":@(ownRoot), @"pageIndependentIdentityObserved":@YES,
            @"diagnosticOnly":@NO, @"classification":classification }];
    }
    return rows.copy;
}
