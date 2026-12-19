#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 快捷素材库：语音 + 文字统一成一个 items 列表，两者可以同层混排、互相换位。
/// category 空串 = 根目录；kind 取 "voice" / "text"。
@interface XKStore : NSObject
+ (instancetype)shared;

@property(nonatomic, readonly) NSMutableArray<NSDictionary *> *items;
@property(nonatomic, readonly) NSMutableArray<NSDictionary *> *categories;

- (void)reload;
- (void)save;
- (NSString *)mediaDirectory;

- (nullable NSDictionary *)categoryForID:(nullable NSString *)categoryID;
- (NSArray<NSDictionary *> *)itemsInCategory:(nullable NSString *)categoryID;
- (NSUInteger)itemCountInCategory:(nullable NSString *)categoryID;

- (nullable NSString *)createCategory:(NSString *)name;
- (BOOL)renameCategoryID:(NSString *)categoryID name:(NSString *)name;
- (BOOL)removeCategoryID:(NSString *)categoryID;

- (void)addVoicePath:(NSString *)path
                name:(NSString *)name
            duration:(double)duration
          categoryID:(nullable NSString *)categoryID;
- (void)addText:(NSString *)text categoryID:(nullable NSString *)categoryID;

- (BOOL)renameItemID:(NSString *)itemID name:(NSString *)name;
- (BOOL)removeItemID:(NSString *)itemID;
- (BOOL)moveItemID:(NSString *)itemID toIndex:(NSInteger)index inCategory:(nullable NSString *)categoryID;
@end

NS_ASSUME_NONNULL_END
