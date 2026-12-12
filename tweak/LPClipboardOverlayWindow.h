#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LPClipboardOverlayWindow : UIWindow

@property (nonatomic, assign) BOOL autoPasteEnabled;

+ (instancetype)sharedOverlay;
- (void)showOverlay;
- (void)hideOverlay;
- (void)reloadDataIfVisible;

@end

NS_ASSUME_NONNULL_END
