#import "XKStore.h"
#import "XKCommon.h"

static NSString *XKNewID(NSString *prefix) {
    static NSUInteger counter = 0;
    counter++;
    return [NSString stringWithFormat:@"%@%.0f%lu", prefix,
            [[NSDate date] timeIntervalSince1970] * 1000.0, (unsigned long)counter];
}

@interface XKStore ()
@property(nonatomic, strong) NSMutableArray<NSDictionary *> *items;
@property(nonatomic, strong) NSMutableArray<NSDictionary *> *categories;
@end

@implementation XKStore

+ (instancetype)shared {
    static XKStore *store = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        store = [XKStore new];
        [store reload];
    });
    return store;
}

- (NSString *)storeDirectory {
    NSString *dir = [XKLogDirectory() stringByAppendingPathComponent:@"Store"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

- (NSString *)mediaDirectory {
    NSString *dir = [[self storeDirectory] stringByAppendingPathComponent:@"Voice"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

- (NSString *)storePath {
    return [[self storeDirectory] stringByAppendingPathComponent:@"store.json"];
}

#pragma mark - load / save

- (void)reload {
    NSData *data = [NSData dataWithContentsOfFile:[self storePath]];
    NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![json isKindOfClass:NSDictionary.class]) json = @{};

    self.categories = [NSMutableArray array];
    for (id item in json[@"categories"]) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *category = [item mutableCopy];
        if (![category[@"id"] isKindOfClass:NSString.class] || ![category[@"id"] length]) category[@"id"] = XKNewID(@"c");
        if (![category[@"name"] isKindOfClass:NSString.class] || ![category[@"name"] length]) category[@"name"] = @"未命名分类";
        if (![category[@"order"] isKindOfClass:NSNumber.class]) category[@"order"] = @(self.categories.count);
        [self.categories addObject:category];
    }
    [self.categories sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"order"] compare:b[@"order"]];
    }];

    self.items = [NSMutableArray array];
    if ([json[@"items"] isKindOfClass:NSArray.class]) {
        for (id raw in json[@"items"]) {
            NSDictionary *item = [self normalizedItem:raw];
            if (item) [self.items addObject:item];
        }
    } else {
        // schema 2 迁移：voices + texts -> items
        for (id raw in json[@"voices"]) {
            if (![raw isKindOfClass:NSDictionary.class]) continue;
            NSMutableDictionary *item = [raw mutableCopy];
            item[@"kind"] = @"voice";
            if (![item[@"category"] isKindOfClass:NSString.class]) item[@"category"] = @"";
            NSDictionary *normalized = [self normalizedItem:item];
            if (normalized) [self.items addObject:normalized];
        }
        for (id raw in json[@"texts"]) {
            if (![raw isKindOfClass:NSDictionary.class]) continue;
            NSMutableDictionary *item = [raw mutableCopy];
            item[@"kind"] = @"text";
            item[@"category"] = @"";
            NSDictionary *normalized = [self normalizedItem:item];
            if (normalized) [self.items addObject:normalized];
        }
    }
    [self normalizeOrder];
}

- (NSDictionary *)normalizedItem:(id)raw {
    if (![raw isKindOfClass:NSDictionary.class]) return nil;
    NSMutableDictionary *item = [raw mutableCopy];
    NSString *kind = item[@"kind"];
    if (![kind isKindOfClass:NSString.class] || !kind.length) kind = item[@"text"] ? @"text" : @"voice";
    if (![kind isEqualToString:@"voice"] && ![kind isEqualToString:@"text"]) return nil;
    item[@"kind"] = kind;

    if ([kind isEqualToString:@"voice"]) {
        NSString *path = item[@"path"];
        if (![path isKindOfClass:NSString.class] || !path.length) return nil;
        if (![[NSFileManager defaultManager] fileExistsAtPath:path]) return nil;   // 文件没了就不显示
        if (![item[@"name"] isKindOfClass:NSString.class] || ![item[@"name"] length]) item[@"name"] = path.lastPathComponent;
        if (![item[@"dur"] isKindOfClass:NSNumber.class]) item[@"dur"] = @(1.0);
    } else {
        NSString *text = item[@"text"];
        if (![text isKindOfClass:NSString.class] || !text.length) return nil;
    }
    if (![item[@"id"] isKindOfClass:NSString.class] || ![item[@"id"] length]) item[@"id"] = XKNewID([kind isEqualToString:@"voice"] ? @"v" : @"t");
    if (![item[@"category"] isKindOfClass:NSString.class]) item[@"category"] = @"";
    if (![item[@"order"] isKindOfClass:NSNumber.class]) item[@"order"] = @(self.items.count);
    return item;
}

