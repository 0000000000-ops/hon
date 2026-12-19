#import "XCAPayloadV9.h"
#import <objc/runtime.h>

static const NSUInteger XCAPayloadV9MaxBytes = 256 * 1024;
static const NSUInteger XCAPayloadV9MaxDepth = 6;
static const NSUInteger XCAPayloadV9MaxNodes = 256;
static const NSUInteger XCAPayloadV9MaxDictionaryFields = 64;
static const NSUInteger XCAPayloadV9MaxArrayItems = 64;
static const NSUInteger XCAPayloadV9MaxString = 512;

static BOOL XCAPayloadV9SensitiveKey(NSString *key) {
    NSString *lower = key.lowercaseString;
    BOOL author = [lower isEqualToString:@"author"] || [lower isEqualToString:@"authorid"] ||
        [lower isEqualToString:@"author_id"] || [lower isEqualToString:@"noteauthorid"] || [lower isEqualToString:@"note_author_id"];
    if (author) return NO;
    for (NSString *part in @[@"auth", @"token", @"cookie", @"phone", @"mobile", @"password", @"secret", @"device", @"session", @"credential", @"signature", @"apikey", @"api_key", @"api-key"]) {
        if ([lower containsString:part]) return YES;
    }
    return NO;
}

static NSString *XCAPayloadV9String(NSString *value, BOOL *truncated) {
    if (value.length <= XCAPayloadV9MaxString) return value;
    if (truncated) *truncated = YES;
    NSRange boundary = [value rangeOfComposedCharacterSequenceAtIndex:XCAPayloadV9MaxString];
    return [value substringToIndex:boundary.location];
}

static id XCAPayloadV9Bound(id value, NSUInteger depth, NSUInteger *nodes, BOOL *truncated) {
    if (!*nodes) { if (truncated) *truncated = YES; return nil; }
    if (depth > XCAPayloadV9MaxDepth) { if (truncated) *truncated = YES; return @"[深度已限制]"; }
    (*nodes)--;
    if (value == NSNull.null) return @{ @"jsonNull":@YES };
    if ([value isKindOfClass:NSString.class]) return XCAPayloadV9String(value, truncated);
    if ([value isKindOfClass:NSNumber.class]) return value;
    if ([value isKindOfClass:NSArray.class]) {
        NSArray *array = value;
        NSMutableArray *result = [NSMutableArray arrayWithCapacity:MIN(array.count, XCAPayloadV9MaxArrayItems)];
        NSUInteger count = MIN(array.count, XCAPayloadV9MaxArrayItems);
        if (array.count > count && truncated) *truncated = YES;
        for (NSUInteger i = 0; i < count; i++) {
            id item = XCAPayloadV9Bound(array[i], depth + 1, nodes, truncated);
            if (item) [result addObject:item];
            if (!*nodes) break;
        }
        return [result copy];
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        NSDictionary *dict = value;
        NSMutableDictionary *result = [NSMutableDictionary dictionaryWithCapacity:MIN(dict.count, XCAPayloadV9MaxDictionaryFields)];
        NSUInteger count = 0;
        for (id rawKey in dict) {
            if (count++ >= XCAPayloadV9MaxDictionaryFields) { if (truncated) *truncated = YES; break; }
            if (![rawKey isKindOfClass:NSString.class] || [(NSString *)rawKey length] > 128) { if (truncated) *truncated = YES; continue; }
            NSString *key = (NSString *)rawKey;
            id safe = XCAPayloadV9SensitiveKey(key) ? @"[已隐藏]" : XCAPayloadV9Bound(dict[key], depth + 1, nodes, truncated);
            if (safe) result[key] = safe;
            if (!*nodes) break;
        }
        return [result copy];
    }
    if (truncated) *truncated = YES;
    return nil;
}

NSDictionary *XCAPayloadV9Snapshot(id serialized) {
    NSMutableDictionary *output = [NSMutableDictionary dictionary];
    if ([serialized isKindOfClass:NSDictionary.class] || [serialized isKindOfClass:NSArray.class]) {
        BOOL truncated = NO; NSUInteger nodes = XCAPayloadV9MaxNodes;
        id bounded = XCAPayloadV9Bound(serialized, 0, &nodes, &truncated);
        output[@"originalType"] = [serialized isKindOfClass:NSDictionary.class] ? @"NSDictionary" : @"NSArray";
        output[@"parsedAs"] = [serialized isKindOfClass:NSDictionary.class] ? @"json_object" : @"json_array";
        output[@"parsed"] = @YES;
        if (bounded) output[@"decodedFields"] = bounded;
        if (truncated || !nodes) output[@"truncated"] = @YES;
        return output.copy;
    }
    NSData *data = nil;
    NSString *text = nil;
    if ([serialized isKindOfClass:NSData.class]) {
        data = serialized;
        output[@"originalType"] = @"NSData";
    } else if ([serialized isKindOfClass:NSString.class]) {
        text = serialized;
        output[@"originalType"] = @"NSString";
        output[@"charLength"] = @(text.length);
        NSUInteger utf8Length = [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        output[@"utf8Length"] = @(utf8Length);
        if (utf8Length > XCAPayloadV9MaxBytes) {
            output[@"parsedAs"] = @"oversize"; output[@"parsed"] = @NO; output[@"truncated"] = @YES;
            return [output copy];
        }
        data = [text dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    } else if (!serialized || serialized == NSNull.null) {
        output[@"originalType"] = @"nil";
        output[@"parsedAs"] = @"empty";
        output[@"parsed"] = @NO;
        return [output copy];
    } else {
        output[@"originalType"] = NSStringFromClass(object_getClass(serialized)) ?: @"unknown";
        output[@"parsedAs"] = @"non_json";
        output[@"parsed"] = @NO;
        output[@"parseError"] = @{ @"domain":@"XCAPayloadV9", @"code":@1 };
        return [output copy];
    }
    output[@"utf8Length"] = @(data.length);
    if (!data.length) { output[@"parsedAs"] = @"empty"; output[@"parsed"] = @NO; return [output copy]; }
    if (data.length > XCAPayloadV9MaxBytes) {
        output[@"parsedAs"] = @"oversize"; output[@"parsed"] = @NO; output[@"truncated"] = @YES; return [output copy];
    }
    NSError *error = nil;
    id decoded = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingFragmentsAllowed error:&error];
    if (!decoded) {
        output[@"parsedAs"] = @"non_json"; output[@"parsed"] = @NO;
        if (error) output[@"parseError"] = @{ @"domain":error.domain ?: @"NSJSONSerialization", @"code":@(error.code) };
        return [output copy];
    }
    NSString *kind = [decoded isKindOfClass:NSDictionary.class] ? @"json_object" :
        ([decoded isKindOfClass:NSArray.class] ? @"json_array" : @"json_scalar");
    BOOL truncated = NO;
    NSUInteger nodes = XCAPayloadV9MaxNodes;
    id bounded = XCAPayloadV9Bound(decoded, 0, &nodes, &truncated);
    output[@"parsedAs"] = kind; output[@"parsed"] = @YES;
    if (bounded) output[@"decodedFields"] = bounded;
    if (truncated || !nodes) output[@"truncated"] = @YES;
    return [output copy];
}
