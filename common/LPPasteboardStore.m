#import "LPPasteboardStore.h"
#import <notify.h>
#import <sys/stat.h>

@implementation LPClipItem

- (BOOL)isImage {
    return self.imageName.length > 0;
}

- (NSDictionary<NSString *, id> *)toDictionary {
    return @{
        @"id": self.itemId ?: [[NSUUID UUID] UUIDString],
        @"content": self.content ?: @"",
        @"imageName": self.imageName ?: @"",
        @"bundleId": self.bundleIdentifier ?: @"com.apple.springboard",
        @"timestamp": @(self.timestamp)
    };
}

+ (nullable instancetype)fromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    LPClipItem *item = [LPClipItem new];
    item.itemId           = [dict[@"id"] isKindOfClass:[NSString class]] ? dict[@"id"] : [[NSUUID UUID] UUIDString];
    item.content          = [dict[@"content"] isKindOfClass:[NSString class]] ? dict[@"content"] : @"";
    item.imageName        = [dict[@"imageName"] isKindOfClass:[NSString class]] ? dict[@"imageName"] : @"";
    item.bundleIdentifier = [dict[@"bundleId"] isKindOfClass:[NSString class]] ? dict[@"bundleId"] : @"com.apple.springboard";
    item.timestamp        = [dict[@"timestamp"] doubleValue];
    if (item.content.length == 0 && item.imageName.length == 0) return nil;
    return item;
}

@end

@interface LPPasteboardStore () {
    NSInteger _lastChangeCount;
    dispatch_queue_t _ioQueue;
}
@end

@implementation LPPasteboardStore

+ (instancetype)sharedStore {
    static LPPasteboardStore *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[LPPasteboardStore alloc] initPrivate];
    });
    return instance;
}

