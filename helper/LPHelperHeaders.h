#import <UIKit/UIKit.h>

@interface TIZephyrCandidate : NSObject
@property (nonatomic, copy) NSString *label;
@property (nonatomic, copy) NSString *fromBundleId;
@end

@interface TIAutocorrectionList : NSObject
+ (instancetype)listWithAutocorrection:(id)autocorrection predictions:(NSArray *)predictions emojiList:(NSArray *)emojiList;
@end

@interface TUIPredictionView : UIView
@end

@interface UIPredictionViewController : UIViewController
- (BOOL)isVisibleForInputDelegate:(id)delegate inputViews:(id)inputViews;
- (void)predictionView:(TUIPredictionView *)predictionView didSelectCandidate:(TIZephyrCandidate *)candidate;
@end

@interface UIKeyboardAutocorrectionController : NSObject
- (void)setAutocorrectionList:(TIAutocorrectionList *)list;
- (void)setTextSuggestionList:(TIAutocorrectionList *)list;
@end

@interface UIKBTree : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong) NSMutableDictionary *properties;
@end

@interface UIKeyboardLayoutStar : UIView
- (void)setKeyplaneName:(NSString *)name;
- (UIKBTree *)keyHitTest:(CGPoint)point;
@end

@interface UIKBInputDelegateManager : NSObject
- (UITextRange *)selectedTextRange;
- (NSString *)textInRange:(UITextRange *)range;
@end

@interface UIKeyboardImpl : UIView
+ (instancetype)activeInstance;
- (UIKeyboardAutocorrectionController *)autocorrectionController;
- (UIKBInputDelegateManager *)inputDelegateManager;
- (id)inputDelegate;
- (BOOL)shouldShowDictationKey;
- (void)applicationDidBecomeActive:(BOOL)didBecomeActive;
- (void)applicationWillResignActive:(BOOL)willResignActive;
@end

@interface UISystemKeyboardDockController : UIViewController
- (void)dictationItemButtonWasPressed:(id)sender withEvent:(UIEvent *)event;
@end
