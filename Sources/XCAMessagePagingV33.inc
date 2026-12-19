/* Observe original inbox loaders and their state. No loader is invoked here. */
#import "XCAMessagePagingPolicyV33.h"
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>

typedef void (*XCAMP30Void0IMP)(id, SEL);
typedef void (*XCAMP30VoidBoolIMP)(id, SEL, BOOL);
typedef void (*XCAMP30VoidIntegerIMP)(id, SEL, NSInteger);
typedef void (*XCAMP30VoidObjectIMP)(id, SEL, id);
typedef id (*XCAMP30Object0IMP)(id, SEL);
typedef id (*XCAMP30Object1IMP)(id, SEL, id);
typedef id (*XCAMP30RouterIMP)(id, SEL, NSInteger, id);
typedef id (*XCAMP30BoxIMP)(id, SEL, NSInteger, NSInteger, id);
typedef void (*XCAMP30LoadIMP)(id, SEL, BOOL, id, id);
typedef void (*XCAMP30ResultIMP)(id, SEL, BOOL, NSInteger);

static XCAMP30Void0IMP gMP30LegacyMore, gMP30LegacyHistory, gMP30LegacyNew, gMP30LegacyPage;
static XCAMP30Void0IMP gMP30ModernPage, gMP30APMStart;
static XCAMP30VoidBoolIMP gMP30LegacyRequest, gMP30SetMore, gMP30SetMoreData;
static XCAMP30VoidBoolIMP gMP30ModernAppear;
static XCAMP30VoidIntegerIMP gMP30SetPage;
static XCAMP30VoidObjectIMP gMP30SetCursor, gMP30SetData;
static XCAMP30Object0IMP gMP30ModernTable, gMP30LegacyTable, gMP30LegacyModel;
static XCAMP30Object1IMP gMP30CreateAPI, gMP30AuthorAPI;
static XCAMP30RouterIMP gMP30Fetch;
static XCAMP30BoxIMP gMP30Box;
static XCAMP30Object1IMP gMP30Comment;
static XCAMP30LoadIMP gMP30Load, gMP30LoadNew, gMP30LoadCollected;
static XCAMP30ResultIMP gMP30APMResult;
static NSObject *gMP30Lock;
static NSDictionary *gMP30Run;
static NSMutableDictionary *gMP30Coverage, *gMP30Counts, *gMP30Catalog;
static NSMutableDictionary *gMP30SnapshotCounts, *gMP30DynamicOriginals;
static NSMutableArray *gMP30Observations, *gMP30Network, *gMP30Responses;
static NSMutableDictionary *gMP30PreviousPages;
static BOOL gMP30Installed;
static NSUInteger gMP30DynamicHookCount;
static __thread NSUInteger gMP30Reading;
static __thread NSUInteger gMP30ForwardDepth;
static __thread Class gMP30ForwardClasses[32];
static __thread SEL gMP30ForwardSelectors[32];
static __thread const void *gMP30ForwardObjects[32];
static NSString *const XCAMP30TLSKey = @"XCAMessagePagingScopeV33";

