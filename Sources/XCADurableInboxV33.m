#import "XCADurableInboxV33.h"
#import "XCADurableInboxPolicyV33.h"
#import "XCAInboxCompactionPolicyV36.h"
#import <CommonCrypto/CommonDigest.h>
#import <CoreFoundation/CoreFoundation.h>

NSString * const XCADurableInboxV33DidChangeNotification = @"XCADurableInboxV33DidChange";
static char XCAD28QueueKey;
static const NSUInteger XCAD28MaxBytes = 16 * 1024 * 1024;
static const NSUInteger XCAD28MaxRecords = 20000;
static const NSUInteger XCAD28MaxAccounts = 16;
static const NSUInteger XCAD28MaxOperations = 512;
static const NSUInteger XCAD28MaxArrivalKeys = 1024;

static NSString *XCAD28ID(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 192) return @"";
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-:."].invertedSet;
    return [value rangeOfCharacterFromSet:bad].location == NSNotFound ? value : @"";
}
static BOOL XCAD28Number(id value) {
    return [value isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() && isfinite([value doubleValue]);
}
static BOOL XCAD28Bool(id value) {
    return [value isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
}
static BOOL XCAD31OptionalID(id value) {
    return [value isKindOfClass:NSString.class] && (![value length] || XCAD28ID(value).length);
}
static BOOL XCAD31PagingStateValid(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return NO;
    NSDictionary *state = value;
    if (!XCAD28Number(state[@"schemaVersion"]) || ![state[@"schemaVersion"] isEqual:@1] ||
        !XCAD28Bool(state[@"inProgress"]) || !XCAD28Bool(state[@"needsHeadRecheck"]) ||
        !XCAD28Number(state[@"pageCount"]) || [state[@"pageCount"] doubleValue] < 0 ||
        floor([state[@"pageCount"] doubleValue]) != [state[@"pageCount"] doubleValue] ||
        !XCAD28Number(state[@"updatedAt"]) || [state[@"updatedAt"] doubleValue] <= 0 ||
        ![state[@"visitedStarts"] isKindOfClass:NSArray.class] || [state[@"visitedStarts"] count] > 1024 ||
        !XCAD28ID(state[@"lastCommittedOperationID"]).length ||
        ![state[@"lastReason"] isKindOfClass:NSString.class] || [state[@"lastReason"] length] > 192) return NO;
    for (NSString *key in @[@"confirmedHeadMessageID", @"targetBoundaryMessageID", @"headMessageID", @"nextStart"])
        if (!XCAD31OptionalID(state[key])) return NO;
    for (id identifier in state[@"visitedStarts"]) if (!XCAD28ID(identifier).length) return NO;
    if (state[@"unresolvedBoundaryMessageID"] && !XCAD31OptionalID(state[@"unresolvedBoundaryMessageID"])) return NO;
    if (state[@"unresolvedBoundaryDetectedAt"] && (!XCAD28Number(state[@"unresolvedBoundaryDetectedAt"]) ||
        [state[@"unresolvedBoundaryDetectedAt"] doubleValue] < 0)) return NO;
    if (state[@"bootstrapMode"] && !XCAD28Bool(state[@"bootstrapMode"])) return NO;
    if (state[@"bootstrapCutoffAt"] && (!XCAD28Number(state[@"bootstrapCutoffAt"]) ||
        [state[@"bootstrapCutoffAt"] doubleValue] <= 0)) return NO;
    if ([state[@"inProgress"] boolValue] &&
        (![state[@"headMessageID"] length] || ![state[@"nextStart"] length])) return NO;
    return YES;
}
static NSDictionary *XCAD31SeedPagingState(NSDictionary *entry) {
    if (![entry isKindOfClass:NSDictionary.class] || [entry[@"cutoffAt"] doubleValue] <= 0) return @{};
    NSArray *window = entry[@"lastWindowKeys"];
    NSString *key = window.firstObject;
    NSString *boundary = [entry[@"baselineEstablished"] boolValue] && key ?
        XCAD28ID(entry[@"ledger"][key][@"identity"][@"interactionID"]) : @"";
    return @{ @"schemaVersion":@1, @"confirmedHeadMessageID":boundary,
        @"targetBoundaryMessageID":@"", @"headMessageID":@"", @"nextStart":@"",
        @"inProgress":@NO, @"pageCount":@0, @"visitedStarts":@[], @"needsHeadRecheck":@NO,
        @"bootstrapMode":boundary.length ? @NO : @YES, @"bootstrapCutoffAt":entry[@"cutoffAt"],
        @"lastReason":boundary.length ? @"legacy_saved_window_boundary_seeded" : @"initial_cutoff_scan_required",
        @"updatedAt":@(MAX([entry[@"lastAcceptedObservationAt"] doubleValue], [entry[@"cutoffAt"] doubleValue])),
        @"lastCommittedOperationID":boundary.length ? @"legacy_last_window" : @"bootstrap_setup" };
}
static NSError *XCAD28Error(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"XCADurableInboxV33" code:code userInfo:@{NSLocalizedDescriptionKey:message}];
}
static id XCAD28CopyJSON(id value, BOOL mutable) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:0 error:nil];
    return data ? [NSJSONSerialization JSONObjectWithData:data
        options:mutable ? NSJSONReadingMutableContainers : 0 error:nil] : nil;
}
static NSString *XCAD28Digest(NSDictionary *row) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:row options:NSJSONWritingSortedKeys error:nil];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *out = [NSMutableString stringWithCapacity:64];
    for (NSUInteger i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [out appendFormat:@"%02x", digest[i]];
    return out;
}
static void XCAD28Increment(NSMutableDictionary *dictionary, NSString *key, NSUInteger amount) {
    dictionary[key] = @([dictionary[key] unsignedLongLongValue] + amount);
}
static NSDictionary *XCAD28SafeRow(NSDictionary *raw) {
    NSMutableDictionary *row = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"commentID", @"noteID", @"userID", @"ownerID", @"extraNoteID",
            @"interactionID", @"parentCommentIDCandidate", @"accountID"])
        row[key] = XCAD28ID(raw[key]);
    for (NSString *key in @[@"identityComplete", @"ownRootStructuralCandidate", @"referencePresent",
            @"referenceFieldPresenceVerified", @"ownerMatchedCurrentAccount", @"ownerKnown", @"selfComment",
            @"noteIdentityConflict", @"diagnosticOnly", @"pageIndependentIdentityObserved",
            @"titleCategoryContradiction", @"approvedStructuralFieldsProjected"])
        row[key] = @([raw[key] respondsToSelector:@selector(boolValue)] && [raw[key] boolValue]);
    for (NSString *key in @[@"timestampSecondsCandidate", @"type", @"referenceRelationState"])
        row[key] = XCAD28Number(raw[key]) ? raw[key] : @0;
    row[@"classification"] = XCAD28ID(raw[@"classification"]);
    return row;
}
static NSString *XCAD28LedgerKey(NSString *account, NSDictionary *row) {
    if ([row[@"commentID"] length] && [row[@"noteID"] length] && [row[@"userID"] length])
        return [NSString stringWithFormat:@"%@/%@/%@/%@", account, row[@"commentID"], row[@"noteID"], row[@"userID"]];
    return [NSString stringWithFormat:@"%@/unresolved/%@", account, XCAD28Digest(row)];
}
static BOOL XCAD28OwnRoot(NSDictionary *row, NSString *account) {
    return [row[@"commentID"] length] && [row[@"noteID"] length] && [row[@"userID"] length] &&
        [row[@"ownRootStructuralCandidate"] boolValue] && [row[@"ownerID"] isEqual:account] &&
        ![row[@"userID"] isEqual:account] && ![row[@"referencePresent"] boolValue] &&
        [row[@"referenceFieldPresenceVerified"] boolValue] && [row[@"type"] doubleValue] == 166 &&
        [row[@"referenceRelationState"] integerValue] == 0 && ![row[@"noteIdentityConflict"] boolValue] &&
        ![row[@"titleCategoryContradiction"] boolValue];
}

