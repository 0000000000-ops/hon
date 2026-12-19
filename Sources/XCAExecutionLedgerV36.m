#import "XCAExecutionLedgerV36.h"
#import <sqlite3.h>

static NSDictionary *XCALedgerDictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}

@interface XCAExecutionLedgerV36 ()
@property(nonatomic) sqlite3 *database;
@property(nonatomic, readwrite) BOOL ready;
@property(nonatomic) dispatch_queue_t queue;
@end

@implementation XCAExecutionLedgerV36
+ (instancetype)shared { static id instance; static dispatch_once_t once; dispatch_once(&once,^{ instance = [self new]; }); return instance; }
- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("xyz.xhs-comment-assistant.execution-ledger-v36",DISPATCH_QUEUE_SERIAL);
        NSString *directory = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject
            stringByAppendingPathComponent:@"XHSCommentAssistantV36"];
        BOOL directoryReady = [NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
        NSString *path = [directory stringByAppendingPathComponent:@"execution.sqlite3"];
        if (directoryReady && sqlite3_open_v2(path.UTF8String,&_database,SQLITE_OPEN_READWRITE|SQLITE_OPEN_CREATE|SQLITE_OPEN_FULLMUTEX,NULL) == SQLITE_OK) {
            sqlite3_busy_timeout(_database,5000);
            _ready = sqlite3_exec(_database,"PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; CREATE TABLE IF NOT EXISTS execution (key TEXT PRIMARY KEY, account TEXT NOT NULL, epoch INTEGER NOT NULL, cutoff REAL NOT NULL, phase TEXT NOT NULL, payload BLOB NOT NULL); CREATE INDEX IF NOT EXISTS execution_scope ON execution(account,epoch,cutoff); CREATE TABLE IF NOT EXISTS migration (id INTEGER PRIMARY KEY);",NULL,NULL,NULL) == SQLITE_OK;
        }
    }
    return self;
}
- (void)dealloc { if (_database) sqlite3_close(_database); }
- (BOOL)writeEntry:(NSDictionary *)entry key:(NSString *)key {
    if (!self.ready || ![key isKindOfClass:NSString.class] || !key.length || ![entry isKindOfClass:NSDictionary.class] ||
        ![entry[@"accountID"] isKindOfClass:NSString.class] || ![entry[@"phase"] isKindOfClass:NSString.class]) return NO;
    NSData *payload = [NSPropertyListSerialization dataWithPropertyList:entry format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    if (!payload) return NO;
    sqlite3_stmt *statement = NULL;
    BOOL ok = sqlite3_prepare_v2(self.database,"INSERT OR REPLACE INTO execution(key,account,epoch,cutoff,phase,payload) VALUES(?,?,?,?,?,?)",-1,&statement,NULL) == SQLITE_OK;
    if (ok) {
        sqlite3_bind_text(statement,1,key.UTF8String,-1,SQLITE_TRANSIENT);
        sqlite3_bind_text(statement,2,[entry[@"accountID"] UTF8String],-1,SQLITE_TRANSIENT);
        sqlite3_bind_int64(statement,3,[entry[@"enableEpoch"] longLongValue]);
        sqlite3_bind_double(statement,4,[entry[@"cutoffAt"] doubleValue]);
        sqlite3_bind_text(statement,5,[entry[@"phase"] UTF8String],-1,SQLITE_TRANSIENT);
        sqlite3_bind_blob(statement,6,payload.bytes,(int)payload.length,SQLITE_TRANSIENT);
        ok = sqlite3_step(statement) == SQLITE_DONE;
    }
    sqlite3_finalize(statement); return ok;
}
- (BOOL)saveEntry:(NSDictionary *)entry forKey:(NSString *)key {
    __block BOOL saved = NO;
    dispatch_sync(self.queue,^{ saved = [self writeEntry:entry key:key]; }); return saved;
}
- (NSDictionary *)decodeStatement:(sqlite3_stmt *)statement {
    const void *bytes = sqlite3_column_blob(statement,0); int count = sqlite3_column_bytes(statement,0);
    if (!bytes || count <= 0) { self.ready = NO; return nil; }
    id value = [NSPropertyListSerialization propertyListWithData:[NSData dataWithBytes:bytes length:(NSUInteger)count]
        options:NSPropertyListImmutable format:NULL error:NULL];
    if (![value isKindOfClass:NSDictionary.class]) { self.ready = NO; return nil; }
    return value;
}
- (NSDictionary *)entryForKey:(NSString *)key {
    __block NSDictionary *entry = nil;
    dispatch_sync(self.queue,^{
        sqlite3_stmt *statement = NULL;
        if (self.ready && sqlite3_prepare_v2(self.database,"SELECT payload FROM execution WHERE key=?",-1,&statement,NULL) == SQLITE_OK) {
            sqlite3_bind_text(statement,1,key.UTF8String,-1,SQLITE_TRANSIENT);
            int result = sqlite3_step(statement);
            if (result == SQLITE_ROW) entry = [self decodeStatement:statement];
            else if (result != SQLITE_DONE) self.ready = NO;
        }
        else self.ready = NO;
        sqlite3_finalize(statement);
    }); return entry;
}
- (BOOL)migrateLegacyQueue:(NSDictionary *)queue verification:(NSDictionary *)verification {
    if (![queue isKindOfClass:NSDictionary.class] || ![verification isKindOfClass:NSDictionary.class]) return NO;
    __block BOOL migrated = NO;
    dispatch_sync(self.queue,^{
        if (!self.ready) return;
        sqlite3_stmt *check = NULL;
        if (sqlite3_prepare_v2(self.database,"SELECT id FROM migration WHERE id=1",-1,&check,NULL) != SQLITE_OK) return;
        BOOL done = sqlite3_step(check) == SQLITE_ROW; sqlite3_finalize(check);
        if (done) { migrated = YES; return; }
        if (sqlite3_exec(self.database,"BEGIN IMMEDIATE",NULL,NULL,NULL) != SQLITE_OK) return;
        BOOL ok = YES;
        NSMutableDictionary *merged = [queue mutableCopy];
        for (NSString *key in verification) {
            NSDictionary *old = verification[key];
            if (![key isKindOfClass:NSString.class] || ![old isKindOfClass:NSDictionary.class]) { ok = NO; break; }
            // A prior mutation journal always wins over a restorable waiting intent.
            NSMutableDictionary *entry = [XCALedgerDictionary(merged[key]) mutableCopy];
            [entry addEntriesFromDictionary:old];
            entry[@"phase"] = @"legacy_mutation_receipt_no_replay";
            entry[@"enableEpoch"] = entry[@"enableEpoch"] ?: @0;
            entry[@"cutoffAt"] = entry[@"cutoffAt"] ?: @0;
            [entry removeObjectForKey:@"candidate"]; [entry removeObjectForKey:@"rawCardRow"]; [entry removeObjectForKey:@"messageText"];
            merged[key] = entry.copy;
        }
        for (NSString *key in merged) if (ok) {
            if (![self writeEntry:merged[key] key:key]) ok = NO;
        }
        if (ok) ok = sqlite3_exec(self.database,"INSERT INTO migration(id) VALUES(1)",NULL,NULL,NULL) == SQLITE_OK;
        if (ok) ok = sqlite3_exec(self.database,"COMMIT",NULL,NULL,NULL) == SQLITE_OK;
        if (!ok) sqlite3_exec(self.database,"ROLLBACK",NULL,NULL,NULL);
        migrated = ok;
    }); return migrated;
}
- (NSArray<NSDictionary *> *)entriesWithSQL:(const char *)sql account:(NSString *)account epoch:(NSNumber *)epoch cutoff:(NSNumber *)cutoff {
    __block NSMutableArray *entries = [NSMutableArray array];
    dispatch_sync(self.queue,^{
        sqlite3_stmt *statement = NULL;
        if (self.ready && sqlite3_prepare_v2(self.database,sql,-1,&statement,NULL) == SQLITE_OK) {
            if (account) { sqlite3_bind_text(statement,1,account.UTF8String,-1,SQLITE_TRANSIENT); sqlite3_bind_int64(statement,2,epoch.longLongValue); sqlite3_bind_double(statement,3,cutoff.doubleValue); }
            int result = SQLITE_DONE;
            while ((result = sqlite3_step(statement)) == SQLITE_ROW) {
                NSDictionary *entry = [self decodeStatement:statement]; if (entry) [entries addObject:entry];
            }
            if (result != SQLITE_DONE) self.ready = NO;
        }
        else self.ready = NO;
        sqlite3_finalize(statement);
    }); return entries.copy;
}
- (NSArray<NSDictionary *> *)queuedEntries { return [self entriesWithSQL:"SELECT payload FROM execution WHERE phase='queued'" account:nil epoch:nil cutoff:nil]; }
- (NSArray<NSDictionary *> *)recoverableEntriesV44 {
    // The caller applies account/epoch, durable checkpoint and payload checks.
    // Include interrupted and uncertain entries so none silently disappear.
    return [self entriesWithSQL:"SELECT payload FROM execution ORDER BY rowid" account:nil epoch:nil cutoff:nil];
}
- (NSArray<NSDictionary *> *)receiptsForAccount:(NSString *)account epoch:(NSNumber *)epoch cutoff:(NSNumber *)cutoff {
    return [self entriesWithSQL:"SELECT payload FROM execution WHERE account=? AND epoch=? AND cutoff=?" account:account epoch:epoch cutoff:cutoff];
}
- (NSUInteger)count {
    __block NSUInteger count = 0;
    dispatch_sync(self.queue,^{
        sqlite3_stmt *statement = NULL;
        if (self.ready && sqlite3_prepare_v2(self.database,"SELECT COUNT(*) FROM execution",-1,&statement,NULL) == SQLITE_OK && sqlite3_step(statement) == SQLITE_ROW)
            count = (NSUInteger)sqlite3_column_int64(statement,0);
        sqlite3_finalize(statement);
    }); return count;
}
@end