static NSString *XCAMP30Class(id value) {
    return value ? NSStringFromClass(object_getClass(value)) ?: @"unknown" : @"nil";
}
static BOOL XCAMP30Identifier(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 192) return NO;
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-:."].invertedSet;
    return [value rangeOfCharacterFromSet:bad].location == NSNotFound;
}
static BOOL XCAMP30PositionID(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length]>32) return NO;
    NSCharacterSet *digits=[NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet;
    if ([value rangeOfCharacterFromSet:digits].location==NSNotFound) return YES;
    NSCharacterSet *hex=[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
    return [value length]==24 && [value rangeOfCharacterFromSet:hex].location==NSNotFound;
}
static void XCAMP30Count(NSString *key) {
    gMP30Counts[key] = @([gMP30Counts[key] unsignedIntegerValue] + 1);
}
static void XCAMP30RollingAdd(NSMutableArray *items, id value) {
    if (!items || !value) return;
    if (XCAMP30KeepObservation(items.count, 128)) [items removeObjectAtIndex:0];
    [items addObject:value];
}
static BOOL XCAMP30KnownOrigin(NSString *name) {
    return [name isEqual:@"_TtC14XYMessageUIKit33InteractCommentAndATViewConroller"] ||
        [name isEqual:@"XYMessageUIKit.InteractCommentAndATViewConroller"] ||
        [name isEqual:@"XYPHMessageMessagesViewController"];
}
static BOOL XCAMP30Current(NSDictionary *capture) {
    if (![capture isKindOfClass:NSDictionary.class] || !NSThread.isMainThread) return NO;
    @synchronized (gMP30Lock) {
        return gRuntime.backendArrivalAnalysisEnabled && XCAActive(gRuntime) &&
            [capture[@"runID"] isEqual:gMP30Run[@"runID"]] &&
            [capture[@"runID"] isEqual:gRuntime.runID] &&
            [capture[@"accountID"] isEqual:gMP30Run[@"accountID"]] &&
            [capture[@"accountID"] isEqual:gRuntime.runAccountID] &&
            [capture[@"accountID"] isEqual:XCAAccountID()] &&
            [capture[@"capturedAt"] doubleValue] >= [gMP30Run[@"runStart"] doubleValue];
    }
}
static NSDictionary *XCAMP30Capture(id owner, SEL selector, BOOL nativeMore) {
    if (!NSThread.isMainThread) return nil;
    NSString *origin = NSStringFromClass(XCATopController().class) ?: @"unknown";
    NSDictionary *outer = NSThread.currentThread.threadDictionary[XCAMP30TLSKey];
    BOOL runMatches = [gMP30Run[@"runID"] isEqual:gRuntime.runID] && gRuntime.runID.length > 0;
    BOOL accountMatches = [gMP30Run[@"accountID"] isEqual:gRuntime.runAccountID] &&
        [gRuntime.runAccountID isEqual:XCAAccountID()] && gRuntime.runAccountID.length > 0;
    BOOL outerCurrent = [outer isKindOfClass:NSDictionary.class] &&
        [outer[@"runID"] isEqual:gRuntime.runID] && [outer[@"accountID"] isEqual:gRuntime.runAccountID];
    BOOL known = XCAMP30KnownOrigin(origin);
    if (!XCAMP30ScopeAllowed(gRuntime.backendArrivalAnalysisEnabled, XCAActive(gRuntime),
        NSThread.isMainThread, gMP30Reading > 0, gRuntime.probing, known, runMatches,
        accountMatches, NSDate.date.timeIntervalSince1970 >= [gMP30Run[@"runStart"] doubleValue])) return nil;
    NSString *source = [NSString stringWithFormat:@"%@/%@", XCAMP30Class(owner), NSStringFromSelector(selector)];
    NSMutableArray *chain = outerCurrent && [outer[@"sourceChain"] isKindOfClass:NSArray.class] ?
        [outer[@"sourceChain"] mutableCopy] : [NSMutableArray array];
    if (chain.count < 8) [chain addObject:source];
    return @{@"runID":gRuntime.runID, @"accountID":gRuntime.runAccountID,
        @"capturedAt":@(NSDate.date.timeIntervalSince1970), @"source":source,
        @"factorySource":source, @"ownerClass":XCAMP30Class(owner),
        @"operationID":outerCurrent && [outer[@"operationID"] length] ? outer[@"operationID"] : NSUUID.UUID.UUIDString,
        @"originPage":origin, @"requestedPageKnown":@YES, @"sourceChain":chain.copy,
        @"nativeLoadMoreObserved":@(nativeMore || (outerCurrent && [outer[@"nativeLoadMoreObserved"] boolValue])),
        @"nativeHostCallObserved":@YES, @"observerInvokedRequest":@NO,
        @"subscriptionInvokedByObserver":@NO, @"navigationByAnalysis":@NO};
}
static NSDictionary *XCAMP30Enter(NSDictionary *context) {
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    NSDictionary *previous = thread[XCAMP30TLSKey];
    if (context) thread[XCAMP30TLSKey] = context;
    return previous;
}
static void XCAMP30Leave(NSDictionary *previous, NSDictionary *context) {
    if (!context) return;
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    if (previous) thread[XCAMP30TLSKey] = previous;
    else [thread removeObjectForKey:XCAMP30TLSKey];
}

static BOOL XCAMP30PagingKey(NSString *key) {
    return [@[@"cursor",@"next_cursor",@"nextCursor",@"start_id",@"startId",@"last_id",@"lastId",
        @"max_id",@"maxId",@"min_id",@"minId",@"page",@"current_page",@"currentPage",@"offset",
        @"start",@"end",@"last_time",@"lastTime",
        @"num",@"size",@"limit",@"has_more",@"hasMore",@"hasMoreData",@"page_context",@"pageContext",
        @"note_id",@"noteId",@"top_comment_id_v2",@"id",@"timestamp",@"time"] containsObject:key];
}
static id XCAMP30SafeValue(id value, NSUInteger depth) {
    if (value == NSNull.null) return NSNull.null;
    if ([value isKindOfClass:NSNumber.class]) {
        if (!isfinite([value doubleValue])) return nil;
        BOOL boolean = CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
        if (boolean) return [value boolValue] ? (__bridge id)kCFBooleanTrue : (__bridge id)kCFBooleanFalse;
        double number = [value doubleValue];
        return number >= -1 && number <= 9007199254740991.0 && floor(number) == number ? value : nil;
    }
    if ([value isKindOfClass:NSString.class]) return XCAMP30PositionID(value) ? value : nil;
    if ([value isKindOfClass:NSDictionary.class] && depth < 3) {
        NSDictionary *dict = value;
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        NSUInteger visited = 0;
        for (id key in dict) {
            if (++visited > 32) break;
            if (![key isKindOfClass:NSString.class] || !XCAMP30PagingKey(key)) continue;
            id safe = XCAMP30SafeValue(dict[key], depth + 1);
            if (safe) out[key] = safe;
        }
        return out.count ? out.copy : nil;
    }
    return nil;
}
static NSDictionary *XCAMP30Parameters(id value) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    if (![value isKindOfClass:NSDictionary.class]) return @{@"dictionaryObserved":@NO};
    NSDictionary *dict = value;
    NSUInteger visited = 0;
    for (id key in dict) {
        if (++visited > 64) break;
        if (![key isKindOfClass:NSString.class] || !XCAMP30PagingKey(key)) continue;
        id raw = dict[key], safe = nil;
        if (([key isEqual:@"page_context"] || [key isEqual:@"pageContext"]) && [raw isKindOfClass:NSString.class]) {
            NSData *bytes = [raw dataUsingEncoding:NSUTF8StringEncoding];
            out[[key stringByAppendingString:@"ByteCount"]] = @(bytes.length);
            if (bytes.length && bytes.length <= 4096) {
                id structured = [NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil];
                safe = XCAMP30SafeValue(structured, 0);
            }
        }
        if (!safe) safe = XCAMP30SafeValue(raw, 0);
        out[[key stringByAppendingString:@"Present"]] = @YES;
        if (safe) out[key] = safe;
        else {
            out[[key stringByAppendingString:@"ValueRecorded"]] = @NO;
            out[[key stringByAppendingString:@"Class"]] = XCAMP30Class(raw);
            if ([raw isKindOfClass:NSString.class])
                out[[key stringByAppendingString:@"ByteCount"]] = @([[raw dataUsingEncoding:NSUTF8StringEncoding] length]);
        }
    }
    NSData *serialized = [NSJSONSerialization dataWithJSONObject:out options:0 error:nil];
    return serialized.length <= 4096 ? out.copy : @{@"approvedProjectionExceeded4KiB":@YES};
}
static BOOL XCAMP30Exact(id object, NSString *selector, const char *encoding) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(selector)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, encoding) == 0;
}
static id XCAMP30StoredObject(id object, const char *name) {
    /* Only metadata-confirmed Objective-C storage, never Swift lazy fields. */
    Ivar ivar = object ? class_getInstanceVariable(object_getClass(object), name) : NULL;
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    return type && type[0] == '@' ? object_getIvar(object, ivar) : nil;
}
static NSDictionary *XCAMP30State(id object) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    if (!object || gMP30Reading) return out;
    gMP30Reading++;
    @try {
        NSString *name = XCAMP30Class(object);
        if (![name isEqual:@"XYPHMessageNotificationViewModel"] &&
            ![name isEqual:@"XYPHMessageMessagesViewController"]) return @{@"class":name,@"stateRead":@NO};
        out[@"class"] = name;
        for (NSString *key in @[@"hasMore",@"hasMoreData",@"isLoading",@"hasNewMessage"])
            if (XCAMP30Exact(object,key,"B16@0:8")) out[key] = @(((BOOL(*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(key)));
        for (NSString *key in @[@"currentPage",@"unreadCount",@"unreadMessageCount"])
            if (XCAMP30Exact(object,key,"q16@0:8")) out[key] = @(((NSInteger(*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(key)));
        id cursor = XCAMP30StoredObject(object,"_cursor");
        if (cursor) out[@"cursor"] = XCAMP30Parameters(@{@"cursor":cursor});
        id rows = XCAMP30StoredObject(object,"_dataArray");
        if ([rows isKindOfClass:NSArray.class]) out[@"nativeDataArrayCount"] = @([rows count]);
        id model = XCAMP30StoredObject(object,"_messageViewModel");
        if ([XCAMP30Class(model) isEqual:@"XYPHMessageNotificationViewModel"])
            out[@"existingModelClass"] = XCAMP30Class(model);
    } @catch (__unused NSException *exception) { out[@"stateSnapshotException"] = @YES; }
    @finally { gMP30Reading--; }
    return out.copy;
}
static void XCAMP30Record(NSDictionary *context, NSString *phase, id owner, NSDictionary *detail) {
    @try {
        if (!XCAMP30Current(context)) return;
        @synchronized (gMP30Lock) {
            NSString *source = context[@"source"] ?: @"unknown";
            XCAMP30Count([source stringByAppendingFormat:@"/%@",phase ?: @"unknown"]);
            NSString *key = [source stringByAppendingFormat:@"|%@",phase ?: @"unknown"];
            NSUInteger snapshots = [gMP30SnapshotCounts[key] unsignedIntegerValue];
            if (snapshots >= 8) { XCAMP30Count(@"snapshotSuppressedCount"); return; }
            gMP30SnapshotCounts[key] = @(snapshots + 1);
            NSMutableDictionary *row = [context mutableCopy];
            row[@"phase"] = phase ?: @"unknown";
            row[@"nativeState"] = XCAMP30State(owner);
            if (detail) row[@"detail"] = detail;
            row[@"diagnosticOnly"] = @YES; row[@"pagingCompletenessProven"] = @NO;
            XCAMP30RollingAdd(gMP30Observations,row.copy);
            [XCAStore.shared appendEvent:@"message_paging_native_v33" detail:row.copy];
        }
    } @catch (__unused NSException *exception) {}
}

static NSArray *XCAMP30Catalog(Class cls) {
    NSMutableArray *items = [NSMutableArray array];
    for (NSUInteger depth=0; cls && depth<3 && items.count<80; depth++,cls=class_getSuperclass(cls)) {
        unsigned int count=0; Method *methods=class_copyMethodList(cls,&count);
        for (unsigned int i=0;i<count && items.count<80;i++) {
            NSString *selector=NSStringFromSelector(method_getName(methods[i]));
            NSString *lower=selector.lowercaseString; BOOL relevant=NO;
            for (NSString *part in @[@"load",@"fetch",@"refresh",@"cursor",@"more",@"page",@"request",@"data",@"table"])
                if ([lower containsString:part]) { relevant=YES; break; }
            if (!relevant || selector.length>192) continue;
            const char *encoding=method_getTypeEncoding(methods[i]);
            [items addObject:@{@"selector":selector,@"encoding":encoding ? [NSString stringWithUTF8String:encoding] : @"missing",
                @"declaringClass":NSStringFromClass(cls) ?: @"unknown",@"invokedByObserver":@NO}];
        }
        free(methods);
    }
    return items.copy;
}
static IMP XCAMP30DynamicOriginal(id object, SEL selector) {
    Class after=Nil;
    for (NSUInteger i=gMP30ForwardDepth;i>0;i--)
        if (gMP30ForwardSelectors[i-1]==selector && gMP30ForwardObjects[i-1]==(__bridge const void *)object) {
            after=gMP30ForwardClasses[i-1];break;
        }
    @synchronized(gMP30Lock) {
        for (Class cls=after ? class_getSuperclass(after) : object_getClass(object);cls;cls=class_getSuperclass(cls)) {
            NSString *key=[NSString stringWithFormat:@"%@/%@",NSStringFromClass(cls),NSStringFromSelector(selector)];
            NSValue *value=gMP30DynamicOriginals[key];
            if (value) {
                if (gMP30ForwardDepth<32) {
                    gMP30ForwardClasses[gMP30ForwardDepth]=cls;
                    gMP30ForwardSelectors[gMP30ForwardDepth]=selector;
                    gMP30ForwardObjects[gMP30ForwardDepth]=(__bridge const void *)object;
                    gMP30ForwardDepth++;
                }
                return (IMP)value.pointerValue;
            }
        }
    }
    return NULL;
}
static void XCAMP30DynamicMore(id self, SEL selector) {
    XCAMP30Void0IMP original=(XCAMP30Void0IMP)XCAMP30DynamicOriginal(self,selector);
    NSDictionary *context=XCAMP30Capture(self,selector,YES);
    XCAMP30Record(context,@"before_original",self,nil);
    NSDictionary *previous=XCAMP30Enter(context);
    @try { if (original) original(self,selector); }
    @finally { XCAMP30Leave(previous,context); if(gMP30ForwardDepth) gMP30ForwardDepth--; }
    XCAMP30Record(context,@"after_original",self,nil);
}
static void XCAMP30Discover(id object, NSString *source) {
    if (!object || !NSThread.isMainThread || !gRuntime.backendArrivalAnalysisEnabled) return;
    NSString *name=XCAMP30Class(object);
    @synchronized(gMP30Lock) {
        if (gMP30Catalog[name] || gMP30Catalog.count>=16) return;
        NSArray *catalog=XCAMP30Catalog(object_getClass(object));
        gMP30Catalog[name]=@{@"class":name,@"source":source ?: @"host_observed",
            @"methods":catalog,@"swiftLazyIvarsRead":@NO,@"guessedSelectorsInvoked":@NO};
        [XCAStore.shared appendEvent:@"message_paging_catalog_v33" detail:gMP30Catalog[name]];
        BOOL permitted=[name hasPrefix:@"_TtC14XYMessageUIKit"] || [name hasPrefix:@"_TtC12XYMessageKit"] ||
            [name hasPrefix:@"XYMessageUIKit."] || [name hasPrefix:@"XYMessageKit."];
        if (!permitted || gMP30DynamicHookCount>=20) return;
        Class cls=object_getClass(object);
        unsigned int count=0; Method *methods=class_copyMethodList(cls,&count);
        for (unsigned int i=0;i<count && gMP30DynamicHookCount<20;i++) {
            NSString *selector=NSStringFromSelector(method_getName(methods[i]));
            if (![@[@"loadMore",@"loadMoreData",@"loadNextPage",@"loadEarlier",@"loadHistory",@"loadHistoryData"] containsObject:selector]) continue;
            const char *encoding=method_getTypeEncoding(methods[i]);
            if (!encoding || strcmp(encoding,"v16@0:8")) continue;
            NSString *key=[NSString stringWithFormat:@"%@/%@",name,selector];
            if (gMP30DynamicOriginals[key]) continue;
            IMP original=NULL;
            XCAEvidenceHook(cls,selector,"v16@0:8",(IMP)XCAMP30DynamicMore,&original,NO,gRuntime);
            if (original) { gMP30DynamicOriginals[key]=[NSValue valueWithPointer:(const void *)original];gMP30DynamicHookCount++; }
            gMP30Coverage[key]=original ? @"installed_observed_table_object" : @"hook_rejected";
        }
        free(methods);
    }
}
static void XCAMP30Table(NSDictionary *context, id value) {
    if (!XCAMP30Current(context) || ![value isKindOfClass:UITableView.class]) return;
    UITableView *table=value;
    XCAMP30Discover(table.dataSource,@"host_inbox_table_dataSource");
    XCAMP30Discover(table.delegate,@"host_inbox_table_delegate");
    XCAMP30Record(context,@"host_table_observed",nil,@{@"tableClass":XCAMP30Class(table),
        @"dataSourceClass":XCAMP30Class(table.dataSource),@"delegateClass":XCAMP30Class(table.delegate),
        @"viewTraversalCreatedView":@NO,@"stateReadFromSwiftStorage":@NO});
}
static void XCAMP30LoadedTables(NSDictionary *context, id owner) {
    if (!XCAMP30Current(context) || ![owner isKindOfClass:UIViewController.class]) return;
    UIView *view=[(UIViewController *)owner viewIfLoaded];
    if (!view) return;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:view]; NSUInteger visited=0,tables=0;
    while (pending.count && visited++<128 && tables<4) {
        UIView *item=pending.lastObject;[pending removeLastObject];
        if ([item isKindOfClass:UITableView.class]) { XCAMP30Table(context,item);tables++; }
        if (pending.count<128) for (UIView *child in item.subviews) {
            if (pending.count>=128) break; [pending addObject:child];
        }
    }
}

#define XCA_MP30_VOID_WRAPPER(NAME, ORIGINAL, MORE, TABLES) \
static void NAME(id self,SEL selector) { \
    NSDictionary *context=XCAMP30Capture(self,selector,MORE); \
    XCAMP30Record(context,@"before_original",self,nil); \
    NSDictionary *previous=XCAMP30Enter(context); \
    @try { if (ORIGINAL) ORIGINAL(self,selector); } \
    @finally { XCAMP30Leave(previous,context); } \
    XCAMP30Record(context,@"after_original",self,nil); \
    if (TABLES) XCAMP30LoadedTables(context,self); \
}
XCA_MP30_VOID_WRAPPER(XCAMP30LegacyMore,gMP30LegacyMore,YES,YES)
XCA_MP30_VOID_WRAPPER(XCAMP30LegacyHistory,gMP30LegacyHistory,YES,YES)
XCA_MP30_VOID_WRAPPER(XCAMP30LegacyNew,gMP30LegacyNew,NO,NO)
XCA_MP30_VOID_WRAPPER(XCAMP30LegacyPage,gMP30LegacyPage,NO,YES)
XCA_MP30_VOID_WRAPPER(XCAMP30ModernPage,gMP30ModernPage,NO,YES)
XCA_MP30_VOID_WRAPPER(XCAMP30APMStart,gMP30APMStart,NO,NO)
#undef XCA_MP30_VOID_WRAPPER

#define XCA_MP30_BOOL_WRAPPER(NAME, ORIGINAL, KEY, TABLES) \
static void NAME(id self,SEL selector,BOOL value) { \
    NSDictionary *context=XCAMP30Capture(self,selector,NO); \
    NSDictionary *detail=@{KEY:@(value)}; \
    XCAMP30Record(context,@"before_original",self,detail); \
    NSDictionary *previous=XCAMP30Enter(context); \
    @try { if (ORIGINAL) ORIGINAL(self,selector,value); } \
    @finally { XCAMP30Leave(previous,context); } \
    XCAMP30Record(context,@"after_original",self,detail); \
    if (TABLES) XCAMP30LoadedTables(context,self); \
}
XCA_MP30_BOOL_WRAPPER(XCAMP30LegacyRequest,gMP30LegacyRequest,@"isRefresh",NO)
XCA_MP30_BOOL_WRAPPER(XCAMP30SetMore,gMP30SetMore,@"hasMore",NO)
XCA_MP30_BOOL_WRAPPER(XCAMP30SetMoreData,gMP30SetMoreData,@"hasMoreData",NO)
XCA_MP30_BOOL_WRAPPER(XCAMP30ModernAppear,gMP30ModernAppear,@"animated",YES)
#undef XCA_MP30_BOOL_WRAPPER

static void XCAMP30SetPage(id self,SEL selector,NSInteger value) {
    NSDictionary *context=XCAMP30Capture(self,selector,NO);
    if (gMP30SetPage) gMP30SetPage(self,selector,value);
    XCAMP30Record(context,@"after_original",self,@{@"currentPage":@(value)});
}
static void XCAMP30SetCursor(id self,SEL selector,id value) {
    NSDictionary *context=XCAMP30Capture(self,selector,NO);
    if (gMP30SetCursor) gMP30SetCursor(self,selector,value);
    XCAMP30Record(context,@"after_original",self,XCAMP30Parameters(@{@"cursor":value ?: NSNull.null}));
}
static void XCAMP30SetData(id self,SEL selector,id value) {
    NSDictionary *context=XCAMP30Capture(self,selector,NO);
    if (gMP30SetData) gMP30SetData(self,selector,value);
    XCAMP30Record(context,@"after_original",self,@{@"arrayObserved":@([value isKindOfClass:NSArray.class]),
        @"count":[value isKindOfClass:NSArray.class] ? @([value count]) : @0});
}
#define XCA_MP30_OBJECT0_WRAPPER(NAME, ORIGINAL, TABLE) \
static id NAME(id self,SEL selector) { \
    id result=ORIGINAL ? ORIGINAL(self,selector) : nil; \
    NSDictionary *context=XCAMP30Capture(self,selector,NO); \
    if (TABLE) XCAMP30Table(context,result); \
    else XCAMP30Record(context,@"host_returned_model",result,@{@"resultClass":XCAMP30Class(result)}); \
    return result; \
}
XCA_MP30_OBJECT0_WRAPPER(XCAMP30ModernTable,gMP30ModernTable,YES)
XCA_MP30_OBJECT0_WRAPPER(XCAMP30LegacyTable,gMP30LegacyTable,YES)
XCA_MP30_OBJECT0_WRAPPER(XCAMP30LegacyModel,gMP30LegacyModel,NO)
#undef XCA_MP30_OBJECT0_WRAPPER

#define XCA_MP30_FACTORY_WRAPPER(NAME, ORIGINAL) \
static id NAME(id self,SEL selector,id params) { \
    NSDictionary *context=XCAMP30Capture(self,selector,NO); \
    XCAMP30Record(context,@"before_original",self,XCAMP30Parameters(params)); \
    NSDictionary *previous=XCAMP30Enter(context);id result=nil; \
    @try { result=ORIGINAL ? ORIGINAL(self,selector,params) : nil; } \
    @finally { XCAMP30Leave(previous,context); } \
    XCAMP30Record(context,@"after_original",self,@{@"resultClass":XCAMP30Class(result)});return result; \
}
XCA_MP30_FACTORY_WRAPPER(XCAMP30CreateAPI,gMP30CreateAPI)
XCA_MP30_FACTORY_WRAPPER(XCAMP30AuthorAPI,gMP30AuthorAPI)
XCA_MP30_FACTORY_WRAPPER(XCAMP30Comment,gMP30Comment)
#undef XCA_MP30_FACTORY_WRAPPER

static id XCAMP30Box(id self,SEL selector,NSInteger type,NSInteger num,id startID) {
    BOOL hasStart=XCAMP30PositionID(startID);
    NSDictionary *context=XCAMP30Capture(self,selector,hasStart);
    XCAMP30Record(context,@"before_original",self,@{@"notificationType":@(type),@"num":@(num),
        @"startID":XCAMP30Parameters(@{@"start_id":startID ?: NSNull.null}),
        @"historicalAnchorPresent":@(hasStart),@"paginationProof":@NO});
    NSDictionary *previous=XCAMP30Enter(context);id result=nil;
    @try { result=gMP30Box ? gMP30Box(self,selector,type,num,startID) : nil; }
    @finally { XCAMP30Leave(previous,context); }
    XCAMP30Record(context,@"after_original",self,@{@"resultClass":XCAMP30Class(result)});
    return result;
}

static id XCAMP30Fetch(id self,SEL selector,NSInteger type,id params) {
    NSDictionary *context=XCAMP30Capture(self,selector,NO);
    XCAMP30Record(context,@"before_original",self,@{@"notificationType":@(type),@"parameters":XCAMP30Parameters(params)});
    NSDictionary *previous=XCAMP30Enter(context);id result=nil;
    @try { result=gMP30Fetch ? gMP30Fetch(self,selector,type,params) : nil; }
    @finally { XCAMP30Leave(previous,context); }
    XCAMP30Record(context,@"after_original",self,@{@"resultClass":XCAMP30Class(result)});return result;
}
#define XCA_MP30_LOAD_WRAPPER(NAME, ORIGINAL) \
static void NAME(id self,SEL selector,BOOL refresh,id success,id failure) { \
    NSDictionary *context=XCAMP30Capture(self,selector,NO); \
    XCAMP30Record(context,@"before_original",self,@{@"isRefresh":@(refresh),@"blocksReplaced":@NO}); \
    NSDictionary *previous=XCAMP30Enter(context); \
    @try { if (ORIGINAL) ORIGINAL(self,selector,refresh,success,failure); } \
    @finally { XCAMP30Leave(previous,context); } \
    XCAMP30Record(context,@"after_original",self,nil); \
}
XCA_MP30_LOAD_WRAPPER(XCAMP30Load,gMP30Load)
XCA_MP30_LOAD_WRAPPER(XCAMP30LoadNew,gMP30LoadNew)
XCA_MP30_LOAD_WRAPPER(XCAMP30LoadCollected,gMP30LoadCollected)
#undef XCA_MP30_LOAD_WRAPPER
static void XCAMP30APMResult(id self,SEL selector,BOOL success,NSInteger count) {
    NSDictionary *context=XCAMP30Capture(self,selector,NO);
    if (gMP30APMResult) gMP30APMResult(self,selector,success,count);
    XCAMP30Record(context,@"after_original",self,@{@"apmSuccess":@(success),@"apmCount":@(count),
        @"apmResultIsDecodedResponse":@NO});
}

static BOOL XCAMP30InboxRoute(NSDictionary *capture) {
    NSDictionary *route=[capture[@"request"] isKindOfClass:NSDictionary.class] ? capture[@"request"] : @{};
    return [route[@"host"] isEqual:@"edith.xiaohongshu.com"] &&
        [@[@"/api/sns/v3/message/you/mentions",@"/api/sns/v2/message/you/mentions",
            @"/api/sns/v2/message/message_box"] containsObject:route[@"path"] ?: @""] &&
        [route[@"method"] isEqual:@"GET"];
}
static NSDictionary *XCAMP30PagingPosition(NSDictionary *parameters) {
    NSMutableDictionary *position=[NSMutableDictionary dictionary];
    for (NSString *key in @[@"cursor",@"next_cursor",@"nextCursor",@"start_id",@"startId",@"last_id",@"lastId",
        @"max_id",@"maxId",@"min_id",@"minId",@"page",@"current_page",@"currentPage",@"offset",
        @"start",@"end",@"last_time",@"lastTime",
        @"page_context",@"pageContext"])
        if (parameters[key]) position[key]=parameters[key];
    return position.copy;
}
static NSDictionary *XCAMP30NetworkRow(NSDictionary *capture) {
    NSMutableDictionary *row=[NSMutableDictionary dictionary];
    for (NSString *key in @[@"runID",@"accountID",@"capturedAt",@"requestID",@"requestOriginID",@"originPage",
        @"nativePagingOperationID",@"nativePagingScopeVerified",@"nativeLoadMoreObserved",@"nativePagingSource",
        @"nativePagingSourceChain",@"nativePagingOwnerClass",@"nativePagingFactorySource",@"nativePagingLoadMoreObserved",
        @"nativePagingInvocationPage",@"pluginInitiatedReadProbe",@"pluginReadProbe",@"readProbeOperationID",
        @"historyReadProbe",@"readMode",@"historyReadOperationID",
        @"requestedPageKnown",@"pageContaminated",@"responseIndex",@"responseAt",@"httpStatus",@"HTTPStatus",
        @"actualHTTP200Observed",@"projectionOrBodyTruncated",@"responseByteCount",@"statusCode",@"bodyParseTruncated",
        @"finalResponseReadRouteVerified",@"messageHistoryProjectionMetadata",@"mentionsListProjection"])
        if (capture[key]) row[key]=capture[key];
    NSDictionary *route=[capture[@"request"] isKindOfClass:NSDictionary.class] ? capture[@"request"] : @{};
    NSMutableDictionary *safeRoute=[NSMutableDictionary dictionary];
    for (NSString *key in @[@"host",@"path",@"method",@"publicSize",@"queryKeyNames",@"cursorKeyNames",
        @"pagingParameters",@"approvedPagingParameters",@"pageContextStructure",@"pagingValues",@"pagingParameterPresence",
        @"approvedPagingQuery",@"approvedPagingQueryConflict",@"pageContextQuery",@"messageHistoryRequestParameters"])
        if (route[key]) safeRoute[key]=route[key];
    row[@"request"]=safeRoute.copy; row[@"pagingCompletenessProven"]=@NO;
    row[@"requestInvokedByObserver"]=@NO; row[@"diagnosticOnly"]=@YES;
    return row.copy;
}
static void XCAMessagePagingObserveNetworkV33(NSDictionary *capture) {
    if (![capture isKindOfClass:NSDictionary.class]) return;
    NSDictionary *safe=XCAMP30NetworkRow(capture);
    dispatch_async(dispatch_get_main_queue(),^{
        if (!XCAMP30Current(capture) || !XCAMP30InboxRoute(capture)) return;
        @synchronized(gMP30Lock) {
            XCAMP30Count(@"mentionsRequestObservedCount");
            if ([safe[@"nativePagingScopeVerified"] boolValue]) XCAMP30Count(@"nativePagingScopedRequestCount");
            if ([safe[@"nativePagingLoadMoreObserved"] boolValue] || [safe[@"nativeLoadMoreObserved"] boolValue])
                XCAMP30Count(@"nativeLoadMoreScopedRequestCount");
            XCAMP30RollingAdd(gMP30Network,safe);
            [XCAStore.shared appendEvent:@"message_paging_network_v33" detail:safe];
        }
    });
}
static void XCAMessagePagingObserveResponseV33(NSDictionary *payload,NSDictionary *capture) {
    if (!XCAMP30Current(capture) || !XCAMP30InboxRoute(capture) || ![payload isKindOfClass:NSDictionary.class]) return;
    @synchronized(gMP30Lock) {
        NSMutableDictionary *row=[XCAMP30NetworkRow(capture) mutableCopy];
        NSDictionary *data=[payload[@"data"] isKindOfClass:NSDictionary.class] ? payload[@"data"] : @{};
        NSArray *messages=[data[@"messages"] isKindOfClass:NSArray.class] ? data[@"messages"] :
            ([payload[@"messages"] isKindOfClass:NSArray.class] ? payload[@"messages"] : @[]);
        NSMutableSet *ids=[NSMutableSet set];
        for (id item in messages) {
            if (![item isKindOfClass:NSDictionary.class]) continue;
            NSDictionary *content=[item[@"main_content_info"] isKindOfClass:NSDictionary.class] ? item[@"main_content_info"] : @{};
            id commentID=content[@"biz_id"];
            if (XCAMP30Identifier(commentID) && ids.count<128) [ids addObject:commentID];
        }
        NSArray *historyRows=[payload[@"messageHistoryProjection"][@"rows"] isKindOfClass:NSArray.class] ?
            payload[@"messageHistoryProjection"][@"rows"] : @[];
        for (id item in historyRows) {
            if (![item isKindOfClass:NSDictionary.class]) continue;
            id commentID=item[@"commentID"];
            if (XCAMP30Identifier(commentID) && ids.count<128) [ids addObject:commentID];
        }
        NSString *routeKey=capture[@"request"][@"path"] ?: @"unknown";
        NSDictionary *previous=gMP30PreviousPages[routeKey];
        NSSet *prior=[previous[@"commentIDs"] isKindOfClass:NSSet.class] ? previous[@"commentIDs"] : [NSSet set];
        NSMutableSet *overlap=[ids mutableCopy];[overlap intersectSet:prior];
        NSDictionary *request=[row[@"request"] isKindOfClass:NSDictionary.class] ? row[@"request"] : @{};
        NSDictionary *historyParams=[request[@"messageHistoryRequestParameters"] isKindOfClass:NSDictionary.class] ?
            request[@"messageHistoryRequestParameters"] : @{};
        NSDictionary *params=historyParams[@"approvedQuery"] ?: request[@"approvedPagingQuery"] ?: 
            request[@"approvedPagingParameters"] ?: request[@"pagingParameters"] ?: request[@"pagingValues"];
        params=[params isKindOfClass:NSDictionary.class] ? XCAMP30PagingPosition(params) : @{};
        BOOL paramsKnown=[params isKindOfClass:NSDictionary.class] && [params count]>0;
        BOOL paramsChanged=paramsKnown && [previous[@"parameters"] isKindOfClass:NSDictionary.class] &&
            ![params isEqual:previous[@"parameters"]];
        BOOL scoped=[row[@"nativePagingScopeVerified"] boolValue] &&
            ([row[@"nativePagingLoadMoreObserved"] boolValue] || [row[@"nativeLoadMoreObserved"] boolValue]) &&
            ![row[@"historyReadProbe"] boolValue] && ![row[@"pluginInitiatedReadProbe"] boolValue] &&
            ![row[@"pluginReadProbe"] boolValue];
        BOOL http200=[capture[@"actualHTTP200Observed"] boolValue] || [capture[@"httpStatus"] integerValue]==200 ||
            [capture[@"HTTPStatus"] integerValue]==200 || [capture[@"statusCode"] integerValue]==200;
        BOOL serverSuccess=[payload[@"success"] boolValue] && [payload[@"code"] respondsToSelector:@selector(integerValue)] &&
            [payload[@"code"] integerValue]==0;
        BOOL truncated=[capture[@"projectionOrBodyTruncated"] boolValue] || [payload[@"v24ResponseTruncated"] boolValue] ||
            [capture[@"bodyParseTruncated"] boolValue];
        BOOL routeVerified=[capture[@"finalResponseReadRouteVerified"] boolValue];
        BOOL distinct=XCAMP30DistinctHistoryEvidence(scoped,routeVerified,http200,serverSuccess,paramsChanged,
            prior.count,ids.count,ids.count-overlap.count,truncated);
        row[@"commentIDs"]=ids.allObjects;row[@"uniqueCommentCount"]=@(ids.count);
        row[@"previousUniqueCommentCount"]=@(prior.count);row[@"overlapCommentCount"]=@(overlap.count);
        row[@"newComparedWithPreviousWindowCount"]=@(ids.count-overlap.count);
        row[@"pagingParametersChanged"]=@(paramsChanged);
        row[@"differentNativePageCandidateObserved"]=@(distinct);
        row[@"noOverlapCoverageUnknown"]=@(XCAMP30WindowWithoutOverlap(prior.count,ids.count,overlap.count));
        row[@"serverSuccessObserved"]=@(serverSuccess);row[@"actualHTTP200Observed"]=@(http200);
        row[@"responsePagingMetadata"]=capture[@"messageHistoryProjectionMetadata"][@"approvedResponsePagingValues"] ?: 
            XCAMP30Parameters(data.count ? data : payload);
        if (distinct) XCAMP30Count(@"differentNativePageCandidateCount");
        XCAMP30Count(@"mentionsResponseObservedCount");
        XCAMP30RollingAdd(gMP30Responses,row.copy);
        if (routeVerified && http200 && serverSuccess && !truncated)
            gMP30PreviousPages[routeKey]=@{@"commentIDs":ids.copy,@"parameters":paramsKnown ? params : @{}};
        [XCAStore.shared appendEvent:@"message_paging_response_v33" detail:row.copy];
    }
}
static void XCAResetMessagePagingV33(void) {
    if (!NSThread.isMainThread) return;
    @synchronized(gMP30Lock) {
        gMP30Run=gRuntime.backendArrivalAnalysisEnabled ? @{@"runID":gRuntime.runID ?: @"",
            @"accountID":gRuntime.runAccountID ?: @"",@"runStart":@(gRuntime.runStart)} : @{};
        gMP30Counts=[NSMutableDictionary dictionary];gMP30SnapshotCounts=[NSMutableDictionary dictionary];
        gMP30Observations=[NSMutableArray array];gMP30Network=[NSMutableArray array];
        gMP30Responses=[NSMutableArray array];gMP30PreviousPages=[NSMutableDictionary dictionary];
    }
}
static void XCAStopMessagePagingV33(void) {
    @synchronized(gMP30Lock) { gMP30Run=@{}; }
}
static NSDictionary *XCAMessagePagingDiagnosticsV33(void) {
    @synchronized(gMP30Lock) {
        return @{@"mode":@"passive_native_inbox_paging_v33",@"installed":@(gMP30Installed),
            @"activeRun":gMP30Run ?: @{},@"coverage":gMP30Coverage.copy ?: @{},
            @"sourceCounts":gMP30Counts.copy ?: @{},@"observedClassCatalog":gMP30Catalog.copy ?: @{},
            @"responseCount":gMP30Counts[@"mentionsResponseObservedCount"] ?: @0,
            @"requestCount":gMP30Counts[@"mentionsRequestObservedCount"] ?: @0,
            @"loadMoreCount":gMP30Counts[@"nativeLoadMoreScopedRequestCount"] ?: @0,
            @"nativeObservations":gMP30Observations.copy ?: @[],@"networkObservations":gMP30Network.copy ?: @[],
            @"responseObservations":gMP30Responses.copy ?: @[],@"dynamicObservedHookCount":@(gMP30DynamicHookCount),
            @"observationRetentionLimit":@128,@"maxSnapshotsPerSourceAndPhase":@8,@"maxCatalogClasses":@16,
            @"maxDynamicHooks":@20,@"TLSKey":XCAMP30TLSKey,@"nativeHistoryPageCandidateIsCompletenessProof":@NO,
            @"arrivalCaptureCompletenessProven":@NO,@"swiftLazyIvarsRead":@NO,
            @"requestInvokedByObserver":@NO,@"subscriptionInvokedByObserver":@NO,
            @"navigationByAnalysis":@NO,@"followOrSendInvokedByObserver":@NO,
            @"observerCallsNativePagingMethods":@NO,@"opaqueCursorValuesExported":@NO};
    }
}
static void XCAInstallMessagePagingV33(XCARuntime *runtime) {
    if (gMP30Installed) return;
    gMP30Lock=[NSObject new];gMP30Coverage=[NSMutableDictionary dictionary];gMP30Catalog=[NSMutableDictionary dictionary];
    gMP30DynamicOriginals=[NSMutableDictionary dictionary];gMP30Counts=[NSMutableDictionary dictionary];
    gMP30SnapshotCounts=[NSMutableDictionary dictionary];
#define XCA_MP30_INSTALL(CLASS, SELECTOR, ENCODING, WRAPPER, ORIGINAL) \
    do { \
        Class cls=NSClassFromString(CLASS);SEL sel=NSSelectorFromString(SELECTOR); \
        Method method=cls ? class_getInstanceMethod(cls,sel) : NULL; \
        const char *actual=method ? method_getTypeEncoding(method) : NULL; \
        BOOL matches=actual && strcmp(actual,ENCODING)==0; \
        if(matches) XCAEvidenceHook(cls,SELECTOR,ENCODING,(IMP)WRAPPER,(IMP *)&ORIGINAL,NO,runtime); \
        gMP30Coverage[[NSString stringWithFormat:@"%@/%@",CLASS,SELECTOR]]= \
            ORIGINAL ? @"installed" : (method ? @"abi_mismatch_or_hook_rejected" : @"missing"); \
    } while(0)
    XCA_MP30_INSTALL(@"XYPHMessageMessagesViewController",@"loadMoreData","v16@0:8",XCAMP30LegacyMore,gMP30LegacyMore);
    XCA_MP30_INSTALL(@"XYPHMessageMessagesViewController",@"loadHistoryButtonClick","v16@0:8",XCAMP30LegacyHistory,gMP30LegacyHistory);
    XCA_MP30_INSTALL(@"XYPHMessageMessagesViewController",@"loadNewData","v16@0:8",XCAMP30LegacyNew,gMP30LegacyNew);
    XCA_MP30_INSTALL(@"XYPHMessageMessagesViewController",@"viewDidLoad","v16@0:8",XCAMP30LegacyPage,gMP30LegacyPage);
    XCA_MP30_INSTALL(@"XYPHMessageMessagesViewController",@"requestMessagesWithIsRefresh:","v20@0:8B16",XCAMP30LegacyRequest,gMP30LegacyRequest);
    XCA_MP30_INSTALL(@"XYPHMessageMessagesViewController",@"setHasMoreData:","v20@0:8B16",XCAMP30SetMoreData,gMP30SetMoreData);
    XCA_MP30_INSTALL(@"XYPHMessageMessagesViewController",@"tableView","@16@0:8",XCAMP30LegacyTable,gMP30LegacyTable);
    XCA_MP30_INSTALL(@"XYPHMessageMessagesViewController",@"messageViewModel","@16@0:8",XCAMP30LegacyModel,gMP30LegacyModel);
    XCA_MP30_INSTALL(@"XYPHMessageNotificationViewModel",@"setHasMore:","v20@0:8B16",XCAMP30SetMore,gMP30SetMore);
    XCA_MP30_INSTALL(@"XYPHMessageNotificationViewModel",@"setCursor:","v24@0:8@16",XCAMP30SetCursor,gMP30SetCursor);
    XCA_MP30_INSTALL(@"XYPHMessageNotificationViewModel",@"setCurrentPage:","v24@0:8q16",XCAMP30SetPage,gMP30SetPage);
    XCA_MP30_INSTALL(@"XYPHMessageNotificationViewModel",@"setDataArray:","v24@0:8@16",XCAMP30SetData,gMP30SetData);
    XCA_MP30_INSTALL(@"XYPHMessageNotificationViewModel",@"createApiWithParams:","@24@0:8@16",XCAMP30CreateAPI,gMP30CreateAPI);
    XCA_MP30_INSTALL(@"XYPHMessageNotificationViewModel",@"loadDataWithRefresh:successHandle:failureHandle:","v36@0:8B16@?20@?28",XCAMP30Load,gMP30Load);
    XCA_MP30_INSTALL(@"XYPHMessageNotificationViewModel",@"loadNewDataWithRefresh:successHandle:failureHandle:","v36@0:8B16@?20@?28",XCAMP30LoadNew,gMP30LoadNew);
    XCA_MP30_INSTALL(@"XYPHMessageNotificationViewModel",@"loadCollectedEventsWithRefresh:success:fail:","v36@0:8B16@?20@?28",XCAMP30LoadCollected,gMP30LoadCollected);
    XCA_MP30_INSTALL(@"XYPHMessageAPIRouter",@"fetchMessageWithNotificationType:param:","@32@0:8q16@24",XCAMP30Fetch,gMP30Fetch);
    XCA_MP30_INSTALL(@"XYPHMessageAPIRouter",@"fetchAuthorAssistantMessageWithParams:","@24@0:8@16",XCAMP30AuthorAPI,gMP30AuthorAPI);
    XCA_MP30_INSTALL(@"_TtC14XYMessageUIKit33InteractCommentAndATViewConroller",@"viewDidLoad","v16@0:8",XCAMP30ModernPage,gMP30ModernPage);
    XCA_MP30_INSTALL(@"_TtC14XYMessageUIKit33InteractCommentAndATViewConroller",@"viewDidAppear:","v20@0:8B16",XCAMP30ModernAppear,gMP30ModernAppear);
    XCA_MP30_INSTALL(@"_TtC14XYMessageUIKit33InteractCommentAndATViewConroller",@"gestureConflictTableView","@16@0:8",XCAMP30ModernTable,gMP30ModernTable);
    XCA_MP30_INSTALL(@"_TtC14XYMessageUIKit30InteractPageInstanceAPMTracker",@"startRequestData","v16@0:8",XCAMP30APMStart,gMP30APMStart);
    XCA_MP30_INSTALL(@"_TtC14XYMessageUIKit30InteractPageInstanceAPMTracker",@"requestDataResultWithSucces:count:","v28@0:8B16q20",XCAMP30APMResult,gMP30APMResult);
#undef XCA_MP30_INSTALL
    /* This class factory is confirmed in class_methods, and still ABI-gated live. */
    XCAEvidenceHook(NSClassFromString(@"XYPHMessageAPIRouter"),@"fetchMessageBoxList:num:startId:",
        "@40@0:8q16q24@32",(IMP)XCAMP30Box,(IMP *)&gMP30Box,YES,runtime);
    gMP30Coverage[@"+[XYPHMessageAPIRouter fetchMessageBoxList:num:startId:]"]=
        gMP30Box ? @"installed" : @"missing_or_abi_mismatch";
    XCAEvidenceHook(NSClassFromString(@"XYPHMessageAPIRouter"),@"fetchMessageCommentWithParams:",
        "@24@0:8@16",(IMP)XCAMP30Comment,(IMP *)&gMP30Comment,YES,runtime);
    gMP30Coverage[@"+[XYPHMessageAPIRouter fetchMessageCommentWithParams:]"]=
        gMP30Comment ? @"installed" : @"missing_or_abi_mismatch";
    gMP30Installed=YES;runtime.diag[@"XCA_MESSAGE_PAGING_V33"]=@YES;
}
