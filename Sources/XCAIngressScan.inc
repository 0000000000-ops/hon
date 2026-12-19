/* Traverse received data only. Every identity comes from one object at an
 * explicit path; identities from unrelated array entries are never combined. */
static NSString *XCAScanID(NSDictionary *dict, NSArray<NSString *> *aliases) {
    for (NSString *key in aliases) {
        NSString *value = XCAString(dict[key], 192);
        if (value.length) return value;
    }
    return nil;
}
static BOOL XCAScanSensitiveV20(NSString *key) {
    NSString *lower = key.lowercaseString;
    if ([@[@"author",@"authorid",@"author_id",@"noteauthorid",@"note_author_id"] containsObject:lower]) return NO;
    for (NSString *part in @[@"auth",@"token",@"cookie",@"phone",@"mobile",@"password",@"secret",@"device",@"session",@"credential",@"signature",@"apikey",@"api_key"]) {
        if ([lower containsString:part]) return YES;
    }
    return NO;
}
static void XCAScanIngressNode(id object, NSString *source, NSString *path,
                               NSTimeInterval at, NSUInteger depth, NSUInteger *budget, BOOL diagnosticOnly) {
    if (!object || depth > 6 || !*budget || !XCAActive(gRuntime)) return;
    (*budget)--;
    if ([object isKindOfClass:NSString.class] && gRuntime.backendArrivalAnalysisEnabled) {
        if ([object lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 256 * 1024) {
            NSData *data = [object dataUsingEncoding:NSUTF8StringEncoding];
            id decoded = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
            if (decoded) XCAScanIngressNode(decoded, source, [path stringByAppendingString:@"/json"], at, depth + 1, budget, diagnosticOnly);
        }
        return;
    }
    if ([object isKindOfClass:NSData.class]) {
        NSData *data = object;
        if (data.length && data.length <= 256 * 1024) {
            id decoded = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
            if (decoded) XCAScanIngressNode(decoded, source, [path stringByAppendingString:@"/json"], at, depth + 1, budget, diagnosticOnly);
        }
        return;
    }
    if ([object isKindOfClass:NSArray.class]) {
        NSArray *array = object;
        for (NSUInteger i = 0; i < MIN(array.count, 32U) && *budget; i++)
            XCAScanIngressNode(array[i], source, [path stringByAppendingFormat:@"/%lu", (unsigned long)i], at, depth + 1, budget, diagnosticOnly);
        return;
    }
    if (![object isKindOfClass:NSDictionary.class]) {
        if (gRuntime.backendArrivalAnalysisEnabled)
            [XCAArrivalIdentityV20.sharedAnalysis observeNativeObject:object source:source path:path capturedAt:at
                pageContaminated:gRuntime.backendEvidenceContaminated || diagnosticOnly];
        NSDictionary *snapshot = XCASnapshot(object, @"ingress");
        XCAProbeEvent(object, @"ingress", source);
        if ([snapshot[@"role"] isEqualToString:@"interaction"]) {
            if (!diagnosticOnly) XCACollectIngressIdentity(object, source, 0, at);
            id raw = XCAObj0(object, @"rawJSONDictionary");
            if ([raw isKindOfClass:NSDictionary.class])
                XCAScanIngressNode(raw, source, [path stringByAppendingString:@"/rawJSONDictionary"], at, depth + 1, budget, diagnosticOnly);
        }
        // Unknown transport objects may contain decoded dictionaries. Read
        // only existing object backing ivars; do not execute unknown getters.
        NSArray *children = @[@"data", @"payload", @"body", @"message", @"messages", @"items", @"list",
            @"info", @"updateInfo", @"customData", @"custom_data", @"dictionary", @"rawJSONDictionary",
            @"contentDictionary", @"userInfo", @"contentInfo", @"coverInfo", @"note", @"comment"];
        Class cls = object_getClass(object);
        NSMutableArray *found = [NSMutableArray array];
        for (NSString *name in children) {
            objc_property_t property = class_getProperty(cls, name.UTF8String);
            char *type = property ? property_copyAttributeValue(property, "T") : NULL;
            char *backing = property ? property_copyAttributeValue(property, "V") : NULL;
            if (!type || type[0] != '@' || !backing) { free(type); free(backing); continue; }
            Ivar ivar = class_getInstanceVariable(cls, backing);
            const char *encoding = ivar ? ivar_getTypeEncoding(ivar) : NULL;
            ptrdiff_t offset = ivar ? ivar_getOffset(ivar) : -1;
            free(type); free(backing);
            if (!encoding || encoding[0] != '@' || offset < 0 ||
                (NSUInteger)offset + sizeof(id) > class_getInstanceSize(cls)) continue;
            id child;
            @try { child = object_getIvar(object, ivar); }
            @catch (__unused NSException *exception) { continue; }
            if (!child || child == object) continue;
            [found addObject:@{ @"field":name, @"class":NSStringFromClass([child class]) ?: @"unknown" }];
            XCAScanIngressNode(child, source, [path stringByAppendingFormat:@"/%@",name], at, depth + 1, budget, diagnosticOnly);
            if (!*budget) break;
        }
        NSString *shapeKey = [NSString stringWithFormat:@"nativeShape/%@/%@/%@",source,path,found];
        if (found.count && ![gRuntime.probeKeys containsObject:shapeKey] && gRuntime.probeKeys.count < 1024) {
            [gRuntime.probeKeys addObject:shapeKey];
            XCAEvent(gRuntime, @"ingress_payload_shape", @{ @"eventSource":source, @"payloadPath":path,
                @"class":NSStringFromClass(cls) ?: @"unknown", @"objectFields":found, @"readMode":@"object_backing_ivars_only" });
        }
        return;
    }
    NSDictionary *dict = object;
    if (gRuntime.backendArrivalAnalysisEnabled)
        [XCAArrivalIdentityV20.sharedAnalysis observeDictionary:dict source:source path:path capturedAt:at
            pageContaminated:gRuntime.backendEvidenceContaminated || diagnosticOnly];
    NSString *comment = XCAScanID(dict, @[@"comment_id", @"commentId", @"commentID"]);
    NSString *note = XCAScanID(dict, @[@"note_id", @"noteId", @"noteID"]);
    NSString *user = XCAScanID(dict, @[@"user_id", @"userId", @"userID", @"comment_user_id"]);
    NSString *mapping = @"explicit_same_dictionary";
    id userInfo = dict[@"user_info"] ?: dict[@"userInfo"];
    id contentInfo = dict[@"content_info"] ?: dict[@"contentInfo"];
    id coverInfo = dict[@"cover_info"] ?: dict[@"coverInfo"];
    if ([userInfo isKindOfClass:NSDictionary.class] && [contentInfo isKindOfClass:NSDictionary.class] &&
        [coverInfo isKindOfClass:NSDictionary.class]) {
        // Matches the observed native interaction structure, still a candidate
        // until the model's message type and own-note author are verified.
        user = XCAScanID(userInfo, @[@"user_id", @"userId", @"id"]);
        comment = XCAScanID(contentInfo, @[@"comment_id", @"commentId", @"id"]);
        note = XCAScanID(coverInfo, @[@"note_id", @"noteId", @"id"]);
        mapping = @"interaction_user_content_cover_fields";
    }
    if (comment.length || note.length || user.length) {
        NSString *key = [NSString stringWithFormat:@"%@/%@/%@/%@/%@", source,path,comment ?: @"",note ?: @"",user ?: @""];
        if (![gRuntime.ingressIdentityKeys containsObject:key]) {
            if (gRuntime.ingressIdentityKeys.count < 1024) [gRuntime.ingressIdentityKeys addObject:key];
            NSString *owner = XCAScanID(dict, @[@"note_author_id", @"noteAuthorId", @"author_id", @"authorId"]);
            NSString *cachedOwner = note.length ? gRuntime.noteOwners[note] : nil;
            BOOL own = cachedOwner.length && [cachedOwner isEqualToString:gRuntime.runAccountID] &&
                ![gRuntime.conflictedNoteIDs containsObject:note];
            BOOL complete = comment.length && note.length && user.length;
            id timestamp = dict[@"timestamp"] ?: dict[@"timeStamp"] ?: dict[@"time"];
            NSTimeInterval stamp = [timestamp isKindOfClass:NSNumber.class] ? XCATimeSeconds([timestamp doubleValue]) : 0;
            XCAEvent(gRuntime, @"ingress_identity_observed", @{ @"eventSource":source, @"payloadPath":path,
                @"commentID":comment ?: @"", @"noteID":note ?: @"", @"userID":user ?: @"",
                @"completeIdentity":@(complete), @"identityCandidate":@YES, @"identitySource":mapping,
                @"collectionOrigin":@"native_received_payload", @"arrivedAt":@(at), @"timestamp":@(stamp),
                @"authorID":cachedOwner ?: @"", @"authorCandidateID":owner ?: @"",
                @"ownershipVerified":@(complete && own && !diagnosticOnly && !gRuntime.backendEvidenceContaminated &&
                    ![user isEqualToString:gRuntime.runAccountID]),
                @"pageContaminated":@(gRuntime.backendEvidenceContaminated || diagnosticOnly),
                @"pageIndependentIdentityProven":@NO,
                @"ownershipSource":own ? @"previously_observed_note_model" : @"unavailable" });
        }
    }
    NSArray *children = @[@"data", @"result", @"payload", @"body", @"message", @"messages", @"items", @"list",
        @"records", @"interactions", @"interaction", @"comment", @"comments", @"notification", @"notifications",
        @"user_info", @"userInfo", @"content_info", @"contentInfo", @"cover_info", @"coverInfo", @"custom_data", @"customData",
        @"note", @"note_info", @"noteInfo", @"extra", @"extra_info", @"extraInfo"];
    NSMutableArray *structure = [NSMutableArray array];
    for (NSString *key in children) {
        id child = dict[key];
        if (!child) continue;
        [structure addObject:@{ @"key":key, @"class":NSStringFromClass([child class]) ?: @"unknown",
            @"count":[child isKindOfClass:NSArray.class] || [child isKindOfClass:NSDictionary.class] ? @([child count]) : @0 }];
        if ([child isKindOfClass:NSString.class] && [child length] <= 256 * 1024 &&
            [@[@"data", @"payload", @"body", @"custom_data", @"customData"] containsObject:key]) {
            NSData *data = [child dataUsingEncoding:NSUTF8StringEncoding];
            child = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] ?: child;
        }
        XCAScanIngressNode(child, source, [path stringByAppendingFormat:@"/%@", key], at, depth + 1, budget, diagnosticOnly);
    }
    if (gRuntime.backendArrivalAnalysisEnabled) {
        NSMutableArray *additionalKeys = [NSMutableArray array];
        for (id key in dict) {
            if ([key isKindOfClass:NSString.class] && [key length] <= 128 && ![children containsObject:key] &&
                !XCAScanSensitiveV20(key)) [additionalKeys addObject:key];
        }
        [additionalKeys sortUsingSelector:@selector(compare:)];
        for (NSString *key in [additionalKeys subarrayWithRange:NSMakeRange(0, MIN(additionalKeys.count, 32U))]) {
            if (!*budget) break;
            id child = dict[key];
            if ([child isKindOfClass:NSDictionary.class] || [child isKindOfClass:NSArray.class] ||
                [child isKindOfClass:NSString.class] || [child isKindOfClass:NSData.class])
                XCAScanIngressNode(child, source, [path stringByAppendingFormat:@"/%@",key], at, depth + 1, budget, diagnosticOnly);
        }
    }
    NSString *shapeKey = [NSString stringWithFormat:@"shape/%@/%@/%@",source,path,structure];
    if (structure.count && ![gRuntime.probeKeys containsObject:shapeKey] && gRuntime.probeKeys.count < 1024) {
        [gRuntime.probeKeys addObject:shapeKey];
        XCAEvent(gRuntime, @"ingress_payload_shape", @{ @"eventSource":source, @"payloadPath":path,
            @"dictionaryCount":@(dict.count), @"approvedChildren":structure, @"capturedAt":@(at) });
    }
}
static void XCAScanIngressTreeWithPageContextV23(id object, NSString *source, NSTimeInterval at, BOOL diagnosticOnly) {
    if (gRuntime.lightweightIntakeEnabled) return;
    NSUInteger budget = 192;
    XCAScanIngressNode(object, source, @"$", at, 0, &budget, diagnosticOnly);
    if (!budget) XCAEvent(gRuntime, @"ingress_scan_limited", @{ @"eventSource":source, @"nodeBudget":@192 });
}
static void XCAScanIngressTree(id object, NSString *source, NSTimeInterval at) {
    XCAScanIngressTreeWithPageContextV23(object, source, at, NO);
}
