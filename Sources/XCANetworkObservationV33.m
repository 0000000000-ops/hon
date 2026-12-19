#import "XCANetworkObservationV33.h"
#import "XCAPayloadV9.h"
#import "XCARuntime.h"
#import "XCAStore.h"
#import "XCAVersion.h"
#import "XCAMentionsResponseV33.h"
#import "XCACommentPaginationV33.h"
#import "XCAMessageHistoryPolicyV33.h"
#import "XCALightIntakePolicyV33.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>
#import <math.h>
#import <execinfo.h>
#import <dlfcn.h>
#import <stdint.h>

static const NSUInteger NWBodyLimit = 256 * 1024;
static const NSUInteger NWTaskLimit = 256;
static const NSUInteger NWObservationLimit = 128;
static const NSUInteger NWCatalogLimit = 192;
static const NSUInteger NWMentionsRowLimit = 128;
static const NSUInteger NWCallstackLimit = 8;
static NSString *const NWServerSecretPattern = @"(?i)(?:authorization|auth(?:[_-]?token)?|(?:access|refresh|id|xsec)?[_-]?token|cookie|set-cookie|session(?:[_-]?id)?|password|passwd|secret|signature|sign|x-s(?:-common)?|x-mini-s1|shield|(?:api|device)[_-]?(?:key|id))\\s*[\"']?\\s*[:=]\\s*(?:bearer\\s+)?(?:\"[^\"\\r\\n]*(?:\"|$)|'[^'\\r\\n]*(?:'|$)|[^\\s,;]+)";
static NSMutableDictionary *NWOriginals;
static NSMutableDictionary *NWCoverage;
static char NWTaskContextKey;
static __thread NSUInteger NWForwardDepth;
static __thread Class NWForwardClasses[32];
static __thread SEL NWForwardSelectors[32];
static __thread const void *NWForwardObjects[32];
static NSDictionary *NWPageContextProjection(NSURLRequest *request);
static NSDictionary *NWHistoryRequestParameters(NSURLRequest *request);
static BOOL NWMessageHistoryRoute(NSDictionary *route);

static BOOL NWPublicInteger(id value, double minimum, double maximum) {
    return [value isKindOfClass:NSNumber.class] && XCAPaginationIntegerV33([value doubleValue],
        CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID(), minimum, maximum);
}

