#import "XCAWorkflowStore.h"
#import "XCAWorkflowJournalPolicyV11.h"
#import <CoreFoundation/CoreFoundation.h>
#import <dispatch/dispatch.h>
#import <math.h>
#import <errno.h>
#import <fcntl.h>
#import <unistd.h>

NSString * const XCAWorkflowStoreErrorDomain = @"XHSCommentAssistant.WorkflowV11";
static const NSUInteger XCAWorkflowMaximumBytes = 2 * 1024 * 1024;

static BOOL XCAWorkflowFail(NSError **error, NSInteger code, NSString *reason) {
    if (error) *error = [NSError errorWithDomain:XCAWorkflowStoreErrorDomain code:code
                                      userInfo:@{NSLocalizedDescriptionKey:reason}];
    return NO;
}

static BOOL XCAWorkflowID(id value) {
    return [value isKindOfClass:NSString.class] && [value length] > 0 && [value length] <= 256 &&
        [value rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location == NSNotFound &&
        [value rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound;
}

static BOOL XCAWorkflowInteger(id value, NSUInteger maximum) {
    if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
    double number = [value doubleValue];
    return isfinite(number) && number >= 0 && floor(number) == number && number <= maximum;
}

static BOOL XCAWorkflowTime(id value) {
    if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
    double time = [value doubleValue];
    return isfinite(time) && time >= 0;
}

static BOOL XCAWorkflowTemplates(id value) {
    if (![value isKindOfClass:NSArray.class] || [value count] > 20) return NO;
    NSUInteger total = 0;
    for (id text in value) {
        if (![text isKindOfClass:NSString.class] || [text length] > 4000 ||
            [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] length] == 0) return NO;
        total += [text length];
    }
    return total <= 64000;
}

static NSArray<NSString *> *XCAWorkflowStages(void) {
    return @[@"claimed", @"follow_pending", @"followed", @"card_pending", @"card_sent",
             @"text_pending", @"text_sent", @"completed", @"blocked"];
}

static NSString *XCAWorkflowPair(NSString *accountID, NSString *userID) {
    NSData *encoded = [NSJSONSerialization dataWithJSONObject:@[accountID, userID] options:0 error:NULL];
    return [[NSString alloc] initWithData:encoded encoding:NSUTF8StringEncoding];
}

static BOOL XCAWorkflowJSON(id value, NSUInteger depth) {
    if (depth > 4) return NO;
    if (value == NSNull.null) return YES;
    if ([value isKindOfClass:NSString.class]) return [value length] <= 4096;
    if ([value isKindOfClass:NSNumber.class]) return isfinite([value doubleValue]);
    if ([value isKindOfClass:NSArray.class]) {
        if ([value count] > 64) return NO;
        for (id child in value) if (!XCAWorkflowJSON(child, depth + 1)) return NO;
        return YES;
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        if ([value count] > 64) return NO;
        for (id key in value) {
            if (![key isKindOfClass:NSString.class] || [key length] > 128) return NO;
            NSString *lower = [key lowercaseString];
            for (NSString *secret in @[@"token", @"password", @"cookie", @"authorization", @"credential", @"secret"])
                if ([lower containsString:secret]) return NO;
            if (!XCAWorkflowJSON(value[key], depth + 1)) return NO;
        }
        return YES;
    }
    return NO;
}

static id XCAWorkflowCopy(id value) {
    if (!value) return nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:0 error:NULL];
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
}

static BOOL XCAWorkflowDetails(id value) {
    if (![value isKindOfClass:NSDictionary.class] || !XCAWorkflowJSON(value, 0)) return NO;
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:0 error:NULL];
    return data && data.length <= 16384;
}

