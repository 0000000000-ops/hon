#import "XCANetworkObservationV25.h"
#import "XCAPayloadV9.h"
#import "XCARuntime.h"
#import "XCAStore.h"
#import "XCAVersion.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>
#import <math.h>
#import <execinfo.h>
#import <dlfcn.h>
#import <stdint.h>

static const NSUInteger NWBodyLimit = 256 * 1024;
static const NSUInteger NWTaskLimit = 128;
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
        if ([@[@"list", @"detail", @"details", @"query", @"fetch", @"get", @"search", @"unread", @"count", @"counts", @"history", @"inbox", @"notification_list", @"comment_list", @"message_list", @"interact_list"] containsObject:segment]) explicitRead = YES;
    }
    BOOL route = NO;
    for (NSString *term in @[@"message", @"comment", @"interact", @"notification", @"mention"])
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
    return @{@"host":parts.host.lowercaseString ?: @"", @"path":path, @"method":method, @"queryKeyNames":keys.copy,
        @"inputIdentityCandidates":identities.copy, @"inputAliasConflict":@(conflict), @"inputClassificationProof":@NO,
        @"queryValuesRecorded":@NO, @"headersRecorded":@NO, @"cookiesRecorded":@NO, @"requestBodyRecorded":@NO,
        @"responseObservationEligible":@(eligible), @"routeSelectionReason":reason,
        @"passiveReadRouteCandidateOnly":@YES, @"replaySafetyClaimed":@NO, @"pathRedacted":@YES};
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
    return [route[@"method"] isEqual:@"GET"] && [route[@"path"] isEqual:@"/api/sns/v3/message/you/mentions"] && NWHost(route[@"host"]);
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
    NSDictionary *root = NWDictionary(decoded), *container = NWDictionary(root[@"data"]);
    id rawMessages = container[@"messages"];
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
        NSDictionary *extra = NWDictionary(raw[@"extra_info"]);
        if (extra) {
            NSMutableDictionary *entry = [NSMutableDictionary dictionary];
            NWCopyIdentity(entry, extra, @"noteUserId"); NWCopyIdentity(entry, extra, @"noteId"); row[@"extra_info"] = entry.copy;
            NWIncrement(fieldCounts, @"extra_info.noteUserId", entry[@"noteUserId"] != nil);
            NWIncrement(fieldCounts, @"extra_info.noteId", entry[@"noteId"] != nil);
        } else if (raw[@"extra_info"]) row[@"extra_info"] = raw[@"extra_info"] == NSNull.null ? NSNull.null : @{@"v25UnexpectedFieldType":@YES};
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
    NWObservePagination(container, @"data", cursorNames, cursorValues, cursorPresence);
    for (NSString *key in @[@"pagination", @"page_info", @"pageInfo"]) {
        NSDictionary *page = NWDictionary(container[key]);
        if (page) NWObservePagination(page, [@"data." stringByAppendingString:key], cursorNames, cursorValues, cursorPresence);
    }
    BOOL truncated = messages.count > NWMentionsRowLimit || invalidRows > 0;
    details[@"sourceRowCount"] = @(messages.count); details[@"observedRowCount"] = @(rows.count);
    details[@"rowScanLimit"] = @(NWMentionsRowLimit); details[@"messagesArrayPresent"] = @(messagesArray);
    details[@"schemaFailure"] = @(!messagesArray);
    details[@"invalidRowCount"] = @(invalidRows); details[@"projectionTruncated"] = @(truncated);
    details[@"projectionTruncationReason"] = !messagesArray ? @"messages_not_array" : (messages.count > NWMentionsRowLimit ? @"row_limit" : (invalidRows ? @"invalid_row_type" : @"none"));
    details[@"fieldPresenceCounts"] = fieldCounts.copy; details[@"cursorKeyNames"] = cursorNames.copy;
    details[@"cursorValues"] = cursorValues.copy; details[@"cursorValuePresence"] = cursorPresence.copy;
    details[@"completeServerListClaimed"] = @NO; details[@"completePaginationClaimed"] = @NO;
    details[@"fieldCountsCoverRetainedRowsOnly"] = @YES;
    details[@"countsCoverObservedResponseOnly"] = @YES; details[@"rawTextRecorded"] = @NO; details[@"rawBodyRecorded"] = @NO;
    NSMutableDictionary *safeRoot = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"success", @"code"])
        if ([root[key] isKindOfClass:NSNumber.class] && isfinite([root[key] doubleValue])) safeRoot[key] = root[key];
    if (messagesArray) safeRoot[@"data"] = @{@"messages":rows.copy};
    NSMutableDictionary *serverMessages = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"msg",@"message",@"alertmsg",@"errmsg",@"error_msg",@"errorMessage"]) {
        NSString *text = NWSanitizeServerText(root[key]);
        if (text.length) serverMessages[key] = text;
    }
    if (serverMessages.count) safeRoot[@"sanitizedServerMessages"] = serverMessages.copy;
    return safeRoot.copy;
}