static NSString *NWText(id value, NSUInteger max) {
    return [value isKindOfClass:NSString.class] && [value length] <= max ? value : @"";
}
static NSString *NWID(id value) {
    NSString *s = NWText(value, 192);
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-:."].invertedSet;
    return s.length && [s rangeOfCharacterFromSet:bad].location == NSNotFound ? s : @"";
}
static NSString *NWCursorID(id value) {
    NSString *text = [value isKindOfClass:NSNumber.class] ? [value stringValue] : NWID(value);
    if (!text.length || text.length > 32) return @"";
    NSCharacterSet *digits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet;
    if ([text rangeOfCharacterFromSet:digits].location == NSNotFound) return text;
    NSCharacterSet *hex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
    return text.length == 24 && [text rangeOfCharacterFromSet:hex].location == NSNotFound ? text.lowercaseString : @"";
}
static BOOL NWProcess(void) {
    return [NSBundle.mainBundle.bundleIdentifier.lowercaseString isEqual:@"com.xingin.discover"] &&
        ![NSBundle.mainBundle.bundlePath.pathExtension.lowercaseString isEqual:@"appex"];
}
static id NWObject(id object, NSString *name) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    if (!actual || strcmp(actual, "@16@0:8")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}
static NSString *NWAccount(void) {
    id manager = NWObject((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    id user = NWObject(manager, @"user");
    NSString *account = NWID(NWObject(user, @"userId"));
    return account.length ? account : NWID(NWObject(user, @"userid"));
}
static NSString *NWKey(Class cls, SEL selector) { return [NSString stringWithFormat:@"%@/%@", NSStringFromClass(cls), NSStringFromSelector(selector)]; }
static IMP NWBeginForward(id object, SEL selector) {
    Class after = Nil;
    for (NSUInteger i = NWForwardDepth; i > 0; i--)
        if (NWForwardSelectors[i - 1] == selector && NWForwardObjects[i - 1] == (__bridge const void *)object) { after = NWForwardClasses[i - 1]; break; }
    @synchronized (NWOriginals) {
        for (Class cls = after ? class_getSuperclass(after) : object_getClass(object); cls; cls = class_getSuperclass(cls)) {
            NSValue *original = NWOriginals[NWKey(cls, selector)];
            if (!original) continue;
            if (NWForwardDepth < 32) {
                NWForwardClasses[NWForwardDepth] = cls; NWForwardSelectors[NWForwardDepth] = selector;
                NWForwardObjects[NWForwardDepth] = (__bridge const void *)object; NWForwardDepth++;
            }
            return original.pointerValue;
        }
    }
    return NULL;
}
static void NWEndForward(void) { if (NWForwardDepth) NWForwardDepth--; }
static BOOL NWCreationNested(id object) {
    for (NSUInteger i = 0; i < NWForwardDepth; i++)
        if (NWForwardObjects[i] == (__bridge const void *)object &&
            [NSStringFromSelector(NWForwardSelectors[i]) hasPrefix:@"dataTaskWith"]) return YES;
    return NO;
}
static BOOL NWOwnsSelector(Class cls, SEL selector) {
    unsigned count = 0; Method *methods = class_copyMethodList(cls, &count); BOOL found = NO;
    for (unsigned i = 0; i < count; i++) if (method_getName(methods[i]) == selector) { found = YES; break; }
    free(methods); return found;
}
static BOOL NWHook(Class cls, NSString *name, const char *encoding, IMP wrapper) {
    SEL selector = NSSelectorFromString(name);
    NSString *key = NWKey(cls, selector);
    @synchronized (NWOriginals) {
        if (NWOriginals[key]) return YES;
        if (!NWOwnsSelector(cls, selector)) {
            NWCoverage[key] = class_getInstanceMethod(cls, selector) ? @"inherited_not_owned" : @"missing";
            return NO;
        }
        Method method = class_getInstanceMethod(cls, selector);
        const char *actual = method ? method_getTypeEncoding(method) : NULL;
        if (!actual || strcmp(actual, encoding)) { NWCoverage[key] = @"abi_mismatch"; return NO; }
        IMP original = method_getImplementation(method);
        if (original == wrapper) return NO;
        NWOriginals[key] = [NSValue valueWithPointer:original];
        method_setImplementation(method, wrapper); NWCoverage[key] = @"installed"; return YES;
    }
}
static BOOL NWHost(NSString *host) {
    NSString *s = host.lowercaseString;
    for (NSString *root in @[@"xiaohongshu.com", @"xingin.com", @"xhscdn.com"])
        if ([s isEqual:root] || [s hasSuffix:[@"." stringByAppendingString:root]]) return YES;
    return NO;
}
static BOOL NWRequestSensitiveName(NSString *key) {
    NSString *lower = key.lowercaseString;
    for (NSString *part in @[@"auth", @"token", @"cookie", @"phone", @"mobile", @"password", @"secret", @"device", @"session", @"credential", @"signature", @"apikey", @"api_key", @"header"])
        if ([lower containsString:part]) return YES;
    return NO;
}
static NSString *NWPathShape(NSString *rawPath) {
    if (!rawPath.length || rawPath.length > 2048) return @"";
    NSMutableArray *segments = [NSMutableArray array]; BOOL sensitiveNext = NO;
    NSCharacterSet *safe = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-."];
    for (NSString *component in rawPath.pathComponents) {
        if ([component isEqual:@"/"]) continue;
        BOOL opaque = component.length > 48 || [component rangeOfCharacterFromSet:safe.invertedSet].location != NSNotFound;
        NSCharacterSet *nonHex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
        opaque = opaque || (component.length >= 16 && [component rangeOfCharacterFromSet:nonHex].location == NSNotFound);
        [segments addObject:(sensitiveNext || opaque) ? @"[redacted-segment]" : component];
        sensitiveNext = NWRequestSensitiveName(component);
        if (segments.count >= 24) break;
    }
    return [@"/" stringByAppendingString:[segments componentsJoinedByString:@"/"]];
}
static NSDictionary *NWCatalogRequestShape(NSURLRequest *request) {
    if (![request isKindOfClass:NSURLRequest.class]) return nil;
    NSURLComponents *parts = [NSURLComponents componentsWithURL:request.URL resolvingAgainstBaseURL:NO];
    NSString *method = request.HTTPMethod.uppercaseString ?: @"GET";
    if (!NWHost(parts.host) || ![@[@"http", @"https"] containsObject:parts.scheme.lowercaseString] ||
        parts.user.length || parts.password.length) return nil;
    NSString *path = NWPathShape(parts.path), *lower = parts.path.lowercaseString;
    BOOL mutation = NO, explicitRead = NO;
    NSArray *segments = lower.pathComponents;
    for (NSString *segment in segments) {
        if ([@[@"send", @"delete", @"remove", @"add", @"create", @"update", @"publish", @"follow", @"unfollow", @"report", @"mark_read", @"markread", @"upload", @"like", @"unlike", @"collect", @"uncollect"] containsObject:segment]) mutation = YES;
        if ([@[@"list", @"detail", @"details", @"query", @"fetch", @"get", @"search", @"unread", @"count", @"counts", @"history", @"servermessagehistory", @"inbox", @"notification_list", @"comment_list", @"message_list", @"interact_list"] containsObject:segment]) explicitRead = YES;
    }
    BOOL route = NO;
    for (NSString *term in @[@"message", @"comment", @"interact", @"notification", @"mention", @"authorassistant"])
        if ([lower containsString:term]) { route = YES; break; }
    NSString *reason = @"selected_read_route";
    BOOL eligible = route && !mutation && ([@[@"GET", @"HEAD"] containsObject:method] || ([method isEqual:@"POST"] && explicitRead));
    if (!route) reason = @"unrelated_read_family";
    else if (mutation) reason = @"mutating_route_segment";
    else if (![@[@"GET", @"HEAD", @"POST"] containsObject:method]) reason = @"method_not_observed_read";
    else if ([method isEqual:@"POST"] && !explicitRead) reason = @"post_read_intent_unverified";
    NSMutableArray *keys = [NSMutableArray array]; NSMutableDictionary *identities = [NSMutableDictionary dictionary];
    NSDictionary *aliases = @{@"comment_id":@"commentID", @"commentId":@"commentID", @"commentID":@"commentID",
        @"note_id":@"noteID", @"noteId":@"noteID", @"noteID":@"noteID",
        @"user_id":@"userID", @"userId":@"userID", @"userID":@"userID", @"comment_user_id":@"userID",
        @"cursor":@"cursorCandidate", @"last_id":@"cursorCandidate"};
    BOOL conflict = NO;
    for (NSURLQueryItem *item in parts.queryItems) {
        if (keys.count < 32 && item.name.length <= 64 && !NWRequestSensitiveName(item.name)) [keys addObject:item.name];
        NSString *field = eligible ? aliases[item.name] : nil;
        NSString *candidate = [field isEqual:@"cursorCandidate"] ? NWCursorID(item.value) : (field ? NWID(item.value) : @"");
        if (!field || !candidate.length) continue;
        if (identities[field] && ![identities[field] isEqual:candidate]) conflict = YES;
        else identities[field] = candidate;
    }
    NSMutableDictionary *shape = [@{@"host":parts.host.lowercaseString ?: @"", @"path":path, @"method":method, @"queryKeyNames":keys.copy,
        @"inputIdentityCandidates":identities.copy, @"inputAliasConflict":@(conflict), @"inputClassificationProof":@NO,
        @"queryValuesRecorded":@NO, @"headersRecorded":@NO, @"cookiesRecorded":@NO, @"requestBodyRecorded":@NO,
        @"responseObservationEligible":@(eligible), @"routeSelectionReason":reason,
        @"passiveReadRouteCandidateOnly":@YES, @"replaySafetyClaimed":@NO, @"pathRedacted":@YES} mutableCopy];
    BOOL exactPagingRoute = [method isEqual:@"GET"] &&
        ([@[@"/api/sns/v3/message/you/mentions", @"/api/sns/v5/note/comment/list"] containsObject:parts.path]);
    if (exactPagingRoute) {
        NSMutableDictionary *paging = [NSMutableDictionary dictionary], *counts = [NSMutableDictionary dictionary];
        BOOL queryConflict = NO;
        for (NSURLQueryItem *item in parts.queryItems) {
            if ([@[@"size", @"num"] containsObject:item.name]) {
                counts[item.name] = @([counts[item.name] unsignedIntegerValue] + 1);
                NSString *text = NWText(item.value, 4);
                NSCharacterSet *nonDigit = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet;
                BOOL valid = text.length && [text rangeOfCharacterFromSet:nonDigit].location == NSNotFound && text.integerValue >= 1 && text.integerValue <= 1000;
                if (valid) paging[item.name] = @(text.integerValue); else queryConflict = YES;
            } else if ([@[@"cursor", @"last_id", @"start_id", @"top_comment_id_v2"] containsObject:item.name]) {
                counts[item.name] = @([counts[item.name] unsignedIntegerValue] + 1);
                NSString *value = NWCursorID(item.value);
                if (value.length) paging[item.name] = value;
            }
        }
        for (NSString *key in counts) if ([counts[key] unsignedIntegerValue] > 1) { [paging removeObjectForKey:key]; queryConflict = YES; }
        shape[@"approvedPagingQuery"] = paging.copy;
        shape[@"approvedPagingQueryConflict"] = @(queryConflict);
        shape[@"pageContextQuery"] = NWPageContextProjection(request);
        shape[@"approvedPagingValuesRecorded"] = @(paging.count > 0);
        shape[@"pagingParametersPassiveEvidenceOnly"] = @YES;
    }
    if (eligible) shape[@"messageHistoryRequestParameters"] = NWHistoryRequestParameters(request);
    return shape.copy;
}
static NSDictionary *NWRequestShape(NSURLRequest *request) {
    NSDictionary *shape = NWCatalogRequestShape(request);
    return [shape[@"responseObservationEligible"] boolValue] ? shape : nil;
}
static BOOL NWSensitive(NSString *key) {
    NSString *lower = key.lowercaseString;
    if ([lower isEqual:@"author"] || [lower isEqual:@"author_id"] || [lower isEqual:@"authorid"] || [lower isEqual:@"note_author_id"] || [lower isEqual:@"noteauthorid"]) return NO;
    for (NSString *part in @[@"auth", @"token", @"cookie", @"phone", @"mobile", @"password", @"secret", @"device", @"session", @"credential", @"signature", @"apikey", @"api_key", @"header"])
        if ([lower containsString:part]) return YES;
    return NO;
}
static id NWRedact(id value, NSString *key, NSUInteger depth, NSUInteger *budget) {
    if (!*budget || depth > 6) return nil; (*budget)--;
    if (NWSensitive(key ?: @"")) return @"[redacted]";
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *result = [NSMutableDictionary dictionary]; NSUInteger count = 0;
        for (NSString *field in value) {
            if (++count > 64 || !*budget) break;
            if (![field isKindOfClass:NSString.class] || field.length > 128) continue;
            id item = NWRedact(value[field], field, depth + 1, budget); if (item) result[field] = item;
        }
        return result.copy;
    }
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *result = [NSMutableArray array];
        for (NSUInteger i = 0; i < MIN([value count], 32U) && *budget; i++) {
            id item = NWRedact(value[i], key, depth + 1, budget); if (item) [result addObject:item];
        }
        return result.copy;
    }
    if ([value isKindOfClass:NSString.class]) {
        NSString *text = NWText(value, 4096);
        if (text.length && ([text hasPrefix:@"{"] || [text hasPrefix:@"["])) {
            id parsed = [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
            if (parsed) return NWRedact(parsed, key, depth + 1, budget);
        }
        NSURLComponents *parts = text.length ? [NSURLComponents componentsWithString:text] : nil;
        if (parts.scheme.length && [text containsString:@"://"]) {
            NSMutableDictionary *shape = [@{@"present":@YES, @"scheme":NWText(parts.scheme, 32), @"host":NWText(parts.host, 128),
                @"path":NWPathShape(parts.path), @"queryPresent":@(parts.query.length > 0), @"queryRecorded":@NO} mutableCopy];
            if ([parts.scheme.lowercaseString isEqual:@"xhsdiscover"] && [parts.host.lowercaseString isEqual:@"item"] && [parts.path hasPrefix:@"/discovery."]) {
                NSString *note = NWID([parts.path substringFromIndex:11]);
                NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
                if (note.length == 24 && [note rangeOfCharacterFromSet:bad].location == NSNotFound) shape[@"linkNoteCandidateID"] = note.lowercaseString;
            }
            NSDictionary *aliases = @{@"comment_id":@"commentID", @"commentId":@"commentID", @"commentID":@"commentID",
                @"note_id":@"noteID", @"noteId":@"noteID", @"noteID":@"noteID", @"user_id":@"userID", @"userId":@"userID",
                @"userID":@"userID", @"comment_user_id":@"userID", @"parent_id":@"parentID", @"parentId":@"parentID",
                @"reference_id":@"parentID", @"referenceId":@"parentID"};
            NSMutableDictionary *ids = [NSMutableDictionary dictionary]; BOOL conflict = NO;
            for (NSURLQueryItem *item in parts.queryItems) {
                NSString *canonical = aliases[item.name], *candidate = NWID(item.value);
                if (!canonical || !candidate.length) continue;
                if (ids[canonical] && ![ids[canonical] isEqual:candidate]) conflict = YES;
                else ids[canonical] = candidate;
            }
            if (shape[@"linkNoteCandidateID"] && ids[@"noteID"] && ![shape[@"linkNoteCandidateID"] isEqual:ids[@"noteID"]]) conflict = YES;
            shape[@"recognizedIdentityQueryCandidates"] = ids.copy; shape[@"identityAliasConflict"] = @(conflict);
            shape[@"structuralCandidateOnly"] = @YES; shape[@"classificationProof"] = @NO;
            return shape.copy;
        }
        if ([@[@"body", @"text", @"content", @"title", @"nickname"] containsObject:key.lowercaseString]) {
            NSString *semantic = [text containsString:@"评论了你的笔记"] ? @"comment_on_your_note_candidate" :
                ([text containsString:@"回复了你的评论"] ? @"reply_to_your_comment_candidate" : @"unrecognized");
            return @{@"present":@(text.length > 0), @"length":@([value length]), @"semanticCategory":semantic,
                @"classificationProof":@NO, @"rawTextRecorded":@NO};
        }
        if ([text.lowercaseString containsString:@"token="] || [text.lowercaseString containsString:@"auth="] ||
            [text.lowercaseString containsString:@"password="] || [text.lowercaseString containsString:@"signature="])
            return @{@"present":@(text.length > 0), @"length":@([value length]), @"valueRecorded":@NO};
        return text;
    }
    if ([value isKindOfClass:NSNumber.class]) return isfinite([value doubleValue]) ? value : nil;
    return value == NSNull.null ? NSNull.null : nil;
}

static NSDictionary *NWDictionary(id value) { return [value isKindOfClass:NSDictionary.class] ? value : nil; }
static NSDictionary *NWExtraDictionaryV33(id value, NSMutableDictionary *details) {
    if ([value isKindOfClass:NSDictionary.class]) return value;
    if (![value isKindOfClass:NSString.class]) return nil;
    if ([value lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 16 * 1024) {
        details[@"extraInfoOverLimitCount"] = @([details[@"extraInfoOverLimitCount"] unsignedIntegerValue] + 1);
        return nil;
    }
    id decoded = [NSJSONSerialization JSONObjectWithData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    if (![decoded isKindOfClass:NSDictionary.class]) {
        details[@"extraInfoDecodeFailureCount"] = @([details[@"extraInfoDecodeFailureCount"] unsignedIntegerValue] + 1);
        return nil;
    }
    details[@"extraInfoJSONStringDecodedCount"] = @([details[@"extraInfoJSONStringDecodedCount"] unsignedIntegerValue] + 1);
    return decoded;
}
static NSString *NWSanitizeServerText(id value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSString *text = value;
    if (text.length > 2048) text = [text substringToIndex:2048];
    text = [[text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@" "];
    static NSArray<NSRegularExpression *> *secretExpressions; static NSRegularExpression *urls; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *patterns = [NSMutableArray array];
        for (NSString *pattern in @[NWServerSecretPattern, @"(?i)\\bbearer\\s+[^\\s,;]+", @"[A-Za-z0-9_-]{16,}\\.[A-Za-z0-9_-]{16,}\\.[A-Za-z0-9_-]{10,}", @"[A-Za-z0-9_+/=-]{32,}"])
            [patterns addObject:[NSRegularExpression regularExpressionWithPattern:pattern options:0 error:NULL]];
        secretExpressions = patterns.copy;
        urls = [NSRegularExpression regularExpressionWithPattern:@"(?i)https?://[^\\s\"'<>]+" options:0 error:NULL];
    });
    NSArray<NSTextCheckingResult *> *matches = [urls matchesInString:text options:0 range:NSMakeRange(0, text.length)];
    NSMutableString *sanitized = [text mutableCopy];
    for (NSTextCheckingResult *match in matches.reverseObjectEnumerator) {
        NSString *raw = [text substringWithRange:match.range];
        NSURLComponents *url = [NSURLComponents componentsWithString:raw];
        NSString *host = NWText(url.host, 128);
        [sanitized replaceCharactersInRange:match.range withString:host.length ? [NSString stringWithFormat:@"[url:%@]", host] : @"[url]"];
    }
    for (NSRegularExpression *pattern in secretExpressions)
        sanitized = [[pattern stringByReplacingMatchesInString:sanitized options:0 range:NSMakeRange(0, sanitized.length) withTemplate:@"[redacted]"] mutableCopy];
    if (sanitized.length > 384) [sanitized deleteCharactersInRange:NSMakeRange(384, sanitized.length - 384)];
    return sanitized.copy;
}
static NSDictionary *NWRequestPresence(NSURLRequest *request) {
    NSMutableDictionary *headers = [NSMutableDictionary dictionary], *queries = [NSMutableDictionary dictionary];
    NSMutableArray *headerFields = [NSMutableArray array], *queryFields = [NSMutableArray array];
    NSUInteger presentHeaderCount = 0;
    for (NSString *name in @[@"Authorization", @"Cookie", @"shield", @"x-s", @"x-s-common", @"x-t", @"x-mini-s1", @"x-mini-mua", @"xy-common-params", @"xy-platform-info", @"User-Agent", @"Referer", @"Content-Type", @"x-b3-traceid", @"x-xray-traceid", @"x-netcore-signature", @"x-gateway-session"]) {
        BOOL present = [request valueForHTTPHeaderField:name].length > 0;
        headers[name.lowercaseString] = @(present); if (present) presentHeaderCount++;
        [headerFields addObject:@{ @"field":name, @"present":@(present), @"valueRecorded":@NO }];
    }
    NSArray<NSURLQueryItem *> *items = [NSURLComponents componentsWithURL:request.URL resolvingAgainstBaseURL:NO].queryItems;
    NSArray *knownQueryKeys = @[@"size", @"cursor", @"start_id", @"last_id", @"device_id", @"deviceId", @"session", @"sid", @"uid", @"platform", @"app_version", @"appVersion", @"build", @"sign", @"signature", @"token", @"xsec_token", @"x_s", @"x-s", @"x_t", @"x-t", @"ts"];
    for (NSString *key in knownQueryKeys) queries[key] = @NO;
    NSUInteger sizeCount = 0; NSNumber *publicSize = nil; BOOL sizeInvalid = NO;
    for (NSURLQueryItem *item in items) {
        if (queries[item.name]) queries[item.name] = @YES;
        if (![item.name isEqual:@"size"]) continue;
        sizeCount++;
        NSString *value = item.value; NSInteger number = value.integerValue;
        NSCharacterSet *nonDigit = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet;
        if (value.length > 0 && value.length <= 2 && [value rangeOfCharacterFromSet:nonDigit].location == NSNotFound && number >= 1 && number <= 50) publicSize = @(number);
        else sizeInvalid = YES;
    }
    for (NSString *key in knownQueryKeys)
        [queryFields addObject:@{ @"field":key, @"present":queries[key] ?: @NO, @"valueRecorded":@NO }];
    NSMutableDictionary *result = [@{@"knownHeaderPresence":headers.copy, @"knownNonemptyHeaderCount":@(presentHeaderCount),
        @"explicitRequestHeaderCount":@(request.allHTTPHeaderFields.count), @"headerValuesRecorded":@NO,
        @"knownQueryParameterPresence":queries.copy, @"queryParameterCount":@(items.count), @"queryValuesRecorded":@NO,
        @"automaticCookieHandlingEnabled":@(request.HTTPShouldHandleCookies), @"transportAddedHeadersUnknown":@YES,
        @"authorizationHeaderPresent":headers[@"authorization"], @"cookieHeaderPresent":headers[@"cookie"],
        @"signatureHeaderPresent":@([headers[@"shield"] boolValue] || [headers[@"x-s"] boolValue] || [headers[@"x-mini-s1"] boolValue] || [headers[@"x-netcore-signature"] boolValue]),
        @"commonParametersHeaderPresent":@([headers[@"xy-common-params"] boolValue] || [headers[@"xy-platform-info"] boolValue]),
        @"sizeParameterCount":@(sizeCount), @"sizeParameterInvalidOrDuplicate":@(sizeInvalid || sizeCount > 1),
        @"publicSizeIsOnlyRecordedOrdinaryQueryValue":@YES} mutableCopy];
    result[@"headerFieldPresence"] = headerFields.copy; result[@"queryFieldPresence"] = queryFields.copy;
    if (publicSize && sizeCount == 1 && !sizeInvalid) result[@"publicSize"] = publicSize;
    return result.copy;
}
static NSArray *NWNativeCallstack(void) {
    void *frames[24]; int count = backtrace(frames, 24);
    NSMutableArray *result = [NSMutableArray array];
    for (int index = 0; index < count && result.count < 16; index++) {
        Dl_info symbol; memset(&symbol, 0, sizeof(symbol));
        if (!dladdr(frames[index], &symbol) || !symbol.dli_fbase) continue;
        NSString *image = symbol.dli_fname ? [[NSString stringWithUTF8String:symbol.dli_fname] lastPathComponent] : @"";
        NSString *name = symbol.dli_sname ? [NSString stringWithUTF8String:symbol.dli_sname] : @"";
        if (name.length > 192) name = [name substringToIndex:192];
        [result addObject:@{@"module":NWText(image, 128), @"symbol":name ?: @"", @"moduleOffset":@((uintptr_t)frames[index] - (uintptr_t)symbol.dli_fbase),
            @"absoluteAddressRecorded":@NO, @"functionArgumentsRecorded":@NO}];
    }
    return result.copy;
}
static NSString *NWRowID(id value) {
    return [value isKindOfClass:NSNumber.class] ? NWID([value stringValue]) : NWID(value);
}
static NSString *NWTitleCategory(id value) {
    NSString *text = NWText(value, 4096);
    if ([text containsString:@"评论了你的笔记"] || [text containsString:@"评论了你的作品"]) return @"comment_on_your_note_candidate";
    if ([text containsString:@"回复了你的评论"]) return @"reply_to_your_comment_candidate";
    return @"unrecognized";
}
static BOOL NWExactMentionsRoute(NSDictionary *route) {
    return [route[@"method"] isEqual:@"GET"] && [@[@"/api/sns/v3/message/you/mentions", @"/api/sns/v2/message/you/mentions"] containsObject:route[@"path"]] && NWHost(route[@"host"]);
}

static BOOL NWExactCommentListRoute(NSDictionary *route) {
    return [route[@"method"] isEqual:@"GET"] && [route[@"path"] isEqual:@"/api/sns/v5/note/comment/list"] && NWHost(route[@"host"]);
}

static BOOL NWMessageHistoryRoute(NSDictionary *route) {
    if (!NWHost(route[@"host"]) || ![route[@"responseObservationEligible"] boolValue]) return NO;
    NSString *path = [route[@"path"] lowercaseString];
    for (NSString *excluded in @[@"/chat", @"/conversation", @"/im/", @"/direct_message", @"/private_message"])
        if ([path containsString:excluded]) return NO;
    if ([path containsString:@"servermessagehistory"] || [path containsString:@"authorassistant"]) return YES;
    for (NSString *term in @[@"comment", @"mention", @"interact", @"notification"])
        if ([path containsString:term]) return YES;
    return [path containsString:@"message"] && ([path.pathComponents containsObject:@"you"] || [path containsString:@"message_box"]);
}

static id NWHistorySafeValue(id value, NSString *key, NSUInteger depth, NSMutableDictionary *stats) {
    if (depth > 3) { stats[@"depthLimitReached"] = @YES; return nil; }
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *safe = [NSMutableDictionary dictionary]; NSUInteger scanned = 0;
        for (id field in value) {
            if (++scanned > 32) { stats[@"fieldLimitReached"] = @YES; break; }
            if (![field isKindOfClass:NSString.class] || !XCAHistoryPagingKeyV33([field UTF8String])) {
                stats[@"unknownFieldCount"] = @([stats[@"unknownFieldCount"] unsignedIntegerValue] + 1); continue;
            }
            id projected = NWHistorySafeValue(value[field], field, depth + 1, stats);
            if (projected) safe[field] = projected;
        }
        return safe.count ? safe.copy : nil;
    }
    if ([value isKindOfClass:NSNumber.class]) {
        BOOL boolean = CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
        NSString *normalized = [[key lowercaseString] stringByReplacingOccurrencesOfString:@"_" withString:@""];
        if (boolean) return [@[@"hasmore", @"more", @"hasnext"] containsObject:normalized] ? value : nil;
        if (!NWPublicInteger(value, 0, 9007199254740991.0)) return nil;
        return value;
    }
    if (![value isKindOfClass:NSString.class]) return nil;
    NSData *bytes = [value dataUsingEncoding:NSUTF8StringEncoding];
    if ([value hasPrefix:@"{"] && bytes.length <= 4096) {
        id decoded = [NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL];
        if ([decoded isKindOfClass:NSDictionary.class]) return NWHistorySafeValue(decoded, key, depth + 1, stats);
    }
    if (XCAHistorySafeScalarV33([value UTF8String])) return value;
    stats[@"opaqueOrInvalidValueBlockedCount"] = @([stats[@"opaqueOrInvalidValueBlockedCount"] unsignedIntegerValue] + 1);
    return nil;
}

static BOOL NWHistoryParameterKey(NSString *key) {
    return XCAHistoryPagingKeyV33(key.UTF8String) || [@[@"page_context", @"pageContext", @"pagination", @"page_info", @"pageInfo"] containsObject:key];
}

static NSDictionary *NWHistoryRequestParameters(NSURLRequest *request) {
    NSMutableDictionary *values = [NSMutableDictionary dictionary], *presence = [NSMutableDictionary dictionary];
    NSMutableDictionary *stats = [NSMutableDictionary dictionary], *counts = [NSMutableDictionary dictionary];
    NSURLComponents *parts = [NSURLComponents componentsWithURL:request.URL resolvingAgainstBaseURL:NO];
    for (NSURLQueryItem *item in parts.queryItems) {
        if (!NWHistoryParameterKey(item.name)) continue;
        counts[item.name] = @([counts[item.name] unsignedIntegerValue] + 1);
        id safe = NWHistorySafeValue(item.value, item.name, 0, stats);
        presence[item.name] = @{@"present":@YES, @"safeValueRecorded":@(safe != nil)};
        if (safe) values[item.name] = safe;
    }
    BOOL conflict = NO;
    for (NSString *key in counts) if ([counts[key] unsignedIntegerValue] > 1) { conflict = YES; [values removeObjectForKey:key]; }
    NSMutableDictionary *bodyValues = [NSMutableDictionary dictionary], *bodyPresence = [NSMutableDictionary dictionary];
    BOOL bodyDecoded = NO, bodyOverLimit = NO;
    if ([request.HTTPMethod.uppercaseString isEqual:@"POST"] && request.HTTPBody.length) {
        bodyOverLimit = request.HTTPBody.length > 16 * 1024;
        id decoded = bodyOverLimit ? nil : [NSJSONSerialization JSONObjectWithData:request.HTTPBody options:0 error:NULL];
        if ([decoded isKindOfClass:NSDictionary.class]) {
            bodyDecoded = YES; NSUInteger scanned = 0;
            for (id key in decoded) {
                if (++scanned > 64) { stats[@"bodyFieldLimitReached"] = @YES; break; }
                if (![key isKindOfClass:NSString.class] || !NWHistoryParameterKey(key)) continue;
                id safe = NWHistorySafeValue(decoded[key], key, 0, stats);
                bodyPresence[key] = @{@"present":@YES, @"safeValueRecorded":@(safe != nil)};
                if (safe) bodyValues[key] = safe;
            }
        }
    }
    return @{@"approvedQuery":values.copy, @"queryPresence":presence.copy, @"duplicateParameterConflict":@(conflict),
        @"approvedReadBody":bodyValues.copy, @"bodyPresence":bodyPresence.copy, @"bodyJSONDecoded":@(bodyDecoded),
        @"bodyByteLimit":@(16 * 1024), @"bodyOverLimit":@(bodyOverLimit), @"requestBodyStreamRead":@NO,
        @"statistics":stats.copy, @"rawBodyRecorded":@NO, @"credentialValuesRecorded":@NO, @"passiveEvidenceOnly":@YES};
}

static NSString *NWHexID(id value, NSUInteger minimum, NSUInteger maximum) {
    NSString *text = NWRowID(value);
    if (text.length < minimum || text.length > maximum) return @"";
    NSCharacterSet *nonHex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
    return [text rangeOfCharacterFromSet:nonHex].location == NSNotFound ? text.lowercaseString : @"";
}

static NSDictionary *NWPageContextProjection(NSURLRequest *request) {
    if (![request isKindOfClass:NSURLRequest.class]) return @{@"present":@NO, @"valid":@NO};
    NSURLComponents *components = [NSURLComponents componentsWithURL:request.URL resolvingAgainstBaseURL:NO];
    NSMutableDictionary *out = [@{@"present":@NO, @"valid":@NO, @"rawValueRecorded":@NO,
        @"unknownFieldCount":@0, @"byteCount":@0} mutableCopy];
    NSUInteger contextCount = 0;
    for (NSURLQueryItem *item in components.queryItems) if ([item.name isEqual:@"page_context"]) contextCount++;
    if (contextCount > 1) { out[@"present"] = @YES; out[@"dropReason"] = @"duplicate_page_context"; return out.copy; }
    for (NSURLQueryItem *item in components.queryItems) {
        if (![item.name isEqual:@"page_context"]) continue;
        out[@"present"] = @YES;
        NSString *raw = item.value;
        NSData *bytes = [raw dataUsingEncoding:NSUTF8StringEncoding];
        out[@"byteCount"] = @(bytes.length);
        if (!raw.length || bytes.length > 4096) { out[@"dropReason"] = @"missing_or_over_limit"; return out.copy; }
        id decoded = [NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL];
        if (![decoded isKindOfClass:NSDictionary.class]) { out[@"dropReason"] = @"not_dictionary"; return out.copy; }
        NSMutableDictionary *safe = [NSMutableDictionary dictionary]; NSUInteger unknown = 0; BOOL valid = YES;
        for (id key in decoded) {
            if (![key isKindOfClass:NSString.class]) { unknown++; continue; }
            id value = decoded[key];
            if ([key isEqual:@"contextId"]) {
                NSString *context = NWHexID(value, 32, 32);
                if (context.length) safe[key] = context; else valid = NO;
            } else if ([key isEqual:@"index"]) {
                if (NWPublicInteger(value, 0, 1000000)) safe[key] = @([value integerValue]);
                else valid = NO;
            } else if ([key isEqual:@"pageArea"]) {
                NSString *area = NWText(value, 32).uppercaseString;
                if ([@[@"FOLDED"] containsObject:area]) safe[key] = area; else valid = NO;
            } else {
                unknown++;
            }
        }
        out[@"unknownFieldCount"] = @(unknown);
        out[@"valid"] = @(valid && XCAPaginationCursorCompleteV33(safe[@"contextId"] != nil, safe[@"index"] != nil, safe[@"pageArea"] != nil, (int)unknown));
        if (safe.count) out[@"safeFields"] = safe.copy;
        out[@"dropReason"] = [out[@"valid"] boolValue] ? @"none" : @"unsupported_or_invalid_field";
        return out.copy;
    }
    return out.copy;
}

static NSString *NWCommentIDValue(NSDictionary *row) {
    NSString *identity = @"";
    for (NSString *key in @[@"id", @"comment_id", @"commentId", @"commentID"])
        if (NWRowID(row[key]).length) { if (identity.length && ![identity isEqual:NWRowID(row[key])]) return @""; identity = NWRowID(row[key]); }
    return identity;
}

static NSDictionary *NWCommentUserProjection(NSDictionary *row, NSMutableDictionary *diagnostics) {
    NSDictionary *user = NWDictionary(row[@"user"]);
    if (!user) return @{@"present":@(row[@"user"] != nil), @"conflict":@NO};
    NSMutableArray *values = [NSMutableArray array]; NSMutableDictionary *aliases = [NSMutableDictionary dictionary]; BOOL invalidAlias = NO;
    for (NSString *key in @[@"userid", @"userId", @"user_id"])
        if (NWRowID(user[key]).length) { aliases[key] = NWRowID(user[key]); if (![values containsObject:NWRowID(user[key])]) [values addObject:NWRowID(user[key])]; }
        else if (user[key] != nil && user[key] != NSNull.null) invalidAlias = YES;
    BOOL conflict = values.count > 1 || invalidAlias;
    if (conflict) diagnostics[@"userAliasConflictCount"] = @([diagnostics[@"userAliasConflictCount"] unsignedIntegerValue] + 1);
    return @{@"present":@YES, @"userID":conflict ? @"" : (values.firstObject ?: @""), @"conflict":@(conflict), @"invalidAlias":@(invalidAlias), @"aliasCount":@(aliases.count), @"aliases":aliases.copy};
}

static NSString *NWCommentParentID(NSDictionary *row) {
    NSString *identity = @"";
    for (NSString *key in @[@"parent_id", @"parentId", @"reference_id", @"referenceId", @"root_comment_id", @"rootCommentId"])
        if (NWRowID(row[key]).length) { if (identity.length && ![identity isEqual:NWRowID(row[key])]) return @""; identity = NWRowID(row[key]); }
    NSDictionary *target = NWDictionary(row[@"target_comment"]);
    for (NSString *key in @[@"id", @"comment_id", @"commentId"])
        if (NWRowID(target[key]).length) { if (identity.length && ![identity isEqual:NWRowID(target[key])]) return @""; identity = NWRowID(target[key]); }
    return identity;
}

static void NWAppendCommentRows(id rawRows, NSString *relation, NSUInteger parentIndex, NSUInteger depth, NSMutableArray *out, NSMutableDictionary *details) {
    if (![rawRows isKindOfClass:NSArray.class]) return;
    NSArray *array = rawRows;
    if (depth > 4) { details[@"projectionTruncated"] = @YES; details[@"nestingDepthLimitReached"] = @YES; return; }
    NSUInteger visited = 0;
    for (NSUInteger index = 0; index < array.count && [details[@"scannedCommentSlotCount"] unsignedIntegerValue] < 128; index++) {
        visited++;
        details[@"scannedCommentSlotCount"] = @([details[@"scannedCommentSlotCount"] unsignedIntegerValue] + 1);
        NSDictionary *row = NWDictionary(array[index]);
        if (!row) { details[@"invalidCommentRowCount"] = @([details[@"invalidCommentRowCount"] unsignedIntegerValue] + 1); continue; }
        NSDictionary *user = NWCommentUserProjection(row, details);
        NSMutableDictionary *projected = [@{@"relation":relation ?: @"root", @"sourceRowIndex":@(index),
            @"parentSourceRowIndex": parentIndex == NSNotFound ? [NSNull null] : @(parentIndex),
            @"commentID":NWCommentIDValue(row), @"noteID":NWRowID(row[@"note_id"]), @"user":user,
            @"parentTargetID":NWCommentParentID(row), @"parentTargetFieldPresent":@(row[@"target_comment"] != nil || row[@"parent_id"] != nil || row[@"parentId"] != nil || row[@"reference_id"] != nil || row[@"referenceId"] != nil || row[@"root_comment_id"] != nil || row[@"rootCommentId"] != nil),
            @"nestingDepth":@(depth), @"contentPresent":@(row[@"content"] != nil && row[@"content"] != NSNull.null)} mutableCopy];
        for (NSString *key in @[@"time", @"timestamp", @"create_time"])
            if ([row[key] isKindOfClass:NSNumber.class] && isfinite([row[key] doubleValue])) { projected[@"timestamp"] = row[key]; break; }
        [out addObject:projected.copy];
        id nested = row[@"sub_comments"] ?: row[@"subComments"];
        NWAppendCommentRows(nested, @"nested", index, depth + 1, out, details);
    }
    if (visited < array.count) details[@"projectionTruncated"] = @YES;
}

static NSDictionary *NWCommentListProjection(id decoded, NSMutableDictionary *details) {
    NSDictionary *root = NWDictionary(decoded), *data = NWDictionary(root[@"data"]);
    NSArray *comments = [data[@"comments"] isKindOfClass:NSArray.class] ? data[@"comments"] : nil;
    NSMutableArray *rows = [NSMutableArray array];
    details[@"route"] = @"GET /api/sns/v5/note/comment/list";
    details[@"commentsArrayPresent"] = @(comments != nil); details[@"sourceRootCommentCount"] = @(comments.count);
    details[@"schemaFailure"] = @(comments == nil); details[@"requestNoteIdentityNotJoinedWithResponseRows"] = @YES;
    details[@"rowScanLimit"] = @128; details[@"rawTextRecorded"] = @NO; details[@"avatarRecorded"] = @NO;
    details[@"invalidCommentRowCount"] = @0; details[@"userAliasConflictCount"] = @0; details[@"scannedCommentSlotCount"] = @0;
    NWAppendCommentRows(comments, @"root", NSNotFound, 0, rows, details);
    details[@"observedCommentRowCount"] = @(rows.count);
    details[@"projectionTruncated"] = @([details[@"projectionTruncated"] boolValue] || comments == nil || [details[@"invalidCommentRowCount"] unsignedIntegerValue] > 0);
    details[@"projectionTruncationReason"] = !comments ? @"comments_not_array" :
        ([details[@"nestingDepthLimitReached"] boolValue] ? @"nesting_depth_limit" :
        ([details[@"invalidCommentRowCount"] unsignedIntegerValue] > 0 ? @"invalid_row_type" : ([details[@"projectionTruncated"] boolValue] ? @"row_limit" : @"none")));
    details[@"completeServerListClaimed"] = @NO; details[@"completePaginationClaimed"] = @NO;
    NSMutableDictionary *cursorRecords = [NSMutableDictionary dictionary]; BOOL anyValidCursor = NO;
    for (NSString *scope in @[@"root", @"data"]) {
        NSDictionary *container = [scope isEqual:@"root"] ? root : data;
        for (NSString *key in @[@"cursor", @"page_context", @"pageContext"]) {
            NSDictionary *cursor = NWDictionary(container[key]);
            if (!cursor) continue;
            NSMutableDictionary *safeCursor = [NSMutableDictionary dictionary];
            NSString *context = NWHexID(cursor[@"contextId"], 32, 32);
            if (context.length) safeCursor[@"contextId"] = context;
            if (NWPublicInteger(cursor[@"index"], 0, 1000000)) safeCursor[@"index"] = @([cursor[@"index"] integerValue]);
            NSString *area = NWText(cursor[@"pageArea"], 32).uppercaseString;
            if ([@[@"FOLDED"] containsObject:area]) safeCursor[@"pageArea"] = area;
            BOOL valid = XCAPaginationCursorCompleteV33(safeCursor[@"contextId"] != nil, safeCursor[@"index"] != nil, safeCursor[@"pageArea"] != nil, (int)cursor.count - (int)safeCursor.count);
            cursorRecords[[scope stringByAppendingFormat:@".%@", key]] = @{@"present":@YES, @"valid":@(valid), @"safeFields":safeCursor.copy, @"unknownOrInvalidFieldCount":@(cursor.count - safeCursor.count)};
            if (valid && !anyValidCursor) details[@"responseCursor"] = safeCursor.copy;
            anyValidCursor |= valid;
        }
    }
    details[@"responseCursorRecords"] = cursorRecords.copy;
    details[@"responseCursorPresent"] = @(cursorRecords.count > 0); details[@"responseCursorValid"] = @(anyValidCursor);
    NSMutableDictionary *safeRoot = [@{@"data":@{@"comments":rows.copy}, @"commentListProjection":details.copy} mutableCopy];
    for (NSString *key in @[@"success", @"code"])
        if ([root[key] isKindOfClass:NSNumber.class] && isfinite([root[key] doubleValue])) safeRoot[key] = root[key];
    return safeRoot.copy;
}
static void NWIncrement(NSMutableDictionary *counts, NSString *key, BOOL present) {
    if (present) counts[key] = @([counts[key] unsignedIntegerValue] + 1);
}
static void NWCopyIdentity(NSMutableDictionary *target, NSDictionary *source, NSString *key) {
    NSString *value = NWRowID(source[key]);
    if (value.length) target[key] = value;
}
static void NWObservePagination(NSDictionary *container, NSString *path, NSMutableArray *names, NSMutableDictionary *values, NSMutableDictionary *presence) {
    NSUInteger scanned = 0;
    for (id rawKey in container) {
        if (++scanned > 64) break;
        if (![rawKey isKindOfClass:NSString.class]) continue;
        NSString *key = rawKey;
        NSString *lower = [key.lowercaseString stringByReplacingOccurrencesOfString:@"_" withString:@""];
        BOOL cursor = [@[@"cursor", @"nextcursor", @"lastcursor", @"startid", @"endid", @"lastid", @"nextid", @"maxid", @"minid"] containsObject:lower];
        BOOL flag = [@[@"hasmore", @"more", @"hasnext"] containsObject:lower];
        if ((!cursor && !flag) || NWRequestSensitiveName(key) || key.length > 64) continue;
        NSString *field = [path stringByAppendingFormat:@".%@", key];
        if (![names containsObject:field]) [names addObject:field];
        id raw = container[key]; NSString *safe = cursor ? NWCursorID(raw) : @"";
        if (safe.length) values[field] = safe;
        else if (flag && [raw isKindOfClass:NSNumber.class] && isfinite([raw doubleValue])) values[field] = @([raw boolValue]);
        presence[field] = @{@"present":@(raw != nil && raw != NSNull.null), @"safeValueRecorded":@(values[field] != nil),
            @"valueType":raw == NSNull.null ? @"null" : ([raw isKindOfClass:NSString.class] ? @"string" : ([raw isKindOfClass:NSNumber.class] ? @"number" : @"other"))};
    }
}

// Parse this calibrated route before generic payload budgets discard later rows.
static NSDictionary *NWMentionsProjection(id decoded, NSMutableDictionary *details) {
    NSDictionary *root = NWDictionary(decoded), *dataContainer = NWDictionary(root[@"data"]);
    NSDictionary *normalization = XCAMentionsDescribeResponseV33(decoded);
    id rawMessages = XCAMentionsMessagesV33(decoded);
    BOOL messagesArray = [rawMessages isKindOfClass:NSArray.class];
    NSArray *messages = messagesArray ? rawMessages : @[];
    NSMutableArray *rows = [NSMutableArray array], *cursorNames = [NSMutableArray array];
    NSMutableDictionary *fieldCounts = [NSMutableDictionary dictionary], *cursorValues = [NSMutableDictionary dictionary], *cursorPresence = [NSMutableDictionary dictionary];
    NSUInteger invalidRows = 0;
    for (NSUInteger index = 0; index < MIN(messages.count, NWMentionsRowLimit); index++) {
        NSDictionary *raw = NWDictionary(messages[index]);
        if (!raw) { invalidRows++; continue; }
        NSMutableDictionary *row = [NSMutableDictionary dictionary], *present = [NSMutableDictionary dictionary];
        for (NSString *field in @[@"reference_info", @"main_content_info", @"background_info", @"user_info", @"extra_info", @"type", @"timestamp", @"id"]) {
            present[field] = @(raw[field] != nil);
            NWIncrement(fieldCounts, field, raw[field] != nil);
        }
        for (NSString *field in @[@"main_content_info", @"background_info", @"user_info", @"reference_info"]) {
            id rawField = raw[field]; NSDictionary *source = NWDictionary(rawField);
            if (source) {
                NSMutableDictionary *entry = [NSMutableDictionary dictionary];
                NSString *idKey = [field isEqual:@"user_info"] ? @"user_id" : @"biz_id";
                NWCopyIdentity(entry, source, idKey); row[field] = entry.copy;
                NWIncrement(fieldCounts, [field stringByAppendingFormat:@".%@", idKey], entry[idKey] != nil);
                if ([field isEqual:@"main_content_info"]) row[@"textPresent"] = @([source[@"content"] isKindOfClass:NSString.class] && [source[@"content"] length] > 0);
            } else if (rawField) row[field] = rawField == NSNull.null ? NSNull.null : @{@"v25UnexpectedFieldType":@YES};
        }
        NSDictionary *extra = NWExtraDictionaryV33(raw[@"extra_info"],details);
        if (extra) {
            NSMutableDictionary *entry = [NSMutableDictionary dictionary];
            NWCopyIdentity(entry, extra, @"noteUserId"); NWCopyIdentity(entry, extra, @"noteId"); row[@"extra_info"] = entry.copy;
            NWIncrement(fieldCounts, @"extra_info.noteUserId", entry[@"noteUserId"] != nil);
            NWIncrement(fieldCounts, @"extra_info.noteId", entry[@"noteId"] != nil);
        } else if (raw[@"extra_info"]) row[@"extra_info"] = raw[@"extra_info"] == NSNull.null ? NSNull.null : @{@"v25UnexpectedFieldType":@YES};
        row[@"extraInfoDecodedFromJSONString"] = @([raw[@"extra_info"] isKindOfClass:NSString.class] && extra != nil);
        NWCopyIdentity(row, raw, @"id");
        for (NSString *field in @[@"type", @"timestamp"]) {
            id value = raw[field];
            if ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue])) row[field] = value;
        }
        NSDictionary *title = NWDictionary(raw[@"title_info"]);
        row[@"nativeTitleCategory"] = NWTitleCategory(title[@"content"]);
        row[@"referencePresent"] = @(raw[@"reference_info"] != nil && raw[@"reference_info"] != NSNull.null);
        row[@"v24ProjectionFieldPresence"] = present.copy; row[@"v24ProjectedWholeRow"] = @YES;
        row[@"v24ProjectionScope"] = @"approved_identity_field_presence_and_values";
        row[@"sourceRowIndex"] = @(index); [rows addObject:row.copy];
    }
    NWObservePagination(root, @"root", cursorNames, cursorValues, cursorPresence);
    if (dataContainer.count) NWObservePagination(dataContainer, @"data", cursorNames, cursorValues, cursorPresence);
    for (NSString *scope in @[@"root", @"data"]) {
        NSDictionary *scopeContainer = [scope isEqual:@"root"] ? root : dataContainer;
        for (NSString *key in @[@"pagination", @"page_info", @"pageInfo"]) {
            NSDictionary *page = NWDictionary(scopeContainer[key]);
            if (page) NWObservePagination(page, [scope stringByAppendingFormat:@".%@", key], cursorNames, cursorValues, cursorPresence);
        }
    }
    BOOL truncated = messages.count > NWMentionsRowLimit || invalidRows > 0;
    details[@"sourceRowCount"] = @(messages.count); details[@"observedRowCount"] = @(rows.count);
    NSString *firstMessage = rows.count ? NWRowID(rows.firstObject[@"id"]) : @"";
    NSString *lastMessage = rows.count ? NWRowID(rows.lastObject[@"id"]) : @"";
    details[@"firstMessageID"] = firstMessage; details[@"lastMessageID"] = lastMessage;
    details[@"messageIDsFromSameResponseRowsOnly"] = @YES;
    details[@"rowScanLimit"] = @(NWMentionsRowLimit); details[@"messagesArrayPresent"] = @(messagesArray);
    details[@"schemaFailure"] = @(!messagesArray);
    details[@"invalidRowCount"] = @(invalidRows); details[@"projectionTruncated"] = @(truncated);
    details[@"projectionTruncationReason"] = !messagesArray ? @"messages_not_array" : (messages.count > NWMentionsRowLimit ? @"row_limit" : (invalidRows ? @"invalid_row_type" : @"none"));
    details[@"fieldPresenceCounts"] = fieldCounts.copy; details[@"cursorKeyNames"] = cursorNames.copy;
    details[@"cursorValues"] = cursorValues.copy; details[@"cursorValuePresence"] = cursorPresence.copy;
    details[@"completeServerListClaimed"] = @NO; details[@"completePaginationClaimed"] = @NO;
    details[@"fieldCountsCoverRetainedRowsOnly"] = @YES;
    details[@"countsCoverObservedResponseOnly"] = @YES; details[@"rawTextRecorded"] = @NO; details[@"rawBodyRecorded"] = @NO;
    details[@"responseNormalization"] = normalization;
    NSMutableDictionary *safeRoot = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"success", @"code"])
        if ([root[key] isKindOfClass:NSNumber.class] && isfinite([root[key] doubleValue])) safeRoot[key] = root[key];
    if (messagesArray) safeRoot[@"data"] = @{@"messages":rows.copy};
    safeRoot[@"mentionsResponseNormalization"] = normalization;
    NSMutableDictionary *serverMessages = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"msg",@"message",@"alertmsg",@"errmsg",@"error_msg",@"errorMessage"]) {
        NSString *text = NWSanitizeServerText(root[key]);
        if (text.length) serverMessages[key] = text;
    }
    if (serverMessages.count) safeRoot[@"sanitizedServerMessages"] = serverMessages.copy;
    return safeRoot.copy;
}