static BOOL XCAWorkflowWrite(NSData *data, NSURL *url, BOOL *possiblyCommitted, NSError **error) {
    *possiblyCommitted = NO;
    NSString *temporary = [url.path stringByAppendingFormat:@".%@.tmp", NSUUID.UUID.UUIDString];
    int descriptor = open(temporary.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL, 0600);
    if (descriptor < 0) return XCAWorkflowFail(error, 11, @"workflow_atomic_file_creation_failed");
    const uint8_t *bytes = data.bytes;
    NSUInteger remaining = data.length;
    BOOL success = YES;
    while (remaining > 0) {
        ssize_t written = write(descriptor, bytes, remaining);
        if (written < 0 && errno == EINTR) continue;
        if (written <= 0) { success = NO; break; }
        bytes += written;
        remaining -= (NSUInteger)written;
    }
    if (success && fsync(descriptor) != 0) success = NO;
    if (close(descriptor) != 0) success = NO;
    if (success) {
        success = rename(temporary.fileSystemRepresentation, url.path.fileSystemRepresentation) == 0;
        *possiblyCommitted = success;
    }
    if (!success) {
        unlink(temporary.fileSystemRepresentation);
        return XCAWorkflowFail(error, 11, @"workflow_atomic_write_failed");
    }
    int directory = open(url.URLByDeletingLastPathComponent.path.fileSystemRepresentation, O_RDONLY);
    if (directory < 0) return XCAWorkflowFail(error, 11, @"workflow_directory_sync_failed");
    int syncResult = fsync(directory);
    int syncError = errno;
    close(directory);
    // Some filesystem implementations do not support syncing a directory.
    if (syncResult != 0 && syncError != EINVAL && syncError != ENOTSUP)
        return XCAWorkflowFail(error, 11, @"workflow_directory_sync_failed");
    return YES;
}

static NSDictionary *XCAWorkflowComment(NSDictionary *input, NSString *accountID, NSString *userID) {
    if (![input isKindOfClass:NSDictionary.class] || !XCAWorkflowID(input[@"commentID"]) ||
        !XCAWorkflowID(input[@"noteID"]) || ![input[@"userID"] isEqual:userID]) return nil;
    if (input[@"accountID"] && ![input[@"accountID"] isEqual:accountID]) return nil;
    NSMutableDictionary *result = [@{@"commentID":input[@"commentID"], @"noteID":input[@"noteID"],
                                     @"accountID":accountID, @"userID":userID} mutableCopy];
    for (NSString *key in @[@"authorID", @"parentCommentID", @"replyToCommentID"]) {
        if (input[key]) {
            if (!XCAWorkflowID(input[key])) return nil;
            result[key] = input[key];
        }
    }
    if (input[@"timestamp"] && XCAWorkflowTime(input[@"timestamp"])) result[@"timestamp"] = input[@"timestamp"];
    return XCAWorkflowCopy(result);
}

static BOOL XCAWorkflowValidRecord(NSDictionary *record) {
    if (![record isKindOfClass:NSDictionary.class] || !XCAWorkflowID(record[@"accountID"]) ||
        !XCAWorkflowID(record[@"userID"]) || ![XCAWorkflowStages() containsObject:record[@"stage"]] ||
        !XCAWorkflowID(record[@"operationID"]) || !XCAWorkflowTime(record[@"createdAt"]) ||
        !XCAWorkflowTime(record[@"updatedAt"]) || !XCAWorkflowTemplates(record[@"templates"]) ||
        [record[@"templates"] count] == 0 || !XCAWorkflowInteger(record[@"textIndex"], [record[@"templates"] count]) ||
        !XCAWorkflowDetails(record[@"details"]) || ![record[@"history"] isKindOfClass:NSArray.class] ||
        [record[@"history"] count] > 64) return NO;
    if (!XCAWorkflowComment(record[@"comment"], record[@"accountID"], record[@"userID"])) return NO;
    for (NSDictionary *entry in record[@"history"]) {
        if (![entry isKindOfClass:NSDictionary.class] || ![XCAWorkflowStages() containsObject:entry[@"stage"]] ||
            !XCAWorkflowID(entry[@"operationID"]) || !XCAWorkflowTime(entry[@"time"]) ||
            !XCAWorkflowInteger(entry[@"textIndex"], [record[@"templates"] count]) ||
            !XCAWorkflowDetails(entry[@"details"])) return NO;
    }
    if ([record[@"stage"] isEqual:@"completed"] && [record[@"textIndex"] unsignedIntegerValue] != [record[@"templates"] count]) return NO;
    return YES;
}