- (void)save {
    [[NSFileManager defaultManager] createDirectoryAtPath:[self storeDirectory] withIntermediateDirectories:YES attributes:nil error:nil];
    NSDictionary *json = @{ @"schema": @3,
                            @"categories": self.categories ?: @[],
                            @"items": self.items ?: @[] };
    NSData *data = [NSJSONSerialization dataWithJSONObject:json options:NSJSONWritingPrettyPrinted error:nil];
    [data writeToFile:[self storePath] atomically:YES];
}

- (void)normalizeOrder {
    NSMutableSet *categoryIDs = [NSMutableSet setWithObject:@""];
    for (NSDictionary *category in self.categories) [categoryIDs addObject:category[@"id"]];
    for (NSString *categoryID in categoryIDs) {
        NSArray *group = [self itemsInCategory:categoryID];
        for (NSUInteger i = 0; i < group.count; i++) {
            NSUInteger index = [self.items indexOfObjectIdenticalTo:group[i]];
            if (index == NSNotFound) continue;
            NSMutableDictionary *mutable = [group[i] mutableCopy];
            mutable[@"order"] = @(i);
            self.items[index] = mutable;
        }
    }
}

#pragma mark - categories

- (NSDictionary *)categoryForID:(NSString *)categoryID {
    if (!categoryID.length) return nil;
    for (NSDictionary *category in self.categories) {
        if ([category[@"id"] isEqualToString:categoryID]) return category;
    }
    return nil;
}

- (NSArray<NSDictionary *> *)itemsInCategory:(NSString *)categoryID {
    NSString *wanted = categoryID ?: @"";
    NSMutableArray *result = [NSMutableArray array];
    for (NSDictionary *item in self.items) {
        NSString *owner = item[@"category"];
        if (!owner.length) owner = @"";
        if ([owner isEqualToString:wanted]) [result addObject:item];
    }
    [result sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"order"] ?: @0 compare:b[@"order"] ?: @0];
    }];
    return result;
}

- (NSUInteger)itemCountInCategory:(NSString *)categoryID {
    return [self itemsInCategory:categoryID].count;
}

- (NSString *)createCategory:(NSString *)name {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) return nil;
    NSString *identifier = XKNewID(@"c");
    [self.categories addObject:@{ @"id": identifier,
                                  @"name": trimmed,
                                  @"order": @(self.categories.count),
                                  @"added": @([[NSDate date] timeIntervalSince1970]) }];
    [self save];
    return identifier;
}

- (BOOL)renameCategoryID:(NSString *)categoryID name:(NSString *)name {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!categoryID.length || !trimmed.length) return NO;
    for (NSUInteger i = 0; i < self.categories.count; i++) {
        if (![self.categories[i][@"id"] isEqualToString:categoryID]) continue;
        NSMutableDictionary *mutable = [self.categories[i] mutableCopy];
        mutable[@"name"] = trimmed;
        self.categories[i] = mutable;
        [self save];
        return YES;
    }
    return NO;
}

- (BOOL)removeCategoryID:(NSString *)categoryID {
    if (!categoryID.length) return NO;
    NSUInteger found = NSNotFound;
    for (NSUInteger i = 0; i < self.categories.count; i++) {
        if ([self.categories[i][@"id"] isEqualToString:categoryID]) { found = i; break; }
    }
    if (found == NSNotFound) return NO;

    // 分类里的语音/文字回到根目录末尾，不删除文件
    NSUInteger tail = [self itemsInCategory:nil].count;
    for (NSUInteger i = 0; i < self.items.count; i++) {
        if (![self.items[i][@"category"] isEqualToString:categoryID]) continue;
        NSMutableDictionary *mutable = [self.items[i] mutableCopy];
        mutable[@"category"] = @"";
        mutable[@"order"] = @(tail++);
        self.items[i] = mutable;
    }
    [self.categories removeObjectAtIndex:found];
    for (NSUInteger i = 0; i < self.categories.count; i++) {
        NSMutableDictionary *mutable = [self.categories[i] mutableCopy];
        mutable[@"order"] = @(i);
        self.categories[i] = mutable;
    }
    [self save];
    return YES;
}