static BOOL NWHistoryArrayName(NSString *name) {
    NSString *lower = name.lowercaseString;
    return [@[@"messages", @"notifications", @"notification", @"items", @"interactions", @"mentions", @"records", @"list"] containsObject:lower];
}

static void NWHistoryWalk(id value, NSString *path, NSUInteger depth, NSMutableArray *rows, NSMutableArray *arrays, NSMutableDictionary *details) {
        if (depth > 5 || [details[@"scannedNodeCount"] unsignedIntegerValue] >= 512) { details[@"projectionTruncated"] = @YES; return; }
        details[@"scannedNodeCount"] = @([details[@"scannedNodeCount"] unsignedIntegerValue] + 1);
        if ([value isKindOfClass:NSDictionary.class]) {
            for (id rawKey in value) {
                if (![rawKey isKindOfClass:NSString.class] || [rawKey length] > 64 || NWRequestSensitiveName(rawKey)) continue;
                NSString *key = rawKey;
                id child = value[key]; NSString *next = path.length ? [path stringByAppendingFormat:@".%@", key] : key;
                if ([child isKindOfClass:NSArray.class] && NWHistoryArrayName(key)) {
                    [arrays addObject:next]; details[@"candidateArrayCount"] = @([details[@"candidateArrayCount"] unsignedIntegerValue] + 1);
                    for (NSDictionary *raw in child) {
                        if (![raw isKindOfClass:NSDictionary.class] || rows.count >= 128) { details[@"invalidOrDroppedRowCount"] = @([details[@"invalidOrDroppedRowCount"] unsignedIntegerValue] + 1); continue; }
                        NSMutableDictionary *row = [NSMutableDictionary dictionary];
                        NSDictionary *main = NWDictionary(raw[@"main_content_info"] ?: raw[@"content_info"] ?: raw[@"content"]);
                        NSDictionary *background = NWDictionary(raw[@"background_info"] ?: raw[@"note_info"]);
                        NSDictionary *user = NWDictionary(raw[@"user_info"] ?: raw[@"user"]);
                        NSDictionary *reference = NWDictionary(raw[@"reference_info"] ?: raw[@"reference"]);
                        NSString *(^safeID)(id) = ^NSString *(id x) { NSString *s = NWRowID(x); return s.length <= 128 ? s : @""; };
                        NSString *recordID = safeID(raw[@"id"] ?: raw[@"message_id"] ?: raw[@"messageId"] ?: raw[@"messageID"] ?: raw[@"notification_id"]);
                        NSString *comment = safeID(raw[@"comment_id"] ?: raw[@"commentId"] ?: main[@"biz_id"]);
                        NSString *note = safeID(raw[@"note_id"] ?: raw[@"noteId"] ?: background[@"biz_id"]);
                        NSString *author = safeID(raw[@"user_id"] ?: raw[@"userId"] ?: user[@"user_id"] ?: user[@"userid"]);
                        NSString *parent = safeID(raw[@"parent_id"] ?: raw[@"parentId"] ?: reference[@"biz_id"]);
                        if (comment.length) row[@"commentID"] = comment;
                        if (note.length) row[@"noteID"] = note;
                        if (author.length) row[@"userID"] = author;
                        if (parent.length) row[@"parentID"] = parent;
                        if (recordID.length) row[@"recordID"] = recordID;
                        NSDictionary *extra = NWExtraDictionaryV33(raw[@"extra_info"], details);
                        NSString *owner = safeID(extra[@"noteUserId"]);
                        if (owner.length) row[@"noteOwnerID"] = owner;
                        row[@"idDoesNotImplyCommentID"] = @YES;
                        if ([raw[@"type"] isKindOfClass:NSNumber.class]) row[@"type"] = raw[@"type"];
                        if ([raw[@"timestamp"] isKindOfClass:NSNumber.class]) row[@"timestamp"] = raw[@"timestamp"];
                        row[@"referencePresent"] = @(reference != nil || parent.length > 0);
                        row[@"completeIdentity"] = @(comment.length > 0 && note.length > 0 && author.length > 0);
                        row[@"sourcePath"] = next; row[@"rawTextRecorded"] = @NO;
                        [rows addObject:row.copy];
                    }
                } else if ([child isKindOfClass:NSDictionary.class]) NWHistoryWalk(child, next, depth + 1, rows, arrays, details);
            }
        }
}