@interface XCAWorkflowStore () {
    NSURL *_fileURL;
    NSArray<NSString *> *_savedTemplates;
    NSDictionary<NSString *, NSDictionary *> *_records;
    BOOL _storageUnavailable;
}
@end

@implementation XCAWorkflowStore

+ (instancetype)shared {
    static XCAWorkflowStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [XCAWorkflowStore new]; });
    return store;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _savedTemplates = @[];
    _records = @{};
    NSURL *documents = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    if (!documents) { _storageUnavailable = YES; return self; }
    _fileURL = [documents URLByAppendingPathComponent:@"XCAWorkflowV11.json"];
    if (![NSFileManager.defaultManager fileExistsAtPath:_fileURL.path]) return self;
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:_fileURL.path error:NULL];
    if (!attributes || [attributes[NSFileSize] unsignedLongLongValue] > XCAWorkflowMaximumBytes) {
        _storageUnavailable = YES;
        return self;
    }
    NSData *data = [NSData dataWithContentsOfURL:_fileURL options:0 error:NULL];
    NSDictionary *root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    if (![root isKindOfClass:NSDictionary.class] || !XCAWorkflowInteger(root[@"schemaVersion"], 11) ||
        [root[@"schemaVersion"] integerValue] != 11 || !XCAWorkflowTemplates(root[@"templates"]) ||
        ![root[@"records"] isKindOfClass:NSArray.class]) {
        _storageUnavailable = YES;
        return self;
    }
    NSMutableDictionary *records = [NSMutableDictionary dictionary];
    for (NSDictionary *record in root[@"records"]) {
        if (!XCAWorkflowValidRecord(record)) { _storageUnavailable = YES; return self; }
        NSString *key = XCAWorkflowPair(record[@"accountID"], record[@"userID"]);
        if (!key || records[key]) { _storageUnavailable = YES; return self; }
        records[key] = record;
    }
    _savedTemplates = [root[@"templates"] copy];
    _records = [records copy];
    [self reconcileAfterRestart];
    return self;
}

- (BOOL)commitRecords:(NSDictionary *)records templates:(NSArray *)templates error:(NSError **)error {
    if (_storageUnavailable || !_fileURL) return XCAWorkflowFail(error, 10, @"workflow_storage_unavailable");
    NSArray *keys = [[records allKeys] sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:keys.count];
    for (NSString *key in keys) [ordered addObject:records[key]];
    NSDictionary *root = @{@"schemaVersion":@11, @"templates":templates, @"records":ordered};
    NSError *serializationError = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:root options:0 error:&serializationError];
    if (!data) return XCAWorkflowFail(error, 11, @"workflow_serialization_failed");
    if (data.length > XCAWorkflowMaximumBytes) return XCAWorkflowFail(error, 12, @"workflow_storage_full_no_records_dropped");
    BOOL possiblyCommitted = NO;
    if (!XCAWorkflowWrite(data, _fileURL, &possiblyCommitted, error)) {
        if (possiblyCommitted) _storageUnavailable = YES;
        return NO;
    }
    _savedTemplates = [templates copy];
    _records = [records copy];
    return YES;
}

- (NSArray<NSString *> *)templates {
    @synchronized (self) { return XCAWorkflowCopy(_savedTemplates); }
}

- (BOOL)saveTemplates:(NSArray<NSString *> *)templates error:(NSError **)error {
    if (!XCAWorkflowTemplates(templates)) return XCAWorkflowFail(error, 1, @"invalid_templates");
    NSArray *copy = XCAWorkflowCopy(templates);
    @synchronized (self) { return [self commitRecords:_records templates:copy error:error]; }
}

- (NSDictionary *)recordForAccount:(NSString *)accountID userID:(NSString *)userID {
    if (!XCAWorkflowID(accountID) || !XCAWorkflowID(userID)) return nil;
    @synchronized (self) { return XCAWorkflowCopy(_records[XCAWorkflowPair(accountID, userID)]); }
}