- (instancetype)initPrivate {
    self = [super init];
    if (self) {
        _lastChangeCount = [UIPasteboard generalPasteboard].changeCount;
        _ioQueue = dispatch_queue_create("com.loganmai.loganpre.pasteboard", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (void)ensureStorageDirs {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:kLPDataDir]) {
        [fm createDirectoryAtPath:kLPDataDir withIntermediateDirectories:YES attributes:nil error:nil];
        chmod(kLPDataDir.fileSystemRepresentation, 0755);
    }
    if (![fm fileExistsAtPath:kLPClipImagesDir]) {
        [fm createDirectoryAtPath:kLPClipImagesDir withIntermediateDirectories:YES attributes:nil error:nil];
        chmod(kLPClipImagesDir.fileSystemRepresentation, 0755);
    }
}

- (NSMutableDictionary<NSString *, NSMutableArray *> *)readRootDictUnsafe {
    NSData *data = [NSData dataWithContentsOfFile:kLPClipHistoryPath];
    NSDictionary *parsed = nil;
    if (data.length > 0) {
        parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    }

    NSMutableArray *history = [NSMutableArray new];
    NSMutableArray *favorites = [NSMutableArray new];
    if ([parsed isKindOfClass:[NSDictionary class]]) {
        if ([parsed[@"history"] isKindOfClass:[NSArray class]]) {
            [history addObjectsFromArray:parsed[@"history"]];
        }
        if ([parsed[@"favorites"] isKindOfClass:[NSArray class]]) {
            [favorites addObjectsFromArray:parsed[@"favorites"]];
        }
    }

    return [@{
        @"history": history,
        @"favorites": favorites
    } mutableCopy];
}

- (void)writeRootDictUnsafe:(NSDictionary *)root {
    [self ensureStorageDirs];
    NSData *data = [NSJSONSerialization dataWithJSONObject:root options:0 error:nil];
    if (data) {
        [data writeToFile:kLPClipHistoryPath atomically:YES];
        chmod(kLPClipHistoryPath.fileSystemRepresentation, 0644);
    }
}

- (BOOL)imageIsReferenced:(NSString *)imageName inRoot:(NSDictionary *)root {
    if (imageName.length == 0) return NO;
    for (NSString *key in @[@"history", @"favorites"]) {
        for (NSDictionary *d in root[key]) {
            if ([d[@"imageName"] isKindOfClass:[NSString class]] && [d[@"imageName"] isEqualToString:imageName]) {
                return YES;
            }
        }
    }
    return NO;
}

- (void)removeUnusedImage:(NSString *)imageName inRoot:(NSDictionary *)root {
    if (imageName.length == 0) return;
    if (![self imageIsReferenced:imageName inRoot:root]) {
        NSString *fullPath = [kLPClipImagesDir stringByAppendingPathComponent:imageName];
        [[NSFileManager defaultManager] removeItemAtPath:fullPath error:nil];
    }
}

- (NSArray<LPClipItem *> *)itemsForKey:(NSString *)key {
    __block NSMutableArray<LPClipItem *> *result = [NSMutableArray new];
    dispatch_sync(_ioQueue, ^{
        NSDictionary *root = [self readRootDictUnsafe];
        for (NSDictionary *d in root[key]) {
            LPClipItem *item = [LPClipItem fromDictionary:d];
            if (item) [result addObject:item];
        }
    });
    return result;
}

- (NSArray<LPClipItem *> *)historyItems {
    return [self itemsForKey:@"history"];
}

- (NSArray<LPClipItem *> *)favoriteItems {
    return [self itemsForKey:@"favorites"];
}

- (BOOL)isFavorite:(LPClipItem *)item {
    if (!item) return NO;
    __block BOOL found = NO;
    dispatch_sync(_ioQueue, ^{
        NSDictionary *root = [self readRootDictUnsafe];
        for (NSDictionary *d in root[@"favorites"]) {
            if ((item.imageName.length > 0 && [d[@"imageName"] isEqualToString:item.imageName]) ||
                (item.imageName.length == 0 && [d[@"content"] isEqualToString:item.content])) {
                found = YES;
                break;
            }
        }
    });
    return found;
}

- (BOOL)imageHasAlpha:(UIImage *)image {
    CGImageRef cgImg = image.CGImage;
    if (!cgImg) return NO;
    CGImageAlphaInfo alpha = CGImageGetAlphaInfo(cgImg);
    return (alpha == kCGImageAlphaFirst ||
            alpha == kCGImageAlphaLast ||
            alpha == kCGImageAlphaPremultipliedFirst ||
            alpha == kCGImageAlphaPremultipliedLast);
}

- (void)captureFromGeneralPasteboardWithMaxItems:(NSUInteger)maxItems
                                        saveText:(BOOL)saveText
                                      saveImages:(BOOL)saveImages
                                  sourceBundleID:(nullable NSString *)bundleID {
    UIPasteboard *pb = [UIPasteboard generalPasteboard];
    NSInteger currentCount = pb.changeCount;
    if (currentCount == _lastChangeCount) {
        return;
    }

    BOOL hasStrings = pb.hasStrings;
    BOOL hasImages = pb.hasImages;
    if (!hasStrings && !hasImages) {
        _lastChangeCount = currentCount;
        return;
    }

    NSArray<NSString *> *strings = (saveText && hasStrings && !hasImages) ? [pb.strings copy] : nil;
    NSArray<UIImage *> *images = (saveImages && hasImages) ? [pb.images copy] : nil;
    _lastChangeCount = currentCount;

    if (strings.count == 0 && images.count == 0) {
        return;
    }

    NSUInteger limit = MAX((NSUInteger)5, MIN(maxItems, (NSUInteger)250));
    NSString *srcBundle = bundleID.length > 0 ? [bundleID copy] : @"com.apple.springboard";
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];

    dispatch_async(_ioQueue, ^{
        [self ensureStorageDirs];
        NSMutableDictionary *root = [self readRootDictUnsafe];
        NSMutableArray *history = root[@"history"];
        BOOL changed = NO;

        for (NSString *text in strings) {
            NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (trimmed.length == 0) continue;

            // Xoa trung lap cu truoc khi dua len dau
            NSMutableIndexSet *dups = [NSMutableIndexSet indexSet];
            [history enumerateObjectsUsingBlock:^(NSDictionary *d, NSUInteger idx, BOOL *stop) {
                NSString *img = d[@"imageName"];
                if (img.length == 0 && [d[@"content"] isEqualToString:text]) {
                    [dups addIndex:idx];
                }
            }];
            [history removeObjectsAtIndexes:dups];

            LPClipItem *item = [LPClipItem new];
            item.itemId = [[NSUUID UUID] UUIDString];
            item.content = text;
            item.imageName = @"";
            item.bundleIdentifier = srcBundle;
            item.timestamp = now;

            [history insertObject:[item toDictionary] atIndex:0];
            changed = YES;
        }

        for (UIImage *img in images) {
            @autoreleasepool {
                BOOL hasAlpha = [self imageHasAlpha:img];
                NSString *ext = hasAlpha ? @"png" : @"jpg";
                NSString *fileName = [NSString stringWithFormat:@"%@.%@", [[NSUUID UUID] UUIDString], ext];
                NSString *fullPath = [kLPClipImagesDir stringByAppendingPathComponent:fileName];
                NSData *imgData = hasAlpha ? UIImagePNGRepresentation(img) : UIImageJPEGRepresentation(img, 0.85);
                if (!imgData || ![imgData writeToFile:fullPath atomically:YES]) {
                    continue;
                }
                chmod(fullPath.fileSystemRepresentation, 0644);

                LPClipItem *item = [LPClipItem new];
                item.itemId = [[NSUUID UUID] UUIDString];
                item.content = [NSString stringWithFormat:@"[Hình ảnh %.0fx%.0f]", img.size.width, img.size.height];
                item.imageName = fileName;
                item.bundleIdentifier = srcBundle;
                item.timestamp = now;

                [history insertObject:[item toDictionary] atIndex:0];
                changed = YES;
            }
        }

        if (!changed) return;

        while (history.count > limit) {
            NSDictionary *removed = history.lastObject;
            [history removeLastObject];
            NSString *imgName = removed[@"imageName"];
            [self removeUnusedImage:imgName inRoot:root];
        }

        [self writeRootDictUnsafe:root];
        notify_post(kLPNotifyClipHistoryUpdated.UTF8String);
    });
}