static NSDictionary *NWMessageHistoryProjection(id decoded, NSMutableDictionary *details) {
    NSDictionary *root = NWDictionary(decoded);
    NSMutableArray *rows = [NSMutableArray array]; NSMutableArray *arrays = [NSMutableArray array];
    NWHistoryWalk(root, @"", 0, rows, arrays, details);
    details[@"candidateArrayPaths"] = arrays.copy; details[@"observedRowCount"] = @(rows.count);
    details[@"firstInteractionID"] = rows.firstObject[@"recordID"] ?: @""; details[@"lastInteractionID"] = rows.lastObject[@"recordID"] ?: @"";
    NSMutableArray *interactionIDs = [NSMutableArray array];
    for (NSDictionary *row in rows) if ([row[@"recordID"] length]) [interactionIDs addObject:row[@"recordID"]];
    details[@"interactionIDs"] = interactionIDs.copy;
    details[@"rowScanLimit"] = @128; details[@"completeIdentityRowCount"] = @([[rows filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *r, NSDictionary *_) { return [r[@"completeIdentity"] boolValue]; }]] count]);
    details[@"candidateArrayPresent"] = @(arrays.count > 0); details[@"messageHistorySchemaCandidateOnly"] = @YES;
    details[@"falseChatClassificationAvoided"] = @YES; details[@"completeServerListClaimed"] = @NO; details[@"completePaginationClaimed"] = @NO;
    details[@"projectionTruncated"] = @([details[@"projectionTruncated"] boolValue] || rows.count >= 128);
    NSMutableDictionary *safeRoot = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"success", @"code"]) if ([root[key] isKindOfClass:NSNumber.class]) safeRoot[key] = root[key];
    safeRoot[@"messageHistoryProjection"] = @{@"rows":rows.copy, @"details":details.copy};
    return safeRoot.copy;
}