- (BOOL)beginUser:(NSString *)userID account:(NSString *)accountID comment:(NSDictionary *)comment error:(NSError **)error {
    if (!XCAWorkflowID(accountID) || !XCAWorkflowID(userID)) return XCAWorkflowFail(error, 1, @"invalid_account_or_user_id");
    NSDictionary *chosen = XCAWorkflowComment(comment, accountID, userID);
    if (!chosen) return XCAWorkflowFail(error, 1, @"invalid_chosen_comment_identity");
    @synchronized (self) {
        if (_storageUnavailable) return XCAWorkflowFail(error, 10, @"workflow_storage_unavailable");
        NSString *key = XCAWorkflowPair(accountID, userID);
        if (_records[key]) return XCAWorkflowFail(error, 2, @"user_already_reserved_or_processed");
        if (_savedTemplates.count == 0) return XCAWorkflowFail(error, 3, @"templates_required");
        NSNumber *now = @(NSDate.date.timeIntervalSince1970);
        NSString *operation = NSUUID.UUID.UUIDString;
        NSDictionary *record = @{@"accountID":accountID, @"userID":userID, @"comment":chosen,
            @"stage":@"claimed", @"operationID":operation, @"createdAt":now, @"updatedAt":now,
            @"templates":_savedTemplates, @"textIndex":@0, @"details":@{},
            @"history":@[@{@"stage":@"claimed", @"operationID":operation, @"time":now, @"textIndex":@0, @"details":@{}}]};
        NSMutableDictionary *records = [_records mutableCopy];
        records[key] = record;
        return [self commitRecords:records templates:_savedTemplates error:error];
    }
}

- (BOOL)updateUser:(NSString *)userID account:(NSString *)accountID stage:(NSString *)stage details:(NSDictionary *)details error:(NSError **)error {
    if (!XCAWorkflowID(accountID) || !XCAWorkflowID(userID) || ![XCAWorkflowStages() containsObject:stage] ||
        !XCAWorkflowDetails(details)) return XCAWorkflowFail(error, 1, @"invalid_workflow_update");
    NSDictionary *copiedDetails = XCAWorkflowCopy(details);
    @synchronized (self) {
        if (_storageUnavailable) return XCAWorkflowFail(error, 10, @"workflow_storage_unavailable");
        NSString *key = XCAWorkflowPair(accountID, userID);
        NSDictionary *old = _records[key];
        if (!old) return XCAWorkflowFail(error, 4, @"user_reservation_missing");
        NSString *previous = old[@"stage"];
        if ([previous isEqual:@"completed"] || [previous isEqual:@"blocked"])
            return XCAWorkflowFail(error, 5, @"terminal_workflow_must_not_resume");
        XCAJournalStage previousStage = XCAJournalParseStage(previous.UTF8String);
        XCAJournalStage nextStage = XCAJournalParseStage(stage.UTF8String);
        if (!XCAJournalTransitionAllowed(previousStage, nextStage))
            return XCAWorkflowFail(error, 5, @"invalid_workflow_stage_transition");
        NSUInteger index = [old[@"textIndex"] unsignedIntegerValue];
        NSUInteger count = [old[@"templates"] count];
        size_t updatedIndex = index;
        if (!XCAJournalTextProgress(nextStage, index, count, &updatedIndex))
            return XCAWorkflowFail(error, 6, @"invalid_text_progress");
        index = updatedIndex;
        if (copiedDetails[@"textIndex"] && (!XCAWorkflowInteger(copiedDetails[@"textIndex"], count) ||
            [copiedDetails[@"textIndex"] unsignedIntegerValue] != index)) return XCAWorkflowFail(error, 6, @"text_index_mismatch");
        if (copiedDetails[@"operationID"] && ![copiedDetails[@"operationID"] isEqual:old[@"operationID"]])
            return XCAWorkflowFail(error, 7, @"stale_operation_callback");
        if (!XCAJournalConfirmationAllowed(nextStage,
            [copiedDetails[@"operationID"] isEqual:old[@"operationID"]],
            [copiedDetails[@"ackConfirmed"] isEqual:@YES],
            [copiedDetails[@"alreadyFollowed"] isEqual:@YES] || [copiedDetails[@"resultConfirmed"] isEqual:@YES]))
            return XCAWorkflowFail(error, 7, nextStage == XCAJournalFollowed ?
                @"confirmed_follow_state_required" : @"matching_confirmed_send_result_required");
        NSString *operation = old[@"operationID"];
        if ([@[@"follow_pending", @"card_pending", @"text_pending"] containsObject:stage]) operation = NSUUID.UUID.UUIDString;
        NSNumber *now = @(NSDate.date.timeIntervalSince1970);
        NSMutableDictionary *record = [old mutableCopy];
        record[@"stage"] = stage;
        record[@"operationID"] = operation;
        record[@"textIndex"] = @(index);
        record[@"updatedAt"] = now;
        record[@"details"] = copiedDetails;
        NSMutableArray *history = [old[@"history"] mutableCopy];
        if (history.count >= 64) return XCAWorkflowFail(error, 12, @"workflow_history_full");
        [history addObject:@{@"stage":stage, @"operationID":operation, @"time":now, @"textIndex":@(index), @"details":copiedDetails}];
        record[@"history"] = history;
        NSMutableDictionary *records = [_records mutableCopy];
        records[key] = record;
        return [self commitRecords:records templates:_savedTemplates error:error];
    }
}

