#import <UIKit/UIKit.h>
#import "LPCommon.h"

NS_ASSUME_NONNULL_BEGIN

@interface LPClipItem : NSObject
@property (nonatomic, copy) NSString *itemId;
@property (nonatomic, copy) NSString *content;
@property (nonatomic, copy) NSString *imageName;
@property (nonatomic, copy) NSString *bundleIdentifier;
@property (nonatomic, assign) NSTimeInterval timestamp;
@property (nonatomic, readonly) BOOL isImage;

- (NSDictionary<NSString *, id> *)toDictionary;
+ (nullable instancetype)fromDictionary:(NSDictionary *)dict;
@end

@interface LPPasteboardStore : NSObject

+ (instancetype)sharedStore;

- (NSArray<LPClipItem *> *)historyItems;
- (NSArray<LPClipItem *> *)favoriteItems;
- (BOOL)isFavorite:(LPClipItem *)item;

- (void)captureFromGeneralPasteboardWithMaxItems:(NSUInteger)maxItems
                                        saveText:(BOOL)saveText
                                      saveImages:(BOOL)saveImages
                                  sourceBundleID:(nullable NSString *)bundleID;

- (void)applyItemToPasteboard:(LPClipItem *)item autoPaste:(BOOL)autoPaste;
- (void)toggleFavorite:(LPClipItem *)item;
- (void)deleteItem:(LPClipItem *)item fromFavorites:(BOOL)fromFavorites;
- (void)clearHistoryKeepingFavorites:(BOOL)keepFavorites;

- (nullable UIImage *)imageForItem:(LPClipItem *)item;
- (NSString *)displayAppNameForBundleID:(NSString *)bundleID;
- (NSString *)relativeTimeForTimestamp:(NSTimeInterval)timestamp;

@end

NS_ASSUME_NONNULL_END