static BOOL XCAD36ResolvedIdentity(NSDictionary *record, NSString *account) {
    NSDictionary *row = [record[@"identity"] isKindOfClass:NSDictionary.class] ? record[@"identity"] : @{};
    BOOL reference = [row[@"referencePresent"] boolValue];
    return [record[@"accountID"] isEqual:account] && [row[@"identityComplete"] boolValue] &&
        XCAD28ID(row[@"interactionID"]).length && XCAD28ID(row[@"commentID"]).length &&
        XCAD28ID(row[@"noteID"]).length && XCAD28ID(row[@"userID"]).length &&
        [row[@"ownerKnown"] boolValue] && XCAD28ID(row[@"ownerID"]).length &&
        [row[@"referenceFieldPresenceVerified"] boolValue] &&
        (!reference || XCAD28ID(row[@"parentCommentIDCandidate"]).length) &&
        XCAD28Number(row[@"timestampSecondsCandidate"]) && [row[@"timestampSecondsCandidate"] doubleValue] > 0 &&
        [row[@"pageIndependentIdentityObserved"] boolValue] && ![row[@"diagnosticOnly"] boolValue] &&
        ![row[@"noteIdentityConflict"] boolValue] && ![row[@"titleCategoryContradiction"] boolValue];
}

static BOOL XCAD36CheckpointSaved(NSDictionary *entry, NSDictionary *record) {
    NSDictionary *paging = [entry[@"adaptivePagingState"] isKindOfClass:NSDictionary.class] ? entry[@"adaptivePagingState"] : @{};
    NSString *operation = XCAD28ID(paging[@"lastCommittedOperationID"]);
    return operation.length && entry[@"completeReadReceipts"][operation] &&
        [paging[@"updatedAt"] doubleValue] >= [record[@"firstObservedAt"] doubleValue];
}

static BOOL XCAD36ProtectedRecord(NSDictionary *record, NSSet *window, NSDictionary *paging) {
    if ([window containsObject:record[@"ledgerKey"]]) return YES;
    NSString *interaction = record[@"identity"][@"interactionID"];
    if (!interaction.length) return YES;
    for (NSString *field in @[@"confirmedHeadMessageID", @"targetBoundaryMessageID", @"headMessageID",
        @"nextStart", @"unresolvedBoundaryMessageID"])
        if ([paging[field] isEqual:interaction]) return YES;
    return NO;
}

@implementation XCADurableInboxV33 {
    dispatch_queue_t _queue;
    NSURL *_directoryURL, *_stateURL;
    NSMutableDictionary *_state;
    NSError *_lastError;
    BOOL _loadBlocked, _storageFailure, _loadedExistingState;
    NSUInteger _loadedFileBytes, _legacyBooleanRepairCount;
    BOOL _legacyStateRepaired, _legacyBackupPreserved;
    NSString *_loadFailureReason;
    NSMutableSet *_boundAccountsThisProcess;
}