- (NSUInteger)completedCountForAccount:(NSString *)accountID {
    if (!XCAWorkflowID(accountID)) return 0;
    @synchronized (self) {
        NSUInteger count = 0;
        for (NSDictionary *record in _records.allValues)
            if ([record[@"accountID"] isEqual:accountID] && [record[@"stage"] isEqual:@"completed"]) ++count;
        return count;
    }
}

- (BOOL)clearAccount:(NSString *)accountID error:(NSError **)error {
    if (!XCAWorkflowID(accountID)) return XCAWorkflowFail(error, 1, @"invalid_account_id");
    @synchronized (self) {
        NSMutableDictionary *records = [_records mutableCopy];
        for (NSString *key in _records) {
            NSDictionary *record = _records[key];
            if (![record[@"accountID"] isEqual:accountID]) continue;
            if (![@[@"completed", @"blocked"] containsObject:record[@"stage"]])
                return XCAWorkflowFail(error, 8, @"active_workflow_must_stop_before_clear");
            [records removeObjectForKey:key];
        }
        return [self commitRecords:records templates:_savedTemplates error:error];
    }
}

- (void)reconcileAfterRestart {
    @synchronized (self) {
        if (_storageUnavailable) return;
        NSMutableDictionary *records = [_records mutableCopy];
        BOOL changed = NO;
        for (NSString *key in _records) {
            NSDictionary *old = _records[key];
            if (!XCAJournalNeedsRestartBlock(XCAJournalParseStage([old[@"stage"] UTF8String]))) continue;
            // A native side effect may have succeeded before its result reached disk.
            NSMutableDictionary *record = [old mutableCopy];
            NSDictionary *details = @{@"reason":@"process_restarted_unfinished_workflow", @"previousStage":old[@"stage"], @"requiresManualReview":@YES};
            NSNumber *now = @(NSDate.date.timeIntervalSince1970);
            record[@"stage"] = @"blocked";
            record[@"updatedAt"] = now;
            record[@"details"] = details;
            NSMutableArray *history = [old[@"history"] mutableCopy];
            if (history.count >= 64) { _storageUnavailable = YES; return; }
            [history addObject:@{@"stage":@"blocked", @"operationID":old[@"operationID"], @"time":now,
                                 @"textIndex":old[@"textIndex"], @"details":details}];
            record[@"history"] = history;
            records[key] = record;
            changed = YES;
        }
        if (changed && ![self commitRecords:records templates:_savedTemplates error:NULL]) _storageUnavailable = YES;
    }
}

- (NSArray<NSDictionary *> *)exportRecordsForAccount:(NSString *)accountID {
    if (!XCAWorkflowID(accountID)) return @[];
    @synchronized (self) {
        NSMutableArray *result = [NSMutableArray array];
        for (NSString *key in [[_records allKeys] sortedArrayUsingSelector:@selector(compare:)])
            if ([_records[key][@"accountID"] isEqual:accountID]) [result addObject:_records[key]];
        return XCAWorkflowCopy(result);
    }
}

@end