@interface XCANetworkObservationV25 ()
@property(nonatomic, copy) NSDictionary *context;
@property(nonatomic, strong) NSMutableArray *observations;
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
        [XCANetworkObservationV25.shared recordNilCompletion];
        capture[@"delegateBuffer"] = [NSMutableData data];
        objc_setAssociatedObject(task, &NWTaskContextKey, capture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *exception) {}
}

static id NWCreateRequestTask(id object, SEL selector, NSURLRequest *request, void (^completion)(NSData *, NSURLResponse *, NSError *)) {
    BOOL nested = NWCreationNested(object); IMP original = NWBeginForward(object, selector);
    if (!original) return nil;
    NSMutableDictionary *capture = nil;
    @try { if (!nested) capture = [XCANetworkObservationV25.shared captureRequest:request origin:NSStringFromSelector(selector)]; }
    @catch (__unused NSException *exception) {}
    void (^forwarded)(NSData *, NSURLResponse *, NSError *) = completion;
    if (capture && completion) {
        forwarded = ^(NSData *data, NSURLResponse *response, NSError *error) {
            @try { [XCANetworkObservationV25.shared captureResponse:data response:response error:error context:capture]; }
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
    @try { if (!nested && [URL isKindOfClass:NSURL.class]) capture = [XCANetworkObservationV25.shared captureRequest:[NSURLRequest requestWithURL:URL] origin:NSStringFromSelector(selector)]; }
    @catch (__unused NSException *exception) {}
    void (^forwarded)(NSData *, NSURLResponse *, NSError *) = completion;
    if (capture && completion) forwarded = ^(NSData *data, NSURLResponse *response, NSError *error) {
        @try { [XCANetworkObservationV25.shared captureResponse:data response:response error:error context:capture]; }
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
    @try { if (!nested) capture = [XCANetworkObservationV25.shared captureRequest:request origin:NSStringFromSelector(selector)]; }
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
    @try { if (!nested && [URL isKindOfClass:NSURL.class]) capture = [XCANetworkObservationV25.shared captureRequest:[NSURLRequest requestWithURL:URL] origin:NSStringFromSelector(selector)]; }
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
            [XCANetworkObservationV25.shared recordDelegateData];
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
                [XCANetworkObservationV25.shared captureResponse:[capture[@"bodyOverLimit"] boolValue] ? nil : [capture[@"delegateBuffer"] copy]
                    response:task.response error:error context:capture];
            }
            objc_setAssociatedObject(task, &NWTaskContextKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } @catch (__unused NSException *exception) {}
    IMP original = NWBeginForward(object, selector);
    @try { if (original) ((void (*)(id, SEL, id, id, id))original)(object, selector, session, task, error); }
    @finally { if (original) NWEndForward(); }
}

@implementation XCANetworkObservationV25
+ (instancetype)shared {
    static XCANetworkObservationV25 *shared; static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; }); return shared;
}
- (instancetype)init {
    if ((self = [super init])) {
        _context = @{}; _observations = [NSMutableArray array]; _requestCatalog = [NSMutableArray array];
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
        self.context = @{@"runID":NWID(context[@"runID"]), @"accountID":NWID(context[@"accountID"]), @"runStart":context[@"runStart"] ?: @0};
        self.calibrating = context[@"calibrating"] ? [context[@"calibrating"] boolValue] : YES;
        [self.observations removeAllObjects]; self.candidateReadRoutes = self.responseCount = self.staleDiscarded = self.nilCompletionCount = self.delegateDataCount = 0;
        [self.requestCatalog removeAllObjects]; [self.catalogSignatures removeAllObjects]; [self.catalogReasonCounts removeAllObjects];
        [self.requestCountsBySource removeAllObjects];
        self.allTaskConstructorCount = self.xhsRequestCount = self.outsideDomainCount = self.selectedRouteCapacityDrops = self.catalogCapacityDrops = 0;
        self.verifiedProbeRequestCount = self.unverifiedRequestOriginCount = 0;
    }
}
- (void)stopRun { @synchronized (self) { self.context = @{}; } }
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
        if (self.candidateReadRoutes >= NWTaskLimit) { self.selectedRouteCapacityDrops++; return nil; }
        self.candidateReadRoutes++;
        NSString *page = NSThread.isMainThread ? (NSStringFromClass(object_getClass(XCATopController())) ?: @"unknown") : @"nonmain_request_origin_page_unavailable";
        NSMutableDictionary *capture = [@{@"runID":run, @"accountID":account, @"capturedAt":@(NSDate.date.timeIntervalSince1970), @"request":shape,
            @"eventSource":origin ?: @"NSURLSession", @"originPage":page, @"appState":@"active",
            @"pageContextVerified":@(NSThread.isMainThread),
            @"pageContaminated":@([page containsString:@"InteractCommentAndATViewConroller"] || [page containsString:@"XYPFUser"])} mutableCopy];
        NSDictionary *scope = NWDictionary(NSThread.currentThread.threadDictionary[@"XCAHeadlessReadOperationV24"]);
        NSString *operation = NWID(scope[@"operationID"]);
        BOOL verifiedProbe = [scope[@"runID"] isEqual:run] && [scope[@"accountID"] isEqual:account] && operation.length > 0;
        capture[@"pluginReadProbe"] = @(verifiedProbe); capture[@"probeOriginVerified"] = @(verifiedProbe);
        capture[@"pluginRequestedNetwork"] = verifiedProbe ? @YES : NSNull.null;
        capture[@"hostRequestOnly"] = verifiedProbe ? @NO : NSNull.null;
        capture[@"requestInitiator"] = verifiedProbe ? @"plugin_native_read_probe" : @"existing_task_origin_unverified";
        capture[@"thisObserverRequestedNetwork"] = @NO;
        if (verifiedProbe) {
            capture[@"readProbeOperationID"] = operation; capture[@"readProbeBaseline"] = @([scope[@"baseline"] boolValue]);
            if ([scope[@"readMode"] isKindOfClass:NSString.class]) capture[@"readMode"] = NWText(scope[@"readMode"],96);
            capture[@"readProbeInvocationPage"] = NWText(scope[@"originPage"], 192);
            capture[@"readProbeInvocationPageKnown"] = @([scope[@"requestedPageKnown"] boolValue]);
            self.verifiedProbeRequestCount++;
        } else self.unverifiedRequestOriginCount++;
        if (NWExactMentionsRoute(shape)) {
            capture[@"requestFieldPresence"] = NWRequestPresence(request);
            if (self.candidateReadRoutes <= NWCallstackLimit) capture[@"nativeConstructionStack"] = NWNativeCallstack();
            XCANetworkRequestMetadataObserverV25 callback = self.requestMetadataObserved;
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
        if (![capture[@"runID"] isEqual:self.context[@"runID"]] || ![capture[@"accountID"] isEqual:self.context[@"accountID"]] ||
            ![capture[@"accountID"] isEqual:NWAccount()]) { self.staleDiscarded++; return; }
    }
    NSMutableURLRequest *finalRequest = response.URL ? [NSMutableURLRequest requestWithURL:response.URL] : nil;
    finalRequest.HTTPMethod = capture[@"request"][@"method"] ?: @"GET";
    NSDictionary *finalRoute = finalRequest ? NWRequestShape(finalRequest) : nil;
    BOOL responseRouteVerified = finalRoute != nil;
    BOOL hasRawData = [data isKindOfClass:NSData.class] && data.length > 0;
    BOOL exactMentions = responseRouteVerified && NWExactMentionsRoute(finalRoute);
    NSDictionary *snapshot = @{};
    if (!exactMentions && responseRouteVerified && hasRawData && data.length <= NWBodyLimit) snapshot = XCAPayloadV9Snapshot(data);
    else if (!exactMentions && responseRouteVerified && !hasRawData &&
        ([decoded isKindOfClass:NSDictionary.class] || [decoded isKindOfClass:NSArray.class])) snapshot = XCAPayloadV9Snapshot(decoded);
    NSUInteger budget = 256; id safe = NWRedact(snapshot[@"decodedFields"], @"", 0, &budget);
    NSDictionary *payload = [safe isKindOfClass:NSDictionary.class] ? safe : @{};
    NSMutableDictionary *projectionMeta = [NSMutableDictionary dictionary];
    BOOL bodyOverLimit = data.length > NWBodyLimit || [capture[@"bodyOverLimit"] boolValue];
    if (exactMentions) {
        id source = nil; NSError *parseError = nil;
        if (!bodyOverLimit && hasRawData) source = [NSJSONSerialization JSONObjectWithData:data options:0 error:&parseError];
        else if (!bodyOverLimit && !hasRawData && [decoded isKindOfClass:NSDictionary.class]) source = decoded;
        projectionMeta[@"route"] = @"GET /api/sns/v3/message/you/mentions";
        projectionMeta[@"parseByteLimit"] = @(NWBodyLimit); projectionMeta[@"parsedByteCount"] = hasRawData && !bodyOverLimit ? @(data.length) : @0;
        projectionMeta[@"parsedBeforeGenericBudget"] = @YES; projectionMeta[@"bodyParsed"] = @(source != nil);
        projectionMeta[@"parseErrorCode"] = parseError ? @(parseError.code) : @0;
        projectionMeta[@"rawBodyRecorded"] = @NO;
        if (source) {
            NSMutableDictionary *projectedPayload = [NWMentionsProjection(source, projectionMeta) mutableCopy];
            projectedPayload[@"mentionsListProjection"] = projectionMeta.copy;
            payload = projectedPayload.copy;
        } else {
            projectionMeta[@"projectionTruncated"] = @YES;
            projectionMeta[@"projectionTruncationReason"] = bodyOverLimit ? @"body_byte_limit" : (parseError ? @"invalid_json" : @"no_usable_response_body");
            projectionMeta[@"completeServerListClaimed"] = @NO; projectionMeta[@"completePaginationClaimed"] = @NO;
        }
        snapshot = @{@"parsed":@(source != nil), @"truncated":projectionMeta[@"projectionTruncated"] ?: @YES};
    }
    XCANetworkPayloadObserverV25 observer = nil; NSDictionary *metadata = nil;
    @synchronized (self) {
        BOOL current = [capture[@"runID"] isEqual:self.context[@"runID"]] && [capture[@"accountID"] isEqual:self.context[@"accountID"]] &&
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
        if (projectionMeta.count) {
            record[@"mentionsListProjection"] = projectionMeta.copy;
        }
        metadata = record.copy;
        if (self.observations.count < NWTaskLimit) [self.observations addObject:metadata];
        observer = self.payloadObserved;
    }
    [XCAStore.shared appendEvent:@"backend_network_response_observed" detail:metadata];
    if (observer && payload.count) observer(payload, metadata);
}
- (NSDictionary *)diagnostics {
    @synchronized (self) {
        NSMutableDictionary *coverageCounts = [NSMutableDictionary dictionary];
        for (NSString *state in NWCoverage.allValues)
            coverageCounts[state] = @([coverageCounts[state] unsignedIntegerValue] + 1);
        return @{@"mode":@"XHS_real_request_route_calibration_v25", @"installed":@(self.installed), @"activeRun":self.context ?: @{},
            @"selectedCandidateReadRouteCount":@(self.candidateReadRoutes), @"responseCount":@(self.responseCount), @"staleResponseDiscardedCount":@(self.staleDiscarded),
            @"nilCompletionCount":@(self.nilCompletionCount), @"delegateDataCount":@(self.delegateDataCount),
            @"callbackCoverage":NWCoverage.copy ?: @{}, @"observations":self.observations.copy, @"taskCapacity":@(NWTaskLimit),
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