#pragma mark - items

- (void)addVoicePath:(NSString *)path name:(NSString *)name duration:(double)duration categoryID:(NSString *)categoryID {
    if (!path.length) return;
    NSString *owner = categoryID;
    if (!owner.length || ![self categoryForID:owner]) owner = @"";
    [self.items addObject:@{ @"id": XKNewID(@"v"),
                             @"kind": @"voice",
                             @"name": name.length ? name : path.lastPathComponent,
                             @"path": path,
                             @"dur": @(duration),
                             @"category": owner,
                             @"order": @([self itemsInCategory:owner].count),
                             @"added": @([[NSDate date] timeIntervalSince1970]) }];
    [self save];
}

- (void)addText:(NSString *)text categoryID:(NSString *)categoryID {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) return;
    NSString *owner = categoryID;
    if (!owner.length || ![self categoryForID:owner]) owner = @"";
    [self.items addObject:@{ @"id": XKNewID(@"t"),
                             @"kind": @"text",
                             @"text": trimmed,
                             @"category": owner,
                             @"order": @([self itemsInCategory:owner].count),
                             @"added": @([[NSDate date] timeIntervalSince1970]) }];
    [self save];
}

- (BOOL)renameItemID:(NSString *)itemID name:(NSString *)name {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!itemID.length || !trimmed.length) return NO;
    for (NSUInteger i = 0; i < self.items.count; i++) {
        if (![self.items[i][@"id"] isEqualToString:itemID]) continue;
        NSMutableDictionary *mutable = [self.items[i] mutableCopy];
        if ([mutable[@"kind"] isEqualToString:@"voice"]) mutable[@"name"] = trimmed;
        else mutable[@"text"] = trimmed;
        self.items[i] = mutable;
        [self save];
        return YES;
    }
    return NO;
}

- (BOOL)removeItemID:(NSString *)itemID {
    for (NSUInteger i = 0; i < self.items.count; i++) {
        if (![self.items[i][@"id"] isEqualToString:itemID]) continue;
        NSString *path = self.items[i][@"path"];
        NSString *owner = self.items[i][@"category"];
        [self.items removeObjectAtIndex:i];
        if ([path isKindOfClass:NSString.class] && path.length) {
            [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        }
        NSArray *group = [self itemsInCategory:owner];
        for (NSUInteger k = 0; k < group.count; k++) {
            NSUInteger index = [self.items indexOfObjectIdenticalTo:group[k]];
            if (index == NSNotFound) continue;
            NSMutableDictionary *mutable = [self.items[index] mutableCopy];
            mutable[@"order"] = @(k);
            self.items[index] = mutable;
        }
        [self save];
        return YES;
    }
    return NO;
}

- (BOOL)moveItemID:(NSString *)itemID toIndex:(NSInteger)index inCategory:(NSString *)categoryID {
    NSString *owner = categoryID ?: @"";
    NSMutableArray *group = [[self itemsInCategory:owner] mutableCopy];
    if (group.count < 2) return NO;
    NSUInteger source = NSNotFound;
    for (NSUInteger i = 0; i < group.count; i++) {
        if ([group[i][@"id"] isEqualToString:itemID]) { source = i; break; }
    }
    if (source == NSNotFound) return NO;
    NSDictionary *moving = group[source];
    [group removeObjectAtIndex:source];
    NSUInteger destination = (NSUInteger)MIN(MAX(index, 0), (NSInteger)group.count);
    [group insertObject:moving atIndex:destination];
    for (NSUInteger i = 0; i < group.count; i++) {
        NSUInteger global = [self.items indexOfObjectIdenticalTo:group[i]];
        if (global == NSNotFound) continue;
        NSMutableDictionary *mutable = [self.items[global] mutableCopy];
        mutable[@"order"] = @(i);
        self.items[global] = mutable;
    }
    [self save];
    return YES;
}

@end