+ (instancetype)shared {
    static XCADurableInboxV33 *inbox;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inbox = [[self alloc] init]; });
    return inbox;
}
- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _queue = dispatch_queue_create("xyz.xhs-comment-assistant.durable-inbox-v28", DISPATCH_QUEUE_SERIAL);
    dispatch_queue_set_specific(_queue, &XCAD28QueueKey, (__bridge void *)self, NULL);
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
        inDomains:NSUserDomainMask].firstObject;
    // Stable across future plugin versions; diagnostic log retention cannot delete this journal.
    _directoryURL = [support URLByAppendingPathComponent:@"XHSCommentAssistantDurableInbox" isDirectory:YES];
    _stateURL = [_directoryURL URLByAppendingPathComponent:@"inbox-v1.json"];
    _state = [@{@"schemaVersion":@1, @"monitoringEnabled":@NO, @"enableAt":@0,
        @"enableEpoch":@0, @"batchSize":@1, @"currentAccountID":@"", @"accounts":[NSMutableDictionary dictionary]} mutableCopy];
    _boundAccountsThisProcess = [NSMutableSet set];
    [self load];
    return self;
}
- (void)sync:(dispatch_block_t)block {
    if (dispatch_get_specific(&XCAD28QueueKey) == (__bridge void *)self) block();
    else dispatch_sync(_queue, block);
}
- (BOOL)validLoadedState:(NSDictionary *)state {
    if (![state isKindOfClass:NSDictionary.class] || !XCAD28Number(state[@"schemaVersion"]) ||
        ![state[@"schemaVersion"] isEqual:@1] ||
        !XCAD28Bool(state[@"monitoringEnabled"]) || !XCAD28Number(state[@"batchSize"]) ||
        !XCAD28ValidBatch([state[@"batchSize"] doubleValue]) || !XCAD28Number(state[@"enableAt"]) ||
        [state[@"enableAt"] doubleValue] < 0 || !XCAD28Number(state[@"enableEpoch"]) ||
        [state[@"enableEpoch"] doubleValue] < 0 ||
        ![state[@"accounts"] isKindOfClass:NSDictionary.class] || [state[@"accounts"] count] > XCAD28MaxAccounts ||
        ![state[@"currentAccountID"] isKindOfClass:NSString.class] ||
        ([state[@"currentAccountID"] length] && !XCAD28ID(state[@"currentAccountID"]).length)) return NO;
    if ([state[@"monitoringEnabled"] boolValue] && [state[@"enableAt"] doubleValue] <= 0) return NO;
    for (NSString *account in state[@"accounts"]) {
        NSDictionary *entry = state[@"accounts"][account];
        if (!XCAD28ID(account).length || ![entry isKindOfClass:NSDictionary.class] ||
            ![entry[@"accountID"] isEqual:account] || ![entry[@"ledger"] isKindOfClass:NSDictionary.class] ||
            [entry[@"ledger"] count] > XCAD28MaxRecords || !XCAD28Number(entry[@"cutoffAt"]) ||
            !XCAD28Number(entry[@"enableEpoch"]) || !XCAD28Bool(entry[@"baselineEstablished"]) ||
            ![entry[@"lastWindowKeys"] isKindOfClass:NSArray.class] || [entry[@"lastWindowKeys"] count] > 128 ||
            ![entry[@"operationReceipts"] isKindOfClass:NSDictionary.class] ||
            [entry[@"operationReceipts"] count] > XCAD28MaxOperations ||
            ![entry[@"arrivalReceipts"] isKindOfClass:NSDictionary.class] ||
            [entry[@"arrivalReceipts"] count] > XCAD28MaxArrivalKeys) return NO;
        for (NSString *name in @[@"createdAt", @"cutoffAt", @"enableEpoch", @"lastAcceptedObservationAt",
                @"lastArrivalAt", @"lastAcceptedRequestAt", @"arrivalTriggerCount", @"pendingArrivalTriggerCount", @"noOverlapWindowCount",
                @"capacityRejectedRowCount", @"observationCount", @"uniqueRecordCount", @"newCandidateCount"])
            if (!XCAD28Number(entry[name]) || [entry[name] doubleValue] < 0) return NO;
        if (!XCAD28Bool(entry[@"baselineIsPartial"]) || !XCAD28Bool(entry[@"coverageUnresolved"]) ||
            !XCAD28Bool(entry[@"unresolvedArrivalCoverage"])) return NO;
        if (entry[@"adaptivePagingState"] && !XCAD31PagingStateValid(entry[@"adaptivePagingState"])) return NO;
        if (entry[@"completeReadReceipts"]) {
            NSDictionary *receipts = entry[@"completeReadReceipts"];
            if (![receipts isKindOfClass:NSDictionary.class] || receipts.count > XCAD28MaxOperations) return NO;
            for (id key in receipts)
                if (!XCAD28ID(key).length || !XCAD28Number(receipts[key]) || [receipts[key] doubleValue] <= 0) return NO;
        }
        for (id key in entry[@"lastWindowKeys"])
            if (![key isKindOfClass:NSString.class] || ![key length] || [key length] > 800) return NO;
        for (NSString *name in @[@"operationReceipts", @"arrivalReceipts"])
            for (id key in entry[name])
                if (!XCAD28ID(key).length || !XCAD28Number(entry[name][key]) || [entry[name][key] doubleValue] <= 0) return NO;
        for (NSString *key in entry[@"ledger"]) {
            id rawRecord = entry[@"ledger"][key];
            if (![rawRecord isKindOfClass:NSDictionary.class]) return NO;
            NSDictionary *record = rawRecord;
            id rawRow = record[@"identity"];
            if (![rawRow isKindOfClass:NSDictionary.class]) return NO;
            NSDictionary *row = rawRow;
            if (![row isEqual:XCAD28SafeRow(row)] ||
                ![record[@"accountID"] isEqual:account] || ![record[@"ledgerKey"] isEqual:key] ||
                ![key isEqual:XCAD28LedgerKey(account, XCAD28SafeRow(row))] ||
                ![@[@"baseline_known", @"historical", @"pending_analysis", @"freshness_unresolved",
                    @"structure_excluded", @"identity_unresolved"] containsObject:record[@"status"]]) return NO;
            for (NSString *name in @[@"firstObservedAt", @"lastObservedAt", @"observationCount", @"enableEpoch"])
                if (!XCAD28Number(record[name]) || [record[name] doubleValue] < 0) return NO;
            for (NSString *name in @[@"eligibleAfterCutoff", @"baselineObservation", @"candidateOnly", @"actionsInvoked"])
                if (!XCAD28Bool(record[name])) return NO;
            if (![record[@"candidateOnly"] boolValue] || [record[@"actionsInvoked"] boolValue]) return NO;
        }
    }
    return YES;
}
- (NSUInteger)repairLegacyBooleanRecords:(NSMutableDictionary *)state {
    NSDictionary *accounts = [state[@"accounts"] isKindOfClass:NSDictionary.class] ? state[@"accounts"] : nil;
    if (!accounts || accounts.count > XCAD28MaxAccounts) return 0;
    NSUInteger repaired = 0;
    for (id rawEntry in accounts.allValues) {
        if (![rawEntry isKindOfClass:NSMutableDictionary.class]) continue;
        NSDictionary *ledger = [rawEntry[@"ledger"] isKindOfClass:NSDictionary.class] ? rawEntry[@"ledger"] : nil;
        if (!ledger || ledger.count > XCAD28MaxRecords) continue;
        for (id rawRecord in ledger.allValues) {
            if (![rawRecord isKindOfClass:NSMutableDictionary.class]) continue;
            id flag = rawRecord[@"eligibleAfterCutoff"];
            if (XCAD29LegacyBooleanConvertible([flag isKindOfClass:NSNumber.class], XCAD28Bool(flag),
                [flag isKindOfClass:NSNumber.class] ? [flag doubleValue] : NAN)) {
                rawRecord[@"eligibleAfterCutoff"] = [flag boolValue] ? @YES : @NO;
                repaired++;
            }
        }
    }
    return repaired;
}
- (void)load {
    if (!_stateURL || ![NSFileManager.defaultManager fileExistsAtPath:_stateURL.path]) return;
    NSError *error;
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:_stateURL.path error:&error];
    _loadedFileBytes = [attributes[NSFileSize] unsignedLongLongValue];
    NSData *data = attributes && _loadedFileBytes <= XCAD28MaxBytes ?
        [NSData dataWithContentsOfURL:_stateURL options:0 error:&error] : nil;
    id decoded = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:&error] : nil;
    if ([self validLoadedState:decoded]) { _state = decoded; _loadedExistingState = YES; return; }
    if ([decoded isKindOfClass:NSMutableDictionary.class]) {
        NSUInteger repaired = [self repairLegacyBooleanRecords:decoded];
        if (repaired > 0 && [self validLoadedState:decoded]) {
            NSURL *backup = [_directoryURL URLByAppendingPathComponent:
                [NSString stringWithFormat:@"inbox-v1-before-bool-repair-%@.json", NSUUID.UUID.UUIDString]];
            if ([data writeToURL:backup options:NSDataWritingAtomic |
                NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:&error]) {
                _legacyBackupPreserved = YES;
                if ([self writeState:decoded error:&error]) {
                    _legacyBooleanRepairCount = repaired; _legacyStateRepaired = YES;
                    _loadedExistingState = YES; return;
                }
            }
        }
    }
    _loadBlocked = YES; _storageFailure = YES;
    _loadFailureReason = _loadedFileBytes > XCAD28MaxBytes ? @"file_byte_capacity_exceeded" :
        (!data ? @"file_read_failed" : (!decoded ? @"invalid_json" : @"schema_validation_or_repair_failed"));
    _lastError = error ?: XCAD28Error(1, @"收件箱存档校验未通过，原文件已保留，请导出日志。");
}
- (BOOL)writeState:(NSMutableDictionary *)candidate error:(NSError **)error {
    if (_loadBlocked) { if (error) *error = _lastError; return NO; }
    NSError *failure;
    NSData *data = [NSJSONSerialization dataWithJSONObject:candidate options:0 error:&failure];
    id roundTrip = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:&failure] : nil;
    if (data && ![self validLoadedState:roundTrip]) {
        _storageFailure = YES; _lastError = XCAD28Error(11, @"收件箱保存校验失败，原文件未改动。");
        if (error) *error = _lastError; return NO;
    }
    if (!data || data.length > XCAD28MaxBytes)
        failure = failure ?: XCAD28Error(2, @"Durable inbox reached its byte capacity; records were not evicted.");
    else if (!_directoryURL) failure = XCAD28Error(3, @"Application storage directory is unavailable.");
    else {
        NSFileManager *manager = NSFileManager.defaultManager;
        BOOL prepared = [manager createDirectoryAtURL:_directoryURL withIntermediateDirectories:YES
            attributes:@{NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication} error:&failure];
        if (prepared) prepared = [manager setAttributes:@{NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication}
            ofItemAtPath:_directoryURL.path error:&failure];
        if (prepared) prepared = [_directoryURL setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:&failure];
        if (prepared && [data writeToURL:_stateURL options:NSDataWritingAtomic |
                NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:&failure]) {
            _state = candidate; _storageFailure = NO; _lastError = nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                [NSNotificationCenter.defaultCenter postNotificationName:XCADurableInboxV33DidChangeNotification object:self];
            });
            return YES;
        }
    }
    _storageFailure = YES;
    _lastError = failure ?: XCAD28Error(4, @"Durable inbox could not be saved.");
    if (error) *error = _lastError;
    return NO;
}
- (BOOL)monitoringEnabled {
    __block BOOL enabled;
    [self sync:^{ enabled = !self->_loadBlocked && [self->_state[@"monitoringEnabled"] boolValue]; }];
    return enabled;
}
- (NSInteger)batchSize {
    __block NSInteger size;
    [self sync:^{ size = [self->_state[@"batchSize"] integerValue]; }];
    return size;
}
- (NSDictionary *)monitoringContext {
    __block NSDictionary *context;
    [self sync:^{
        NSString *account = self->_state[@"currentAccountID"] ?: @"";
        NSDictionary *entry = self->_state[@"accounts"][account];
        context = @{ @"accountID":account, @"enableEpoch":self->_state[@"enableEpoch"] ?: @0,
            @"cutoffAt":entry[@"cutoffAt"] ?: @0,
            @"monitoringEnabled":(!self->_loadBlocked && [self->_state[@"monitoringEnabled"] boolValue]) ? @YES : @NO,
            @"storageFailure":self->_storageFailure ? @YES : @NO };
    }];
    return context;
}
- (BOOL)setMonitoringEnabled:(BOOL)enabled error:(NSError **)error {
    __block BOOL saved = NO; __block NSError *failure;
    [self sync:^{
        if (self->_loadBlocked) { failure = self->_lastError; return; }
        if ([self->_state[@"monitoringEnabled"] boolValue] == enabled && !self->_storageFailure) { saved = YES; return; }
        NSMutableDictionary *candidate = XCAD28CopyJSON(self->_state, YES);
        candidate[@"monitoringEnabled"] = @(enabled);
        if (enabled && ![self->_state[@"monitoringEnabled"] boolValue]) {
            candidate[@"enableAt"] = @(NSDate.date.timeIntervalSince1970);
            candidate[@"enableEpoch"] = @([candidate[@"enableEpoch"] unsignedLongLongValue] + 1);
        }
        saved = [self writeState:candidate error:&failure];
    }];
    if (!saved && error) *error = failure;
    return saved;
}
- (BOOL)setBatchSize:(NSInteger)size error:(NSError **)error {
    if (!XCAD28ValidBatch((double)size)) { if (error) *error = XCAD28Error(5, @"Batch size must be an integer from 1 to 20."); return NO; }
    __block BOOL saved; __block NSError *failure;
    [self sync:^{
        NSMutableDictionary *candidate = XCAD28CopyJSON(self->_state, YES);
        candidate[@"batchSize"] = @(size);
        saved = [self writeState:candidate error:&failure];
    }];
    if (!saved && error) *error = failure;
    return saved;
}
- (NSMutableDictionary *)newAccount:(NSString *)account now:(double)now candidate:(NSDictionary *)candidate {
    BOOL epochAlreadyBound = NO;
    for (NSDictionary *existing in [candidate[@"accounts"] allValues])
        if ([existing[@"enableEpoch"] isEqual:candidate[@"enableEpoch"]]) { epochAlreadyBound = YES; break; }
    double cutoff = XCAD44NewAccountCutoff([candidate[@"enableAt"] doubleValue], now, epochAlreadyBound);
    return [@{@"accountID":account, @"cutoffAt":@(cutoff),
        @"enableEpoch":candidate[@"enableEpoch"] ?: @0, @"baselineEstablished":@NO,
        @"baselineIsPartial":@YES, @"ledger":[NSMutableDictionary dictionary],
        @"lastWindowKeys":[NSMutableArray array], @"lastAcceptedObservationAt":@0, @"lastAcceptedRequestAt":@0,
        @"operationReceipts":[NSMutableDictionary dictionary], @"arrivalReceipts":[NSMutableDictionary dictionary],
        @"arrivalTriggerCount":@0, @"pendingArrivalTriggerCount":@0, @"lastArrivalAt":@0,
        @"unresolvedArrivalCoverage":@NO,
        @"coverageUnresolved":@NO, @"noOverlapWindowCount":@0, @"capacityRejectedRowCount":@0,
        @"observationCount":@0, @"uniqueRecordCount":@0, @"newCandidateCount":@0,
        @"createdAt":@(now)} mutableCopy];
}
- (BOOL)beginAccount:(NSString *)account now:(NSTimeInterval)now {
    account = XCAD28ID(account);
    if (!account.length || !isfinite(now) || now <= 0) return NO;
    __block BOOL saved = NO;
    [self sync:^{
        NSMutableDictionary *candidate = XCAD28CopyJSON(self->_state, YES);
        NSMutableDictionary *accounts = candidate[@"accounts"], *entry = accounts[account];
        if (!entry && accounts.count >= XCAD28MaxAccounts) {
            self->_storageFailure = YES; self->_lastError = XCAD28Error(6, @"Account capacity reached; no account was removed."); return;
        }
        BOOL changed = ![candidate[@"currentAccountID"] isEqual:account] || !entry;
        if (!entry) { entry = [self newAccount:account now:now candidate:candidate]; accounts[account] = entry; }
        if (![self->_boundAccountsThisProcess containsObject:account]) {
            XCAD28Increment(entry, @"processBindCount", 1);
            if (self->_loadedExistingState && [candidate[@"monitoringEnabled"] boolValue])
                XCAD28Increment(entry, @"resumeAttemptCount", 1);
            entry[@"lastProcessBindAt"] = @(now);
            changed = YES;
        }
        if ([candidate[@"monitoringEnabled"] boolValue] && ![entry[@"enableEpoch"] isEqual:candidate[@"enableEpoch"]]) {
            entry[@"enableEpoch"] = candidate[@"enableEpoch"];
            entry[@"cutoffAt"] = candidate[@"enableAt"];
            entry[@"pendingArrivalTriggerCount"] = @0;
            if (!entry[@"adaptivePagingState"]) entry[@"adaptivePagingState"] = XCAD31SeedPagingState(entry);
            // A re-enable starts a fresh cutoff but never forgets known identities.
            entry[@"lastWindowKeys"] = [NSMutableArray array];
            changed = YES;
        }
        // Persist bootstrap before the first page can replace the legacy live window.
        if (!entry[@"adaptivePagingState"]) {
            entry[@"adaptivePagingState"] = XCAD31SeedPagingState(entry);
            changed = YES;
        }
        candidate[@"currentAccountID"] = account;
        saved = !changed && !self->_storageFailure ? YES : [self writeState:candidate error:nil];
        if (saved) [self->_boundAccountsThisProcess addObject:account];
    }];
    return saved;
}
- (BOOL)observeArrivalForAccount:(NSString *)account key:(NSString *)key at:(NSTimeInterval)at error:(NSError **)error {
    account = XCAD28ID(account); key = XCAD28ID(key);
    if (!account.length || !key.length || !isfinite(at) || at <= 0) {
        if (error) *error = XCAD28Error(7, @"Arrival account, receipt key, or timestamp is invalid."); return NO;
    }
    __block BOOL saved = NO; __block NSError *failure;
    [self sync:^{
        if (![self->_state[@"monitoringEnabled"] boolValue] || ![self->_state[@"currentAccountID"] isEqual:account]) return;
        NSMutableDictionary *candidate = XCAD28CopyJSON(self->_state, YES), *entry = candidate[@"accounts"][account];
        if (!entry) return;
        NSMutableDictionary *receipts = entry[@"arrivalReceipts"];
        if (receipts[key]) { saved = YES; return; }
        // Receipt compaction retains aggregate unresolved counts, not just the last push.
        if (receipts.count >= XCAD28MaxArrivalKeys) {
            NSString *oldest = [receipts keysSortedByValueUsingComparator:^NSComparisonResult(id a, id b) { return [a compare:b]; }].firstObject;
            if (oldest) [receipts removeObjectForKey:oldest];
            XCAD28Increment(entry, @"arrivalReceiptCompactionCount", 1);
        }
        receipts[key] = @(at);
        XCAD28Increment(entry, @"arrivalTriggerCount", 1); XCAD28Increment(entry, @"pendingArrivalTriggerCount", 1);
        entry[@"unresolvedArrivalCoverage"] = @YES;
        entry[@"lastArrivalAt"] = @(MAX(at, [entry[@"lastArrivalAt"] doubleValue]));
        saved = [self writeState:candidate error:&failure];
        if (!saved) {
            NSData *retainedData = [NSJSONSerialization dataWithJSONObject:candidate options:0 error:nil];
            if (retainedData.length <= XCAD28MaxBytes) self->_state = candidate;
        }
    }];
    if (!saved && error) *error = failure;
    return saved;
}
- (BOOL)observeMentionsRows:(NSArray<NSDictionary *> *)rows capture:(NSDictionary *)capture
                  baseline:(BOOL)baseline error:(NSError **)error {
    if (![capture isKindOfClass:NSDictionary.class]) {
        if (error) *error = XCAD28Error(8, @"Capture must be a dictionary."); return NO;
    }
    NSString *account = XCAD28ID(capture[@"accountID"]);
    double observedAt = XCAD28Number(capture[@"responseAt"]) ? [capture[@"responseAt"] doubleValue] : 0;
    double requestAt = XCAD28Number(capture[@"capturedAt"]) ? [capture[@"capturedAt"] doubleValue] : 0;
    if (![rows isKindOfClass:NSArray.class] || !account.length || observedAt <= 0 ||
        requestAt <= 0 || requestAt > observedAt || rows.count > 128) {
        if (error) *error = XCAD28Error(8, @"Observed list shape, account, or timestamp is invalid."); return NO;
    }
    __block BOOL saved = NO; __block NSError *failure;
    [self sync:^{
        if (![self->_state[@"monitoringEnabled"] boolValue] || ![self->_state[@"currentAccountID"] isEqual:account]) return;
        NSMutableDictionary *candidate = XCAD28CopyJSON(self->_state, YES), *entry = candidate[@"accounts"][account];
        if (!entry) return;
        NSMutableDictionary *ledger = entry[@"ledger"], *operations = entry[@"operationReceipts"];
        NSString *operation = XCAD28ID(capture[@"readProbeOperationID"]);
        if (!operation.length) operation = [NSString stringWithFormat:@"observed_%.6f", [capture[@"capturedAt"] doubleValue]];
        double requestedAt = requestAt;
        BOOL sameOperation = operations[operation] != nil;
        BOOL historyRead = [capture[@"historyReadProbe"] boolValue];
        BOOL initialBaseline = ![entry[@"baselineEstablished"] boolValue];
        BOOL verifiedRead = ![capture[@"diagnosticOnly"] boolValue] &&
            ([capture[@"pageIndependentRead"] boolValue] ||
             [capture[@"requestOriginVerified"] boolValue] || [capture[@"pluginReadProbe"] boolValue]);
        if (!verifiedRead) {
            failure = XCAD28Error(10, @"Diagnostic-only page data cannot establish durable comment freshness."); return;
        }
        NSMutableArray *window = [NSMutableArray array];
        NSSet *previousWindow = [NSSet setWithArray:entry[@"lastWindowKeys"] ?: @[]];
        NSUInteger overlap = 0, rejected = 0;
        for (id raw in rows) {
            if (![raw isKindOfClass:NSDictionary.class]) { rejected++; continue; }
            NSDictionary *row = XCAD28SafeRow(raw);
            if ([row[@"accountID"] length] && ![row[@"accountID"] isEqual:account]) { rejected++; continue; }
            NSString *ledgerKey = XCAD28LedgerKey(account, row);
            BOOL complete = [row[@"commentID"] length] && [row[@"noteID"] length] && [row[@"userID"] length];
            if (complete) {
                [window addObject:ledgerKey]; if ([previousWindow containsObject:ledgerKey]) overlap++;
            }
            NSMutableDictionary *record = ledger[ledgerKey];
            if (!XCAD28CanInsert(ledger.count, XCAD28MaxRecords, record != nil)) { rejected++; continue; }
            BOOL ownRoot = verifiedRead && XCAD28OwnRoot(row, account);
            XCAD28Disposition disposition = XCAD28Classify(ownRoot,
                [row[@"timestampSecondsCandidate"] doubleValue], [entry[@"cutoffAt"] doubleValue], observedAt);
            if (record) {
                record[@"lastObservedAt"] = @(MAX(observedAt, [record[@"lastObservedAt"] doubleValue]));
                if (!sameOperation) XCAD28Increment(record, @"observationCount", 1);
                NSDictionary *earlier = record[@"identity"];
                BOOL unresolvedStructure = ![earlier[@"referenceFieldPresenceVerified"] boolValue] ||
                    ![earlier[@"ownerID"] length];
                BOOL unresolvedTime = [earlier[@"timestampSecondsCandidate"] doubleValue] <= 0;
                BOOL priorUnresolved = [record[@"status"] isEqual:@"freshness_unresolved"] ||
                    ([record[@"status"] isEqual:@"structure_excluded"] && unresolvedStructure);
                if (priorUnresolved && (unresolvedStructure || unresolvedTime) &&
                    disposition == XCAD28PendingAnalysis && [record[@"enableEpoch"] isEqual:entry[@"enableEpoch"]]) {
                    record[@"identity"] = row; record[@"status"] = @"pending_analysis";
                    record[@"eligibleAfterCutoff"] = @YES; record[@"resolvedByLaterVerifiedEvidence"] = @YES;
                    XCAD28Increment(entry, @"newCandidateCount", 1);
                }
                continue;
            }
            NSString *status = !complete ? @"identity_unresolved" :
                disposition == XCAD28PendingAnalysis ? @"pending_analysis" :
                disposition == XCAD28FreshnessUnresolved ? @"freshness_unresolved" :
                disposition == XCAD28StructureExcluded ? @"structure_excluded" :
                initialBaseline ? @"baseline_known" : @"historical";
            record = [@{@"ledgerKey":ledgerKey, @"accountID":account, @"identity":row, @"status":status,
                @"firstObservedAt":@(observedAt), @"lastObservedAt":@(observedAt), @"observationCount":@1,
                @"enableEpoch":entry[@"enableEpoch"], @"eligibleAfterCutoff":disposition == XCAD28PendingAnalysis ? @YES : @NO,
                @"baselineObservation":@(initialBaseline), @"candidateOnly":@YES, @"actionsInvoked":@NO} mutableCopy];
            ledger[ledgerKey] = record;
            XCAD28Increment(entry, @"uniqueRecordCount", 1);
            if ([status isEqual:@"pending_analysis"]) XCAD28Increment(entry, @"newCandidateCount", 1);
            if (!complete || [status isEqual:@"freshness_unresolved"]) entry[@"coverageUnresolved"] = @YES;
        }
        BOOL truncated = [capture[@"projectionOrBodyTruncated"] boolValue] || [capture[@"bodyParseTruncated"] boolValue] ||
            [capture[@"responseBodyOverLimit"] boolValue] || [capture[@"rowsTruncated"] boolValue];
        if (rejected) {
            XCAD28Increment(entry, @"capacityRejectedRowCount", rejected); entry[@"coverageUnresolved"] = @YES;
        }
        BOOL forwardObservation = observedAt >= [entry[@"lastAcceptedObservationAt"] doubleValue] &&
            XCAD28RequestMayAdvance(requestedAt, [entry[@"lastAcceptedRequestAt"] doubleValue]);
        if (!historyRead && !sameOperation && forwardObservation && XCAD28CoverageUnknown(previousWindow.count > 0, overlap, window.count, truncated)) {
            entry[@"coverageUnresolved"] = @YES;
            if (previousWindow.count && window.count && !overlap) XCAD28Increment(entry, @"noOverlapWindowCount", 1);
        }
        if (!sameOperation) XCAD28Increment(entry, @"observationCount", 1);
        if (!historyRead && !sameOperation && forwardObservation && XCAD28MayAdvanceCheckpoint(1, rejected == 0, truncated, observedAt,
                [entry[@"lastAcceptedObservationAt"] doubleValue])) {
            entry[@"lastWindowKeys"] = window;
            entry[@"lastAcceptedObservationAt"] = @(observedAt);
            entry[@"lastAcceptedRequestAt"] = @(requestedAt);
            entry[@"baselineEstablished"] = @YES;
            entry[@"baselineEstablishedAt"] = initialBaseline ? @(observedAt) : (entry[@"baselineEstablishedAt"] ?: @(observedAt));
            // An accepted read resolves the trigger's read work, not comment delivery.
            if (XCAD28ReadResolvesArrival(requestedAt, [entry[@"lastArrivalAt"] doubleValue]))
                entry[@"pendingArrivalTriggerCount"] = @0;
        }
        // Evidence dedup is independent of advancing a coverage checkpoint.
        if (!sameOperation) {
            if (operations.count >= XCAD28MaxOperations) {
                NSString *oldest = [operations keysSortedByValueUsingComparator:^NSComparisonResult(id a, id b) { return [a compare:b]; }].firstObject;
                if (oldest) [operations removeObjectForKey:oldest];
                XCAD28Increment(entry, @"operationReceiptCompactionCount", 1);
            }
            operations[operation] = @(observedAt);
        }
        if (rejected == 0 && !truncated) {
            NSMutableDictionary *receipts = entry[@"completeReadReceipts"];
            if (!receipts) { receipts = [NSMutableDictionary dictionary]; entry[@"completeReadReceipts"] = receipts; }
            if (receipts.count >= XCAD28MaxOperations && !receipts[operation]) {
                NSString *oldest = [receipts keysSortedByValueUsingComparator:^NSComparisonResult(id a, id b) {
                    return [a compare:b];
                }].firstObject;
                if (oldest) [receipts removeObjectForKey:oldest];
            }
            receipts[operation] = @(observedAt);
        }
        entry[@"latestWindowSummary"] = @{@"observedAt":@(observedAt), @"observedRows":@(rows.count),
            @"identityRows":@(window.count), @"overlapCount":@(overlap), @"rejectedRows":@(rejected),
            @"sameOperationEvidence":@(sameOperation), @"truncated":@(truncated),
            @"effectiveWindowCount":XCAD28Number(capture[@"effectiveWindowCount"]) ? capture[@"effectiveWindowCount"] : @(rows.count),
            @"sourceRowCount":XCAD28Number(capture[@"sourceRowCount"]) ? capture[@"sourceRowCount"] : @(rows.count),
            @"requestedSize":XCAD28Number(capture[@"requestedSize"]) ? capture[@"requestedSize"] : @0,
            @"fullReturnedWindow":@([capture[@"fullReturnedWindow"] boolValue]),
            @"captureBaselineFlag":@(baseline), @"initialDurableBaseline":@(initialBaseline),
            @"historyReadProbe":@(historyRead), @"historyReadDoesNotAdvanceLiveWindow":@(historyRead)};
        saved = [self writeState:candidate error:&failure];
        if (!saved) {
            // Retain observed records in memory while refusing to move durable coverage.
            entry[@"lastAcceptedObservationAt"] = self->_state[@"accounts"][account][@"lastAcceptedObservationAt"] ?: @0;
            entry[@"lastAcceptedRequestAt"] = self->_state[@"accounts"][account][@"lastAcceptedRequestAt"] ?: @0;
            entry[@"lastWindowKeys"] = XCAD28CopyJSON(self->_state[@"accounts"][account][@"lastWindowKeys"] ?: @[], YES);
            entry[@"baselineEstablished"] = self->_state[@"accounts"][account][@"baselineEstablished"] ?: @NO;
            entry[@"pendingArrivalTriggerCount"] = self->_state[@"accounts"][account][@"pendingArrivalTriggerCount"] ?: @0;
            entry[@"operationReceipts"] = XCAD28CopyJSON(self->_state[@"accounts"][account][@"operationReceipts"] ?: @{}, YES);
            entry[@"completeReadReceipts"] = XCAD28CopyJSON(self->_state[@"accounts"][account][@"completeReadReceipts"] ?: @{}, YES);
            entry[@"coverageUnresolved"] = @YES;
            NSData *retainedData = [NSJSONSerialization dataWithJSONObject:candidate options:0 error:nil];
            if (retainedData.length <= XCAD28MaxBytes) self->_state = candidate;
            else {
                NSMutableDictionary *oldEntry = self->_state[@"accounts"][account];
                oldEntry[@"coverageUnresolved"] = @YES;
                XCAD28Increment(oldEntry, @"capacityRejectedRowCount", rows.count);
            }
            // Capacity failure remains visible; existing durable records are never evicted.
        } else if (rejected) {
            saved = NO; failure = XCAD28Error(9, @"Some observed rows could not enter the inbox; checkpoint was not advanced.");
        }
    }];
    if (!saved && error) *error = failure;
    return saved;
}
- (NSDictionary *)pagingStateForAccount:(NSString *)account {
    __block NSDictionary *state;
    [self sync:^{
        NSDictionary *entry = self->_state[@"accounts"][account];
        state = XCAD28CopyJSON(entry[@"adaptivePagingState"] ?: @{}, NO);
        if (state.count || self->_loadBlocked) return;
        // Upgrade from the last fully accepted live window before a new read replaces it.
        state = XCAD31SeedPagingState(entry);
    }];
    return state ?: @{};
}
- (BOOL)hasCommittedOperation:(NSString *)operation forAccount:(NSString *)account {
    __block BOOL committed = NO;
    [self sync:^{
        committed = !self->_loadBlocked && !self->_storageFailure && XCAD28ID(operation).length &&
            [self->_state[@"currentAccountID"] isEqual:account] &&
            self->_state[@"accounts"][account][@"completeReadReceipts"][operation] != nil;
    }];
    return committed;
}
- (NSArray<NSDictionary *> *)committedRecordsForMessageIDs:(NSArray<NSString *> *)messageIDs
                                                account:(NSString *)account operation:(NSString *)operation {
    if (!messageIDs.count || messageIDs.count > 128) return @[];
    __block NSArray *records = @[];
    [self sync:^{
        NSDictionary *entry = self->_state[@"accounts"][account];
        if (self->_storageFailure || self->_loadBlocked || ![self->_state[@"monitoringEnabled"] boolValue] ||
            ![self->_state[@"currentAccountID"] isEqual:account] || !entry[@"completeReadReceipts"][operation]) return;
        NSSet *wanted = [NSSet setWithArray:messageIDs];
        NSMutableArray *found = [NSMutableArray array];
        for (NSDictionary *record in [entry[@"ledger"] allValues]) {
            if (![wanted containsObject:record[@"identity"][@"interactionID"]] ||
                ![record[@"status"] isEqual:@"pending_analysis"] || ![record[@"eligibleAfterCutoff"] boolValue] ||
                ![record[@"enableEpoch"] isEqual:entry[@"enableEpoch"]]) continue;
            [found addObject:record];
        }
        records = XCAD28CopyJSON(found, NO) ?: @[];
    }];
    return records;
}
- (BOOL)deferCommittedOperation:(NSString *)operation account:(NSString *)account {
    __block BOOL saved = NO;
    [self sync:^{
        NSMutableDictionary *candidate = XCAD28CopyJSON(self->_state, YES);
        NSMutableDictionary *entry = candidate[@"accounts"][account];
        if (!entry || !XCAD28ID(operation).length) return;
        [entry[@"completeReadReceipts"] removeObjectForKey:operation];
        entry[@"coverageUnresolved"] = @YES;
        saved = [self writeState:candidate error:nil];
        if (!saved) [self->_state[@"accounts"][account][@"completeReadReceipts"] removeObjectForKey:operation];
    }];
    return saved;
}
- (BOOL)persistPagingState:(NSDictionary *)state forAccount:(NSString *)account error:(NSError **)error {
    if (!XCAD31PagingStateValid(state) || !XCAD28ID(account).length) {
        if (error) *error = XCAD28Error(12, @"Adaptive paging state did not pass validation."); return NO;
    }
    __block BOOL saved = NO; __block NSError *failure;
    [self sync:^{
        if (self->_loadBlocked || ![self->_state[@"monitoringEnabled"] boolValue] ||
            ![self->_state[@"currentAccountID"] isEqual:account]) {
            failure = XCAD28Error(13, @"Adaptive paging account is no longer active."); return;
        }
        NSMutableDictionary *candidate = XCAD28CopyJSON(self->_state, YES);
        NSMutableDictionary *entry = candidate[@"accounts"][account];
        if (!entry[@"completeReadReceipts"][state[@"lastCommittedOperationID"]]) {
            failure = XCAD28Error(14, @"Paging frontier cannot advance before the complete page is saved."); return;
        }
        entry[@"adaptivePagingState"] = XCAD28CopyJSON(state, YES);
        if ([state[@"unresolvedBoundaryMessageID"] length]) entry[@"coverageUnresolved"] = @YES;
        saved = [self writeState:candidate error:&failure];
    }];
    if (!saved && error) *error = failure;
    return saved;
}
- (NSArray<NSDictionary *> *)compactableRecordsForAccount:(NSString *)account {
    if (!XCAD28ID(account).length) return @[];
    __block NSArray *records = @[];
    [self sync:^{
        NSDictionary *entry = self->_state[@"accounts"][account];
        if (self->_loadBlocked || ![self->_state[@"currentAccountID"] isEqual:account]) return;
        NSSet *window = [NSSet setWithArray:entry[@"lastWindowKeys"] ?: @[]];
        NSDictionary *paging = entry[@"adaptivePagingState"] ?: @{};
        NSMutableArray *candidates = [NSMutableArray array];
        for (NSDictionary *record in [entry[@"ledger"] allValues]) {
            NSString *status = [record[@"status"] isKindOfClass:NSString.class] ? record[@"status"] : @"";
            if (XCAI36CompactionMayRemove(status.UTF8String, XCAD36ResolvedIdentity(record, account),
                XCAD36CheckpointSaved(entry, record), XCAD36ProtectedRecord(record, window, paging), 1))
                [candidates addObject:record];
        }
        records = XCAD28CopyJSON(candidates, NO) ?: @[];
    }];
    return records;
}
- (BOOL)compactLedgerKeys:(NSArray<NSString *> *)acknowledgedKeys account:(NSString *)account error:(NSError **)error {
    if (!XCAD28ID(account).length || ![acknowledgedKeys isKindOfClass:NSArray.class] || acknowledgedKeys.count > XCAD28MaxRecords) {
        if (error) *error = XCAD28Error(15, @"Compaction account or acknowledged keys are invalid."); return NO;
    }
    for (id key in acknowledgedKeys) if (![key isKindOfClass:NSString.class] || ![key length] || [key length] > 800) {
        if (error) *error = XCAD28Error(15, @"Compaction ledger key is invalid."); return NO;
    }
    __block BOOL saved = NO; __block NSError *failure;
    [self sync:^{
        if (self->_loadBlocked || ![self->_state[@"currentAccountID"] isEqual:account]) {
            failure = XCAD28Error(16, @"Compaction account is no longer active."); return;
        }
        NSMutableDictionary *candidate = XCAD28CopyJSON(self->_state, YES);
        NSMutableDictionary *entry = candidate[@"accounts"][account], *ledger = entry[@"ledger"];
        NSSet *acknowledged = [NSSet setWithArray:acknowledgedKeys];
        NSSet *window = [NSSet setWithArray:entry[@"lastWindowKeys"] ?: @[]];
        NSDictionary *paging = entry[@"adaptivePagingState"] ?: @{};
        NSUInteger removed = 0;
        for (NSString *key in ledger.allKeys) {
            NSDictionary *record = ledger[key];
            NSString *status = [record[@"status"] isKindOfClass:NSString.class] ? record[@"status"] : @"";
            if (!XCAI36CompactionMayRemove(status.UTF8String, XCAD36ResolvedIdentity(record, account),
                XCAD36CheckpointSaved(entry, record), XCAD36ProtectedRecord(record, window, paging),
                [acknowledged containsObject:key])) continue;
            [ledger removeObjectForKey:key]; removed++;
        }
        if (!removed) { saved = YES; return; }
        XCAD28Increment(entry, @"compactedRecordCount", removed);
        entry[@"lastCompactionAt"] = @(NSDate.date.timeIntervalSince1970);
        saved = [self writeState:candidate error:&failure];
    }];
    if (!saved && error) *error = failure;
    return saved;
}
- (NSDictionary *)snapshot {
    __block NSDictionary *out;
    [self sync:^{
        NSMutableDictionary *snapshot = XCAD28CopyJSON(self->_state, YES);
        snapshot[@"storageFailure"] = @(self->_storageFailure);
        snapshot[@"loadedExistingState"] = @(self->_loadedExistingState);
        snapshot[@"loadedFileBytes"] = @(self->_loadedFileBytes);
        snapshot[@"loadFailureReason"] = self->_loadFailureReason ?: @"";
        snapshot[@"legacyBooleanRepairCount"] = @(self->_legacyBooleanRepairCount);
        snapshot[@"legacyStateRepaired"] = @(self->_legacyStateRepaired);
        snapshot[@"legacyBackupPreserved"] = @(self->_legacyBackupPreserved);
        snapshot[@"loadBlocked"] = @(self->_loadBlocked);
        snapshot[@"lastStorageError"] = self->_lastError ?
            @{ @"domain":self->_lastError.domain ?: @"", @"code":@(self->_lastError.code) } : @{};
        snapshot[@"maxBytes"] = @(XCAD28MaxBytes); snapshot[@"maxRecordsPerAccount"] = @(XCAD28MaxRecords);
        snapshot[@"maxAccounts"] = @(XCAD28MaxAccounts); snapshot[@"actionsInvoked"] = @NO;
        snapshot[@"continuousCoverageProven"] = @NO; snapshot[@"exactlyOnceExecutionProven"] = @NO;
        snapshot[@"arrivalResolutionMeansAcceptedReadOnly"] = @YES;
        snapshot[@"arrivalCaptureCompletenessProven"] = @NO;
        snapshot[@"cutoffSurvivesProcessRestart"] = @YES;
        snapshot[@"knownIdentityRetentionPolicy"] = @"no_eviction_capacity_failure_visible";
        for (NSString *account in snapshot[@"accounts"]) {
            NSMutableDictionary *entry = snapshot[@"accounts"][account];
            NSMutableDictionary *counts = [NSMutableDictionary dictionary];
            NSMutableArray *pendingIDs = [NSMutableArray array];
            NSUInteger enabledEpochCandidates = 0;
            for (NSDictionary *record in [entry[@"ledger"] allValues]) {
                XCAD28Increment(counts, record[@"status"], 1);
                if ([record[@"status"] isEqual:@"pending_analysis"]) {
                    [pendingIDs addObject:record[@"identity"][@"commentID"] ?: @""];
                    if ([record[@"enableEpoch"] isEqual:entry[@"enableEpoch"]]) enabledEpochCandidates++;
                }
            }
            entry[@"statusCounts"] = counts;
            entry[@"pendingCommentIDs"] = pendingIDs;
            entry[@"pendingRecordCount"] = @(pendingIDs.count);
            entry[@"enabledEpochCandidateCount"] = @(enabledEpochCandidates);
            entry[@"knownRecordCount"] = @([entry[@"ledger"] count]);
            entry[@"lastReadDurableAt"] = entry[@"lastAcceptedObservationAt"] ?: @0;
        }
        snapshot[@"currentAccount"] = snapshot[@"accounts"][snapshot[@"currentAccountID"]] ?: @{};
        out = XCAD28CopyJSON(snapshot, NO) ?: @{};
    }];
    return out;
}
@end