- (void)applyItemToPasteboard:(LPClipItem *)item autoPaste:(BOOL)autoPaste {
    if (!item) return;

    UIPasteboard *pb = [UIPasteboard generalPasteboard];
    if (item.isImage) {
        UIImage *img = [self imageForItem:item];
        if (img) {
            pb.image = img;
        }
    } else {
        pb.string = item.content;
    }
    _lastChangeCount = pb.changeCount;

    if (autoPaste) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(80 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
            notify_post(kLPNotifyClipPaste.UTF8String);
        });
    }
}

- (void)toggleFavorite:(LPClipItem *)item {
    if (!item) return;
    dispatch_sync(_ioQueue, ^{
        NSMutableDictionary *root = [self readRootDictUnsafe];
        NSMutableArray *favorites = root[@"favorites"];

        NSInteger matchIdx = NSNotFound;
        for (NSUInteger i = 0; i < favorites.count; i++) {
            NSDictionary *d = favorites[i];
            if ((item.isImage && [d[@"imageName"] isEqualToString:item.imageName]) ||
                (!item.isImage && [d[@"imageName"] length] == 0 && [d[@"content"] isEqualToString:item.content])) {
                matchIdx = (NSInteger)i;
                break;
            }
        }

        if (matchIdx != NSNotFound) {
            NSDictionary *removed = favorites[(NSUInteger)matchIdx];
            [favorites removeObjectAtIndex:(NSUInteger)matchIdx];
            [self removeUnusedImage:removed[@"imageName"] inRoot:root];
        } else {
            [favorites insertObject:[item toDictionary] atIndex:0];
        }

        [self writeRootDictUnsafe:root];
    });
    notify_post(kLPNotifyClipHistoryUpdated.UTF8String);
}