static void NWHistoryResponsePaging(NSDictionary *container, NSString *path, NSUInteger depth, NSMutableDictionary *values, NSMutableDictionary *presence, NSMutableDictionary *stats) {
    if (!container || depth > 4 || presence.count >= 64) return;
    for (id rawKey in container) {
        if (![rawKey isKindOfClass:NSString.class]) continue;
        NSString *key = rawKey;
        if (!NWHistoryParameterKey(key)) continue;
        NSString *field = [path stringByAppendingFormat:@".%@", key];
        id value = container[key], safe = NWHistorySafeValue(value, key, 0, stats);
        if (safe) values[field] = safe;
        presence[field] = @{@"present":@(value != nil && value != NSNull.null), @"safeValueRecorded":@(safe != nil),
            @"opaqueOrUnsupportedValueBlocked":@(value != NSNull.null && value != nil && !safe)};
    }
    for (NSString *key in @[@"data", @"pagination", @"page_info", @"pageInfo", @"page_context", @"pageContext", @"span"])
        NWHistoryResponsePaging(NWDictionary(container[key]), [path stringByAppendingFormat:@".%@", key], depth + 1, values, presence, stats);
}

@interface XCANetworkObservationV33 ()
@property(nonatomic, copy) NSDictionary *context;
@property(nonatomic, strong) NSMutableArray *observations;
@property(nonatomic, strong) NSMutableArray *commentPaginationObservations;
@property(nonatomic, strong) NSMutableSet *inFlightCaptureIDs;
@property(nonatomic, strong) NSMutableDictionary *inFlightCaptureTimes;
@property(nonatomic) NSUInteger expiredCaptureLeaseCount;
@property(nonatomic) NSUInteger responseRetentionEvictions;
@property(nonatomic) NSUInteger commentPaginationRetentionEvictions;
@property(nonatomic) NSUInteger commentPaginationResponseCount;
@property(nonatomic) NSUInteger commentPaginationTruncatedCount;
@property(nonatomic) NSUInteger commentPaginationValidCursorCount;
@property(nonatomic, strong) NSMutableArray *messageHistoryObservations;
@property(nonatomic) NSUInteger messageHistoryResponseCount;
@property(nonatomic) NSUInteger messageHistoryCandidateResponseCount;
@property(nonatomic) NSUInteger messageHistoryPagingParameterResponseCount;
@property(nonatomic) NSUInteger messageHistoryDistinctCursorCount;
@property(nonatomic) NSUInteger messageHistoryNativeScopeRequestCount;
@property(nonatomic, strong) NSMutableSet *messageHistoryCursorSignatures;
@property(nonatomic) BOOL installed;
@property(nonatomic) NSUInteger candidateReadRoutes;
@property(nonatomic) NSUInteger responseCount;
@property(nonatomic) NSUInteger staleDiscarded;
@property(nonatomic) NSUInteger nilCompletionCount;
@property(nonatomic) NSUInteger delegateDataCount;
@property(nonatomic) BOOL calibrating;
@property(nonatomic, strong) NSMutableArray *requestCatalog;
@property(nonatomic, strong) NSMutableSet *catalogSignatures;
@property(nonatomic, strong) NSMutableDictionary *catalogReasonCounts;
@property(nonatomic, strong) NSMutableDictionary *requestCountsBySource;
@property(nonatomic) NSUInteger allTaskConstructorCount;
@property(nonatomic) NSUInteger xhsRequestCount;
@property(nonatomic) NSUInteger outsideDomainCount;
@property(nonatomic) NSUInteger selectedRouteCapacityDrops;
@property(nonatomic) NSUInteger catalogCapacityDrops;
@property(nonatomic) NSUInteger verifiedProbeRequestCount;
@property(nonatomic) NSUInteger unverifiedRequestOriginCount;
@property(nonatomic) NSUInteger installerScanCount;
@property(nonatomic) NSUInteger scannedClassCount;
@property(nonatomic) NSUInteger sessionCandidateClassCount;
@property(nonatomic) NSUInteger delegateCandidateClassCount;
- (nullable NSMutableDictionary *)captureRequest:(NSURLRequest *)request origin:(NSString *)origin;
- (void)recordNilCompletion;
- (void)recordDelegateData;
- (void)captureResponse:(nullable NSData *)data response:(nullable NSURLResponse *)response error:(nullable NSError *)error context:(NSDictionary *)capture;
- (void)captureResponse:(nullable NSData *)data decodedPayload:(nullable id)decoded
               response:(nullable NSURLResponse *)response error:(nullable NSError *)error context:(NSDictionary *)capture;
@end