- (void)deleteItem:(LPClipItem *)item fromFavorites:(BOOL)fromFavorites {
    if (!item) return;
    NSString *key = fromFavorites ? @"favorites" : @"history";
    dispatch_sync(_ioQueue, ^{
        NSMutableDictionary *root = [self readRootDictUnsafe];
        NSMutableArray *arr = root[key];

        NSMutableIndexSet *toRemove = [NSMutableIndexSet indexSet];
        [arr enumerateObjectsUsingBlock:^(NSDictionary *d, NSUInteger idx, BOOL *stop) {
            if ([d[@"id"] isEqualToString:item.itemId] ||
                (item.isImage && [d[@"imageName"] isEqualToString:item.imageName]) ||
                (!item.isImage && [d[@"imageName"] length] == 0 && [d[@"content"] isEqualToString:item.content])) {
                [toRemove addIndex:idx];
            }
        }];
        [arr removeObjectsAtIndexes:toRemove];
        [self removeUnusedImage:item.imageName inRoot:root];
        [self writeRootDictUnsafe:root];
    });
    notify_post(kLPNotifyClipHistoryUpdated.UTF8String);
}

- (void)clearHistoryKeepingFavorites:(BOOL)keepFavorites {
    dispatch_sync(_ioQueue, ^{
        NSMutableDictionary *root = [self readRootDictUnsafe];
        NSArray *oldHistory = [root[@"history"] copy];
        [root[@"history"] removeAllObjects];

        if (!keepFavorites) {
            [root[@"favorites"] removeAllObjects];
            NSFileManager *fm = [NSFileManager defaultManager];
            NSArray *files = [fm contentsOfDirectoryAtPath:kLPClipImagesDir error:nil];
            for (NSString *f in files) {
                [fm removeItemAtPath:[kLPClipImagesDir stringByAppendingPathComponent:f] error:nil];
            }
        } else {
            for (NSDictionary *d in oldHistory) {
                [self removeUnusedImage:d[@"imageName"] inRoot:root];
            }
        }
        [self writeRootDictUnsafe:root];
    });
    notify_post(kLPNotifyClipHistoryUpdated.UTF8String);
}

- (nullable UIImage *)imageForItem:(LPClipItem *)item {
    if (!item.isImage) return nil;
    NSString *fullPath = [kLPClipImagesDir stringByAppendingPathComponent:item.imageName];
    return [UIImage imageWithContentsOfFile:fullPath];
}

- (NSString *)displayAppNameForBundleID:(NSString *)bundleID {
    if (bundleID.length == 0 || [bundleID isEqualToString:@"com.apple.springboard"]) {
        return @"Hệ thống";
    }
    NSArray<NSString *> *parts = [bundleID componentsSeparatedByString:@"."];
    NSString *last = parts.lastObject ?: bundleID;
    return [last capitalizedString];
}

- (NSString *)relativeTimeForTimestamp:(NSTimeInterval)timestamp {
    if (timestamp <= 0) return @"";
    NSTimeInterval diff = [[NSDate date] timeIntervalSince1970] - timestamp;
    if (diff < 60) return @"Vừa xong";
    if (diff < 3600) return [NSString stringWithFormat:@"%ld phút trước", (long)(diff / 60)];
    if (diff < 86400) return [NSString stringWithFormat:@"%ld giờ trước", (long)(diff / 3600)];
    return [NSString stringWithFormat:@"%ld ngày trước", (long)(diff / 86400)];
}

@end