static void NWAttachDelegateCapture(id task, NSMutableDictionary *capture) {
    @try {
        if (!capture || ![task isKindOfClass:NSURLSessionTask.class]) return;
        [XCANetworkObservationV33.shared recordNilCompletion];
        capture[@"delegateBuffer"] = [NSMutableData data];
        objc_setAssociatedObject(task, &NWTaskContextKey, capture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *exception) {}
}

static id NWCreateRequestTask(id object, SEL selector, NSURLRequest *request, void (^completion)(NSData *, NSURLResponse *, NSError *)) {
    BOOL nested = NWCreationNested(object); IMP original = NWBeginForward(object, selector);
    if (!original) return nil;
    NSMutableDictionary *capture = nil;
    @try { if (!nested) capture = [XCANetworkObservationV33.shared captureRequest:request origin:NSStringFromSelector(selector)]; }
    @catch (__unused NSException *exception) {}
    void (^forwarded)(NSData *, NSURLResponse *, NSError *) = completion;
    if (capture && completion) {
        forwarded = ^(NSData *data, NSURLResponse *response, NSError *error) {
            @try { [XCANetworkObservationV33.shared captureResponse:data response:response error:error context:capture]; }
            @catch (__unused NSException *exception) {}
            completion(data, response, error);
        };
    }
    @try {
        id task = ((id (*)(id, SEL, id, id))original)(object, selector, request, forwarded);
        if (!completion) NWAttachDelegateCapture(task, capture);
        return task;
    } @finally { NWEndForward(); }
}
static id NWCreateURLTask(id object, SEL selector, NSURL *URL, void (^completion)(NSData *, NSURLResponse *, NSError *)) {
    BOOL nested = NWCreationNested(object); IMP original = NWBeginForward(object, selector);
    if (!original) return nil;
    NSMutableDictionary *capture = nil;
    @try { if (!nested && [URL isKindOfClass:NSURL.class]) capture = [XCANetworkObservationV33.shared captureRequest:[NSURLRequest requestWithURL:URL] origin:NSStringFromSelector(selector)]; }
    @catch (__unused NSException *exception) {}
    void (^forwarded)(NSData *, NSURLResponse *, NSError *) = completion;
    if (capture && completion) forwarded = ^(NSData *data, NSURLResponse *response, NSError *error) {
        @try { [XCANetworkObservationV33.shared captureResponse:data response:response error:error context:capture]; }
        @catch (__unused NSException *exception) {}
        completion(data, response, error);
    };
    @try {
        id task = ((id (*)(id, SEL, id, id))original)(object, selector, URL, forwarded);
        if (!completion) NWAttachDelegateCapture(task, capture);
        return task;
    } @finally { NWEndForward(); }
}
static id NWCreateDelegateRequestTask(id object, SEL selector, NSURLRequest *request) {
    BOOL nested = NWCreationNested(object); IMP original = NWBeginForward(object, selector);
    if (!original) return nil;
    NSMutableDictionary *capture = nil;
    @try { if (!nested) capture = [XCANetworkObservationV33.shared captureRequest:request origin:NSStringFromSelector(selector)]; }
    @catch (__unused NSException *exception) {}
    @try {
        id task = ((id (*)(id, SEL, id))original)(object, selector, request);
        NWAttachDelegateCapture(task, capture);
        return task;
    } @finally { NWEndForward(); }
}
static id NWCreateDelegateURLTask(id object, SEL selector, NSURL *URL) {
    BOOL nested = NWCreationNested(object); IMP original = NWBeginForward(object, selector);
    if (!original) return nil;
    NSMutableDictionary *capture = nil;
    @try { if (!nested && [URL isKindOfClass:NSURL.class]) capture = [XCANetworkObservationV33.shared captureRequest:[NSURLRequest requestWithURL:URL] origin:NSStringFromSelector(selector)]; }
    @catch (__unused NSException *exception) {}
    @try {
        id task = ((id (*)(id, SEL, id))original)(object, selector, URL);
        NWAttachDelegateCapture(task, capture);
        return task;
    } @finally { NWEndForward(); }
}
static void NWDelegateData(id object, SEL selector, NSURLSession *session, NSURLSessionDataTask *task, NSData *data) {
    @try {
        NSMutableDictionary *capture = objc_getAssociatedObject(task, &NWTaskContextKey);
        if (capture && [data isKindOfClass:NSData.class]) @synchronized (capture) {
            [XCANetworkObservationV33.shared recordDelegateData];
            NSMutableData *buffer = capture[@"delegateBuffer"];
            capture[@"receivedResponseByteCount"] = @([capture[@"receivedResponseByteCount"] unsignedLongLongValue] + data.length);
            if (buffer.length + data.length <= NWBodyLimit && ![capture[@"bodyOverLimit"] boolValue]) [buffer appendData:data];
            else { capture[@"bodyOverLimit"] = @YES; [buffer setLength:0]; }
        }
    } @catch (__unused NSException *exception) {}
    IMP original = NWBeginForward(object, selector);
    @try { if (original) ((void (*)(id, SEL, id, id, id))original)(object, selector, session, task, data); }
    @finally { if (original) NWEndForward(); }
}
static void NWDelegateComplete(id object, SEL selector, NSURLSession *session, NSURLSessionTask *task, NSError *error) {
    @try {
        NSMutableDictionary *capture = objc_getAssociatedObject(task, &NWTaskContextKey);
        if (capture) {
            @synchronized (capture) {
                [XCANetworkObservationV33.shared captureResponse:[capture[@"bodyOverLimit"] boolValue] ? nil : [capture[@"delegateBuffer"] copy]
                    response:task.response error:error context:capture];
            }
            objc_setAssociatedObject(task, &NWTaskContextKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } @catch (__unused NSException *exception) {}
    IMP original = NWBeginForward(object, selector);
    @try { if (original) ((void (*)(id, SEL, id, id, id))original)(object, selector, session, task, error); }
    @finally { if (original) NWEndForward(); }
}

@implementation XCANetworkObservationV33
+ (instancetype)shared {
    static XCANetworkObservationV33 *shared; static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; }); return shared;
}
- (instancetype)init {
    if ((self = [super init])) {
        _context = @{}; _observations = [NSMutableArray array]; _requestCatalog = [NSMutableArray array];
        _commentPaginationObservations = [NSMutableArray array]; _inFlightCaptureIDs = [NSMutableSet set];
        _messageHistoryObservations = [NSMutableArray array];
        _messageHistoryCursorSignatures = [NSMutableSet set];
        _inFlightCaptureTimes = [NSMutableDictionary dictionary];
        _catalogSignatures = [NSMutableSet set]; _catalogReasonCounts = [NSMutableDictionary dictionary];
        _requestCountsBySource = [NSMutableDictionary dictionary];
    }
    return self;
}
- (void)install {
    if (!NSThread.isMainThread || !NWProcess()) return;
    self.installed = YES;
    if (!NWOriginals) NWOriginals = [NSMutableDictionary dictionary];
    if (!NWCoverage) NWCoverage = [NSMutableDictionary dictionary];
    self.installerScanCount++;
    self.sessionCandidateClassCount = self.delegateCandidateClassCount = 0;
    unsigned count = 0; Class *classes = objc_copyClassList(&count);
    self.scannedClassCount = count;
    for (unsigned i = 0; i < count; i++) {
        Class cls = classes[i]; BOOL session = cls == NSURLSession.class;
        for (Class ancestor = class_getSuperclass(cls); ancestor; ancestor = class_getSuperclass(ancestor))
            if (ancestor == NSURLSession.class) { session = YES; break; }
        if (session) {
            self.sessionCandidateClassCount++;
            NWHook(cls, @"dataTaskWithRequest:completionHandler:", "@32@0:8@16@?24", (IMP)NWCreateRequestTask);
            NWHook(cls, @"dataTaskWithURL:completionHandler:", "@32@0:8@16@?24", (IMP)NWCreateURLTask);
            NWHook(cls, @"dataTaskWithRequest:", "@24@0:8@16", (IMP)NWCreateDelegateRequestTask);
            NWHook(cls, @"dataTaskWithURL:", "@24@0:8@16", (IMP)NWCreateDelegateURLTask);
        }
        const char *image = class_getImageName(cls);
        NSString *imagePath = image ? [NSString stringWithUTF8String:image] : @"";
        if ([imagePath hasPrefix:[NSBundle.mainBundle.bundlePath stringByAppendingString:@"/"]] &&
            (NWOwnsSelector(cls, NSSelectorFromString(@"URLSession:dataTask:didReceiveData:")) ||
             NWOwnsSelector(cls, NSSelectorFromString(@"URLSession:task:didCompleteWithError:")))) {
            self.delegateCandidateClassCount++;
            NWHook(cls, @"URLSession:dataTask:didReceiveData:", "v40@0:8@16@24@32", (IMP)NWDelegateData);
            NWHook(cls, @"URLSession:task:didCompleteWithError:", "v40@0:8@16@24@32", (IMP)NWDelegateComplete);
        }
    }
    free(classes);
}
- (void)startRun:(NSDictionary *)context {
    if (!NSThread.isMainThread || !NWProcess()) return;
    [self install];
    @synchronized (self) {
        self.context = @{@"runID":NWID(context[@"runID"]), @"accountID":NWID(context[@"accountID"]), @"runStart":context[@"runStart"] ?: @0,
            @"captureGeneration":NSUUID.UUID.UUIDString};
        self.calibrating = context[@"calibrating"] ? [context[@"calibrating"] boolValue] : YES;
        [self.observations removeAllObjects]; self.candidateReadRoutes = self.responseCount = self.staleDiscarded = self.nilCompletionCount = self.delegateDataCount = 0;
        [self.commentPaginationObservations removeAllObjects]; [self.inFlightCaptureIDs removeAllObjects];
        [self.messageHistoryObservations removeAllObjects]; self.messageHistoryResponseCount = self.messageHistoryCandidateResponseCount = self.messageHistoryPagingParameterResponseCount = self.messageHistoryDistinctCursorCount = 0;
        [self.messageHistoryCursorSignatures removeAllObjects]; self.messageHistoryNativeScopeRequestCount = 0;
        [self.inFlightCaptureTimes removeAllObjects]; self.expiredCaptureLeaseCount = 0;
        self.responseRetentionEvictions = self.commentPaginationRetentionEvictions = self.commentPaginationResponseCount = 0;
        self.commentPaginationTruncatedCount = self.commentPaginationValidCursorCount = 0;
        [self.requestCatalog removeAllObjects]; [self.catalogSignatures removeAllObjects]; [self.catalogReasonCounts removeAllObjects];
        [self.requestCountsBySource removeAllObjects];
        self.allTaskConstructorCount = self.xhsRequestCount = self.outsideDomainCount = self.selectedRouteCapacityDrops = self.catalogCapacityDrops = 0;
        self.verifiedProbeRequestCount = self.unverifiedRequestOriginCount = 0;
    }
}
- (void)stopRun { @synchronized (self) { self.context = @{}; [self.inFlightCaptureIDs removeAllObjects]; [self.inFlightCaptureTimes removeAllObjects]; } }
- (NSDictionary *)projectMentionsPayload:(id)rawPayload {
    @try {
        id decoded = rawPayload;
        NSMutableDictionary *details = [NSMutableDictionary dictionary];
        details[@"parseByteLimit"] = @(NWBodyLimit); details[@"parsedBeforeGenericBudget"] = @YES;
        details[@"callerRequestRouteVerificationRequired"] = @YES;
        if ([rawPayload isKindOfClass:NSData.class]) {
            if ([rawPayload length] > NWBodyLimit) return @{};
            decoded = [NSJSONSerialization JSONObjectWithData:rawPayload options:0 error:NULL];
            details[@"parsedByteCount"] = @([rawPayload length]);
        }
        if (![decoded isKindOfClass:NSDictionary.class]) return @{};
        details[@"bodyParsed"] = @YES;
        NSMutableDictionary *projected = [NWMentionsProjection(decoded, details) mutableCopy];
        projected[@"mentionsListProjection"] = details.copy;
        return projected.copy;
    } @catch (__unused NSException *exception) { return @{}; }
}
- (void)recordNilCompletion { @synchronized (self) { self.nilCompletionCount++; } }
- (NSDictionary *)projectCommentListPayload:(id)rawPayload {
    @try {
        id decoded = rawPayload; NSMutableDictionary *details = [NSMutableDictionary dictionary];
        details[@"parseByteLimit"] = @(NWBodyLimit); details[@"parsedBeforeGenericBudget"] = @YES;
        details[@"callerRequestRouteVerificationRequired"] = @YES;
        if ([rawPayload isKindOfClass:NSData.class]) {
            if ([rawPayload length] > NWBodyLimit) return @{};
            decoded = [NSJSONSerialization JSONObjectWithData:rawPayload options:0 error:NULL];
            details[@"parsedByteCount"] = @([rawPayload length]);
        }
        if (![decoded isKindOfClass:NSDictionary.class]) return @{};
        details[@"bodyParsed"] = @YES;
        return NWCommentListProjection(decoded, details);
    } @catch (__unused NSException *exception) { return @{}; }
}
- (NSDictionary *)projectMessageHistoryPayload:(id)rawPayload {
    @try {
        id decoded = rawPayload;
        NSMutableDictionary *details = [NSMutableDictionary dictionary]; details[@"parseByteLimit"] = @(NWBodyLimit); details[@"parsedBeforeGenericBudget"] = @YES;
        if ([rawPayload isKindOfClass:NSData.class]) {
            if ([rawPayload length] > NWBodyLimit) return @{};
            decoded = [NSJSONSerialization JSONObjectWithData:rawPayload options:0 error:NULL]; details[@"parsedByteCount"] = @([rawPayload length]);
        }
        if (![decoded isKindOfClass:NSDictionary.class]) return @{};
        details[@"bodyParsed"] = @YES;
        return NWMessageHistoryProjection(decoded, details);
    } @catch (__unused NSException *exception) { return @{}; }
}
- (void)recordDelegateData { @synchronized (self) { self.delegateDataCount++; } }
- (NSDictionary *)captureExistingHostRequest:(NSURLRequest *)request source:(NSString *)source {
    return [self captureRequest:request origin:source];
}
- (void)observeExistingHostResponseData:(NSData *)data decodedPayload:(id)decoded response:(NSURLResponse *)response
                                 error:(NSError *)error capturedContext:(NSDictionary *)capture {
    [self captureResponse:data decodedPayload:decoded response:response error:error context:capture];
}
- (NSMutableDictionary *)captureRequest:(NSURLRequest *)request origin:(NSString *)origin {
    if (!NWProcess() || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return nil;
    if (XCARuntime.shared.lightweightIntakeEnabled &&
        !XCALightIntakeRouteV33(request.HTTPMethod.UTF8String, request.URL.path.UTF8String)) return nil;
    @synchronized (self) {
        NSString *run = NWID(self.context[@"runID"]), *account = NWID(self.context[@"accountID"]);
        if (!run.length || !account.length || ![account isEqual:NWAccount()] ||
            ![self.context[@"runStart"] isKindOfClass:NSNumber.class] || !isfinite([self.context[@"runStart"] doubleValue]) ||
            [self.context[@"runStart"] doubleValue] <= 0 || NSDate.date.timeIntervalSince1970 < [self.context[@"runStart"] doubleValue]) return nil;
        self.allTaskConstructorCount++;
        NSString *source = NWText(origin, 192);
        self.requestCountsBySource[source] = @([self.requestCountsBySource[source] unsignedIntegerValue] + 1);
        NSDictionary *shape = NWCatalogRequestShape(request);
        if (!shape) { self.outsideDomainCount++; return nil; }
        self.xhsRequestCount++;
        NSString *reason = shape[@"routeSelectionReason"] ?: @"unknown";
        self.catalogReasonCounts[reason] = @([self.catalogReasonCounts[reason] unsignedIntegerValue] + 1);
        if (self.calibrating) {
            NSString *signature = [NSString stringWithFormat:@"%@/%@/%@/%@", shape[@"host"], shape[@"method"], shape[@"path"], shape[@"queryKeyNames"]];
            if (![self.catalogSignatures containsObject:signature]) {
                if (self.requestCatalog.count < NWCatalogLimit) {
                    [self.catalogSignatures addObject:signature];
                    NSMutableDictionary *catalog = [shape mutableCopy];
                    [catalog removeObjectForKey:@"inputIdentityCandidates"];
                    catalog[@"runID"] = run; catalog[@"accountID"] = account;
                    catalog[@"eventSource"] = origin ?: @"NSURLSession";
                    catalog[@"capturedAt"] = @(NSDate.date.timeIntervalSince1970);
                    catalog[@"pluginVersion"] = XCAPluginVersion;
                    catalog[@"catalogOnly"] = @YES;
                    [self.requestCatalog addObject:catalog.copy];
                    [XCAStore.shared appendEvent:@"backend_network_request_catalog_observed" detail:catalog.copy];
                } else self.catalogCapacityDrops++;
            }
        }
        if (![shape[@"responseObservationEligible"] boolValue]) return nil;
        NSTimeInterval leaseNow = NSDate.date.timeIntervalSince1970;
        for (NSString *activeID in self.inFlightCaptureTimes.allKeys.copy) {
            NSTimeInterval started = [self.inFlightCaptureTimes[activeID] doubleValue];
            if (leaseNow >= started && leaseNow - started >= 120.0) {
                [self.inFlightCaptureTimes removeObjectForKey:activeID]; [self.inFlightCaptureIDs removeObject:activeID];
                self.expiredCaptureLeaseCount++;
            }
        }
        if (self.inFlightCaptureIDs.count >= NWTaskLimit) { self.selectedRouteCapacityDrops++; return nil; }
        NSString *captureID = NSUUID.UUID.UUIDString;
        [self.inFlightCaptureIDs addObject:captureID];
        self.inFlightCaptureTimes[captureID] = @(leaseNow);
        self.candidateReadRoutes++;
        NSString *page = NSThread.isMainThread ? (NSStringFromClass(object_getClass(XCATopController())) ?: @"unknown") : @"nonmain_request_origin_page_unavailable";
        NSMutableDictionary *capture = [@{@"runID":run, @"accountID":account, @"capturedAt":@(NSDate.date.timeIntervalSince1970), @"request":shape,
            @"captureID":captureID,
            @"captureGeneration":self.context[@"captureGeneration"] ?: @"",
            @"eventSource":origin ?: @"NSURLSession", @"originPage":page, @"appState":@"active",
            @"pageContextVerified":@(NSThread.isMainThread),
            @"pageContaminated":@([page containsString:@"InteractCommentAndATViewConroller"] || [page containsString:@"XYPFUser"])} mutableCopy];
        NSDictionary *nativePagingScope = NWDictionary(NSThread.currentThread.threadDictionary[@"XCAMessagePagingScopeV33"]);
        NSString *nativePagingOperation = NWID(nativePagingScope[@"operationID"]);
        BOOL nativePagingVerified = [nativePagingScope[@"runID"] isEqual:run] && [nativePagingScope[@"accountID"] isEqual:account] && nativePagingOperation.length > 0;
        NSDictionary *scope = NWDictionary(NSThread.currentThread.threadDictionary[@"XCAHeadlessReadOperationV24"]);
        NSString *operation = NWID(scope[@"operationID"]);
        BOOL verifiedProbe = [scope[@"runID"] isEqual:run] && [scope[@"accountID"] isEqual:account] && operation.length > 0;
        capture[@"pluginReadProbe"] = @(verifiedProbe); capture[@"probeOriginVerified"] = @(verifiedProbe);
        capture[@"pluginRequestedNetwork"] = verifiedProbe ? @YES : NSNull.null;
        capture[@"hostRequestOnly"] = verifiedProbe ? @NO : NSNull.null;
        capture[@"requestInitiator"] = verifiedProbe ? @"plugin_native_read_probe" : @"existing_task_origin_unverified";
        capture[@"thisObserverRequestedNetwork"] = @NO;
        capture[@"nativePagingScopeVerified"] = @(nativePagingVerified);
        if (nativePagingVerified) {
            self.messageHistoryNativeScopeRequestCount++;
            capture[@"nativePagingOperationID"] = nativePagingOperation;
            capture[@"nativePagingFactorySource"] = NWText(nativePagingScope[@"factorySource"] ?: nativePagingScope[@"source"], 128);
            capture[@"nativePagingOwnerClass"] = NWText(nativePagingScope[@"ownerClass"], 192);
            capture[@"nativePagingLoadMoreObserved"] = @([nativePagingScope[@"nativeLoadMoreObserved"] boolValue]);
            capture[@"nativePagingInvocationPage"] = NWText(nativePagingScope[@"originPage"], 192);
            if (!verifiedProbe) {
                capture[@"hostRequestOnly"] = @YES; capture[@"pluginRequestedNetwork"] = @NO;
                capture[@"requestInitiator"] = @"existing_native_message_paging_operation";
            }
        }
        if (verifiedProbe) {
            capture[@"readProbeOperationID"] = operation; capture[@"readProbeBaseline"] = @([scope[@"baseline"] boolValue]);
            if ([scope[@"readMode"] isKindOfClass:NSString.class]) capture[@"readMode"] = NWText(scope[@"readMode"],96);
            capture[@"readProbeInvocationPage"] = NWText(scope[@"originPage"], 192);
            capture[@"readProbeInvocationPageKnown"] = @([scope[@"requestedPageKnown"] boolValue]);
            capture[@"historyReadProbe"] = @([scope[@"historyReadProbe"] boolValue]);
            if (NWPublicInteger(scope[@"historyReadPageIndex"], 0, 1000)) capture[@"historyReadPageIndex"] = scope[@"historyReadPageIndex"];
            if ([scope[@"routePath"] isKindOfClass:NSString.class]) capture[@"historyReadRoutePath"] = NWPathShape(scope[@"routePath"]);
            self.verifiedProbeRequestCount++;
        } else self.unverifiedRequestOriginCount++;
        if (NWExactMentionsRoute(shape)) {
            capture[@"requestFieldPresence"] = NWRequestPresence(request);
            if (self.candidateReadRoutes <= NWCallstackLimit) capture[@"nativeConstructionStack"] = NWNativeCallstack();
            XCANetworkRequestMetadataObserverV33 callback = self.requestMetadataObserved;
            if (callback) { @try { callback(capture.copy); } @catch (__unused NSException *exception) {} }
        }
        else if (nativePagingVerified || NWMessageHistoryRoute(shape)) {
            XCANetworkRequestMetadataObserverV33 callback = self.requestMetadataObserved;
            if (callback) { @try { callback(capture.copy); } @catch (__unused NSException *exception) {} }
        }
        [XCAStore.shared appendEvent:@"backend_network_request_observed" detail:capture.copy];
        return capture;
    }
}
- (void)captureResponse:(NSData *)data response:(NSURLResponse *)response error:(NSError *)error context:(NSDictionary *)capture {
    [self captureResponse:data decodedPayload:nil response:response error:error context:capture];
}
- (void)captureResponse:(NSData *)data decodedPayload:(id)decoded response:(NSURLResponse *)response error:(NSError *)error context:(NSDictionary *)capture {
    @synchronized (self) {
        if ([capture[@"captureID"] isKindOfClass:NSString.class]) {
            [self.inFlightCaptureIDs removeObject:capture[@"captureID"]]; [self.inFlightCaptureTimes removeObjectForKey:capture[@"captureID"]];
        }
        if (![capture[@"runID"] isEqual:self.context[@"runID"]] || ![capture[@"accountID"] isEqual:self.context[@"accountID"]] ||
            ![capture[@"captureGeneration"] isEqual:self.context[@"captureGeneration"]] ||
            ![capture[@"accountID"] isEqual:NWAccount()]) { self.staleDiscarded++; return; }
    }
    NSMutableURLRequest *finalRequest = response.URL ? [NSMutableURLRequest requestWithURL:response.URL] : nil;
    finalRequest.HTTPMethod = capture[@"request"][@"method"] ?: @"GET";
    NSDictionary *finalRoute = finalRequest ? NWRequestShape(finalRequest) : nil;
    BOOL responseRouteVerified = finalRoute != nil;
    BOOL hasRawData = [data isKindOfClass:NSData.class] && data.length > 0;
    BOOL exactMentions = responseRouteVerified && NWExactMentionsRoute(finalRoute) &&
        [finalRoute[@"path"] isEqual:capture[@"request"][@"path"]] && [finalRoute[@"host"] isEqual:capture[@"request"][@"host"]];
    BOOL exactCommentList = responseRouteVerified && NWExactCommentListRoute(finalRoute) && NWExactCommentListRoute(capture[@"request"]);
    BOOL messageHistory = responseRouteVerified && NWMessageHistoryRoute(finalRoute);
    NSDictionary *snapshot = @{};
    if (!exactMentions && !exactCommentList && !messageHistory && responseRouteVerified && hasRawData && data.length <= NWBodyLimit) snapshot = XCAPayloadV9Snapshot(data);
    else if (!exactMentions && !exactCommentList && !messageHistory && responseRouteVerified && !hasRawData &&
        ([decoded isKindOfClass:NSDictionary.class] || [decoded isKindOfClass:NSArray.class])) snapshot = XCAPayloadV9Snapshot(decoded);
    NSUInteger budget = 256; id safe = NWRedact(snapshot[@"decodedFields"], @"", 0, &budget);
    NSDictionary *payload = [safe isKindOfClass:NSDictionary.class] ? safe : @{};
    NSMutableDictionary *projectionMeta = [NSMutableDictionary dictionary];
    BOOL bodyOverLimit = data.length > NWBodyLimit || [capture[@"bodyOverLimit"] boolValue];
    if (exactMentions || exactCommentList || messageHistory) {
        id source = nil; NSError *parseError = nil;
        if (!bodyOverLimit && hasRawData) source = [NSJSONSerialization JSONObjectWithData:data options:0 error:&parseError];
        else if (!bodyOverLimit && !hasRawData && [decoded isKindOfClass:NSDictionary.class]) source = decoded;
        projectionMeta[@"route"] = exactMentions ? [@"GET " stringByAppendingString:finalRoute[@"path"]] : (exactCommentList ? @"GET /api/sns/v5/note/comment/list" : finalRoute[@"path"]);
        projectionMeta[@"parseByteLimit"] = @(NWBodyLimit); projectionMeta[@"parsedByteCount"] = hasRawData && !bodyOverLimit ? @(data.length) : @0;
        projectionMeta[@"parsedBeforeGenericBudget"] = @YES; projectionMeta[@"bodyParsed"] = @(source != nil);
        projectionMeta[@"parseErrorCode"] = parseError ? @(parseError.code) : @0;
        projectionMeta[@"rawBodyRecorded"] = @NO;
        if (source) {
            NSMutableDictionary *projectedPayload = [(exactMentions ? NWMentionsProjection(source, projectionMeta) : (exactCommentList ? NWCommentListProjection(source, projectionMeta) : NWMessageHistoryProjection(source, projectionMeta))) mutableCopy];
            if (exactMentions || exactCommentList) projectedPayload[exactMentions ? @"mentionsListProjection" : @"commentListProjection"] = projectionMeta.copy;
            if (messageHistory) {
                NSMutableDictionary *values = [NSMutableDictionary dictionary], *presence = [NSMutableDictionary dictionary], *stats = [NSMutableDictionary dictionary];
                NWHistoryResponsePaging(NWDictionary(source), @"root", 0, values, presence, stats);
                projectionMeta[@"approvedResponsePagingValues"] = values.copy;
                projectionMeta[@"responsePagingFieldPresence"] = presence.copy;
                projectionMeta[@"responsePagingStatistics"] = stats.copy;
                NSDictionary *history = exactMentions || exactCommentList ? NWMessageHistoryProjection(source, [NSMutableDictionary dictionary]) : projectedPayload;
                if (history[@"messageHistoryProjection"]) projectedPayload[@"messageHistoryProjection"] = history[@"messageHistoryProjection"];
            }
            payload = projectedPayload.copy;
        } else {
            projectionMeta[@"projectionTruncated"] = @YES;
            projectionMeta[@"projectionTruncationReason"] = bodyOverLimit ? @"body_byte_limit" : (parseError ? @"invalid_json" : @"no_usable_response_body");
            projectionMeta[@"completeServerListClaimed"] = @NO; projectionMeta[@"completePaginationClaimed"] = @NO;
        }
        snapshot = @{@"parsed":@(source != nil), @"truncated":projectionMeta[@"projectionTruncated"] ?: @YES};
    }
    XCANetworkPayloadObserverV33 observer = nil; NSDictionary *metadata = nil;
    @synchronized (self) {
        BOOL current = [capture[@"runID"] isEqual:self.context[@"runID"]] && [capture[@"accountID"] isEqual:self.context[@"accountID"]] &&
            [capture[@"captureGeneration"] isEqual:self.context[@"captureGeneration"]] &&
            [capture[@"accountID"] isEqual:NWAccount()];
        if (!current) { self.staleDiscarded++; return; }
        self.responseCount++;
        NSMutableDictionary *record = [capture mutableCopy]; [record removeObjectForKey:@"delegateBuffer"];
        record[@"pluginVersion"] = XCAPluginVersion; record[@"responseAt"] = @(NSDate.date.timeIntervalSince1970);
        record[@"responseByteCount"] = capture[@"receivedResponseByteCount"] ?: @(data.length); record[@"responseBodyOverLimit"] = @(bodyOverLimit);
        record[@"finalResponseReadRouteVerified"] = @(responseRouteVerified);
        if (finalRoute) record[@"finalResponseRoute"] = finalRoute;
        record[@"bodyParsed"] = snapshot[@"parsed"] ?: @NO; record[@"bodyParseTruncated"] = snapshot[@"truncated"] ?: @NO;
        record[@"payloadSource"] = hasRawData ? @"host_response_data_argument" : @"host_already_decoded_result";
        record[@"payloadIdentityJoinedWithRequest"] = @NO;
        record[@"errorPresent"] = @(error != nil); record[@"errorCode"] = error ? @(error.code) : @0;
        record[@"statusCode"] = [response isKindOfClass:NSHTTPURLResponse.class] ? @([(NSHTTPURLResponse *)response statusCode]) : @0;
        record[@"hostRequestOnly"] = capture[@"hostRequestOnly"] ?: NSNull.null;
        record[@"pluginRequestedNetwork"] = capture[@"pluginRequestedNetwork"] ?: NSNull.null;
        record[@"headersRecorded"] = @NO; record[@"rawBodyRecorded"] = @NO;
        record[@"redactedPayload"] = payload;
        record[@"exactMentionsRouteProjection"] = @(exactMentions);
        record[@"exactCommentListRouteProjection"] = @(exactCommentList);
        record[@"messageHistoryRouteProjection"] = @(messageHistory);
        if (messageHistory) record[@"messageHistoryRequestParameters"] = capture[@"request"][@"messageHistoryRequestParameters"] ?: @{};
        if (projectionMeta.count) {
            record[exactMentions ? @"mentionsListProjection" : (exactCommentList ? @"commentListProjection" : @"messageHistoryProjectionMetadata")] = projectionMeta.copy;
        }
        metadata = record.copy;
        if (self.observations.count >= NWObservationLimit) { [self.observations removeObjectAtIndex:0]; self.responseRetentionEvictions++; }
        [self.observations addObject:metadata];
        if (exactCommentList) {
            self.commentPaginationResponseCount++;
            if ([projectionMeta[@"projectionTruncated"] boolValue]) self.commentPaginationTruncatedCount++;
            if ([projectionMeta[@"responseCursorValid"] boolValue]) self.commentPaginationValidCursorCount++;
            if (self.commentPaginationObservations.count >= NWObservationLimit) { [self.commentPaginationObservations removeObjectAtIndex:0]; self.commentPaginationRetentionEvictions++; }
            [self.commentPaginationObservations addObject:metadata];
        }
        if (messageHistory) {
            self.messageHistoryResponseCount++;
            if ([projectionMeta[@"candidateArrayPresent"] boolValue]) self.messageHistoryCandidateResponseCount++;
            if ([capture[@"request"][@"messageHistoryRequestParameters"][@"approvedQuery"] count] > 0 || [capture[@"request"][@"messageHistoryRequestParameters"][@"approvedReadBody"] count] > 0) self.messageHistoryPagingParameterResponseCount++;
            NSMutableDictionary *position = [NSMutableDictionary dictionary];
            for (NSString *key in capture[@"request"][@"messageHistoryRequestParameters"][@"approvedQuery"]) {
                NSString *normalized = [key.lowercaseString stringByReplacingOccurrencesOfString:@"_" withString:@""];
                if ([@[@"cursor", @"nextcursor", @"lastid", @"startid", @"start", @"end", @"lasttime", @"page", @"offset", @"pagecontext"] containsObject:normalized]) position[key] = capture[@"request"][@"messageHistoryRequestParameters"][@"approvedQuery"][key];
            }
            if (position.count && self.messageHistoryCursorSignatures.count < 128) {
                NSData *bytes = [NSJSONSerialization dataWithJSONObject:position options:NSJSONWritingSortedKeys error:NULL];
                NSString *signature = bytes ? [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding] : nil;
                if (signature) [self.messageHistoryCursorSignatures addObject:[NSString stringWithFormat:@"%@/%@/%@", capture[@"request"][@"host"], capture[@"request"][@"path"], signature]];
            }
            self.messageHistoryDistinctCursorCount = self.messageHistoryCursorSignatures.count;
            if (self.messageHistoryObservations.count >= NWObservationLimit) [self.messageHistoryObservations removeObjectAtIndex:0];
            [self.messageHistoryObservations addObject:metadata];
        }
        observer = self.payloadObserved;
    }
    [XCAStore.shared appendEvent:@"backend_network_response_observed" detail:metadata];
    if (observer && payload.count) {
        void (^deliver)(void) = ^{
            @synchronized (self) {
                BOOL current = [metadata[@"runID"] isEqual:self.context[@"runID"]] &&
                    [metadata[@"accountID"] isEqual:self.context[@"accountID"]] &&
                    [metadata[@"captureGeneration"] isEqual:self.context[@"captureGeneration"]] &&
                    [metadata[@"accountID"] isEqual:NWAccount()];
                if (!current) { self.staleDiscarded++; return; }
            }
            observer(payload, metadata);
        };
        if (NSThread.isMainThread) deliver(); else dispatch_async(dispatch_get_main_queue(), deliver);
    }
}
- (NSDictionary *)diagnostics {
    @synchronized (self) {
        NSMutableDictionary *coverageCounts = [NSMutableDictionary dictionary];
        for (NSString *state in NWCoverage.allValues)
            coverageCounts[state] = @([coverageCounts[state] unsignedIntegerValue] + 1);
        return @{@"mode":@"XHS_real_request_route_calibration_v33", @"installed":@(self.installed), @"activeRun":self.context ?: @{},
            @"selectedCandidateReadRouteCount":@(self.candidateReadRoutes), @"responseCount":@(self.responseCount), @"staleResponseDiscardedCount":@(self.staleDiscarded),
            @"nilCompletionCount":@(self.nilCompletionCount), @"delegateDataCount":@(self.delegateDataCount),
            @"callbackCoverage":NWCoverage.copy ?: @{}, @"observations":self.observations.copy, @"taskCapacity":@(NWTaskLimit),
            @"retainedResponseCapacity":@(NWObservationLimit),
            @"responseRetentionIsRolling":@YES, @"responseRetentionEvictionCount":@(self.responseRetentionEvictions),
            @"inFlightCaptureCount":@(self.inFlightCaptureIDs.count), @"taskCapacityIsConcurrentOnly":@YES,
            @"captureLeaseSeconds":@120, @"expiredCaptureLeaseCount":@(self.expiredCaptureLeaseCount),
            @"captureLeaseExpiresMetadataOnly":@YES, @"captureGenerationRejectsPriorWindowCallbacks":@YES,
            @"payloadObserverDeliveredOnMainWithGenerationRecheck":@YES,
            @"lifetimeSelectedRouteCutoffRemoved":@YES,
            @"commentPaginationObservations":self.commentPaginationObservations.copy,
            @"commentPaginationResponseCount":@(self.commentPaginationResponseCount),
            @"commentPaginationTruncatedResponseCount":@(self.commentPaginationTruncatedCount),
            @"commentPaginationValidCursorResponseCount":@(self.commentPaginationValidCursorCount),
            @"commentPaginationRetentionEvictionCount":@(self.commentPaginationRetentionEvictions),
            @"commentPaginationActiveRequestInvoked":@NO, @"completeCommentPaginationClaimed":@NO,
            @"messagePagingObservations":self.messageHistoryObservations.copy,
            @"messageHistoryResponseCount":@(self.messageHistoryResponseCount),
            @"messageHistoryCandidateResponseCount":@(self.messageHistoryCandidateResponseCount),
            @"messageHistoryPagingParameterResponseCount":@(self.messageHistoryPagingParameterResponseCount),
            @"differentCursorObservationsCount":@(self.messageHistoryDistinctCursorCount),
            @"differentCursorCountIsBoundedBy128":@YES,
            @"messagePagingCountsAreObservedCallbacksOnly":@YES,
            @"messageHistoryNativeScopeRequestCount":@(self.messageHistoryNativeScopeRequestCount),
            @"messageHistoryRouteIsPassiveOnly":@YES,
            @"messageHistoryNeverReplayedOrNavigated":@YES,
            @"messageHistoryDoesNotClaimCompleteCoverage":@YES,
            @"installerCoverageUntruncated":NWCoverage.copy ?: @{}, @"calibrating":@(self.calibrating),
            @"installerCoverageCounts":coverageCounts.copy,
            @"installerScanCount":@(self.installerScanCount), @"installerLastScannedClassCount":@(self.scannedClassCount),
            @"sessionCandidateClassCount":@(self.sessionCandidateClassCount), @"delegateCandidateClassCount":@(self.delegateCandidateClassCount),
            @"allTaskConstructorCount":@(self.allTaskConstructorCount), @"xhsRequestCount":@(self.xhsRequestCount),
            @"requestObservationCountsBySource":self.requestCountsBySource.copy, @"countsAreNotUniqueHTTPRequests":@YES,
            @"nonXHSOrUnsupportedURLCount":@(self.outsideDomainCount), @"requestCatalog":self.requestCatalog.copy,
            @"requestCatalogCount":@(self.requestCatalog.count),
            @"requestCatalogReasonCounts":self.catalogReasonCounts.copy, @"requestCatalogCapacity":@(NWCatalogLimit),
            @"requestCatalogCapacityDropCount":@(self.catalogCapacityDrops), @"selectedRouteCapacityDropCount":@(self.selectedRouteCapacityDrops),
            @"catalogCannotConsumeSelectedResponseBudget":@YES,
            @"responseBodyLimit":@(NWBodyLimit), @"noObservedHostReadRequest":@(self.candidateReadRoutes == 0),
            @"captureGETHEADAndExplicitReadPOST":@YES, @"postReadIntentIsPassiveCandidateOnly":@YES,
            @"replaySafetyClaimed":@NO, @"pluginRequestedNetwork":NSNull.null, @"thisObserverRequestedNetwork":@NO,
            @"verifiedProbeRequestCount":@(self.verifiedProbeRequestCount), @"unverifiedRequestOriginCount":@(self.unverifiedRequestOriginCount),
            @"asynchronousRequestOriginNotInferred":@YES, @"taskResumeInvoked":@NO,
            @"taskCancelInvoked":@NO, @"navigationInvoked":@NO, @"followOrSendInvoked":@NO,
            @"requestHeadersRecorded":@NO, @"requestQueryValuesRecorded":@NO, @"liveTaskRetention":@NO};
    }
}
@end
