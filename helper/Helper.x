#import <UIKit/UIKit.h>
#import <notify.h>
#import <objc/runtime.h>
#import "LPCommon.h"
#import "LPHelperHeaders.h"

static BOOL gClipEnabled = YES;
static LPClipActivationMode gActivationMode = LPClipActivationDictationKey;
static BOOL gAutoPaste = YES;
static BOOL gAppInForeground = YES;
static BOOL gShowCustomPredictions = NO;

static void reloadHelperPrefs(void) {
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:kLPBundleID];
    id en = [defaults objectForKey:kLPPrefClipEnabled];
    id mode = [defaults objectForKey:kLPPrefClipActivationMode];
    id ap = [defaults objectForKey:kLPPrefClipAutoPaste];

    gClipEnabled    = en ? [en boolValue] : YES;
    gActivationMode = mode ? (LPClipActivationMode)[mode integerValue] : LPClipActivationDictationKey;
    gAutoPaste      = ap ? [ap boolValue] : YES;
}

static TIAutocorrectionList *createCustomPredictions(void) {
    Class candCls = objc_getClass("TIZephyrCandidate");
    Class listCls = objc_getClass("TIAutocorrectionList");
    if (!candCls || !listCls) return nil;

    NSArray<NSString *> *labels = @[@"Lịch sử", @"Sao chép", @"Dán"];
    NSMutableArray *candidates = [NSMutableArray arrayWithCapacity:labels.count];
    for (NSString *label in labels) {
        TIZephyrCandidate *cand = [[candCls alloc] init];
        if ([cand respondsToSelector:@selector(setLabel:)]) {
            [cand setLabel:label];
        }
        if ([cand respondsToSelector:@selector(setFromBundleId:)]) {
            [cand setFromBundleId:kLPBundleID];
        }
        [candidates addObject:cand];
    }
    return [listCls listWithAutocorrection:nil predictions:candidates emojiList:nil];
}

static void performAutoPaste(void) {
    if (!gClipEnabled || !gAutoPaste || !gAppInForeground) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [[UIApplication sharedApplication] sendAction:@selector(paste:) to:nil from:nil forEvent:nil];
    });
}

static void copySelectedTextFromKeyboard(void) {
    UIKeyboardImpl *kb = [objc_getClass("UIKeyboardImpl") activeInstance];
    if (!kb) return;
    NSString *selected = nil;
    if (@available(iOS 15.0, *)) {
        if ([kb respondsToSelector:@selector(inputDelegateManager)]) {
            UIKBInputDelegateManager *mgr = [kb inputDelegateManager];
            UITextRange *range = [mgr selectedTextRange];
            if (range) {
                selected = [mgr textInRange:range];
            }
        }
    } else if ([kb respondsToSelector:@selector(inputDelegate)]) {
        id delegate = [kb inputDelegate];
        if ([delegate respondsToSelector:@selector(selectedTextRange)] &&
            [delegate respondsToSelector:@selector(textInRange:)]) {
            UITextRange *range = [delegate selectedTextRange];
            if (range) {
                selected = [delegate textInRange:range];
            }
        }
    }
    if (selected.length > 0) {
        [UIPasteboard generalPasteboard].string = selected;
    }
}

%group LPKeyboardHooks

%hook UISystemKeyboardDockController

- (void)dictationItemButtonWasPressed:(id)sender withEvent:(UIEvent *)event {
    if (gClipEnabled && gActivationMode == LPClipActivationDictationKey) {
        notify_post(kLPNotifyClipShow.UTF8String);
        return;
    }
    %orig;
}

%end

%hook UIKeyboardImpl

- (BOOL)shouldShowDictationKey {
    if (gClipEnabled && gActivationMode == LPClipActivationDictationKey) {
        return YES;
    }
    return %orig;
}

%end

%hook UIKeyboardLayoutStar

- (UIKBTree *)keyHitTest:(CGPoint)point {
    UIKBTree *orig = %orig;
    if (gClipEnabled && gActivationMode == LPClipActivationDictationKey) {
        if ([orig respondsToSelector:@selector(name)] && [[orig name] isEqualToString:@"Dictation-Key"]) {
            if ([orig respondsToSelector:@selector(properties)]) {
                [[orig properties] setValue:@(0) forKey:@"KBinteractionType"];
            }
            notify_post(kLPNotifyClipShow.UTF8String);
        }
    }
    return orig;
}

- (void)setKeyplaneName:(NSString *)name {
    %orig;
    if (!gClipEnabled || gActivationMode != LPClipActivationPredictionBar) {
        gShowCustomPredictions = NO;
        return;
    }
    gShowCustomPredictions = [name isEqualToString:@"numbers-and-punctuation"] ||
                             [name isEqualToString:@"numbers-and-punctuation-alternate"];
    UIKeyboardImpl *kb = [objc_getClass("UIKeyboardImpl") activeInstance];
    UIKeyboardAutocorrectionController *ac = [kb respondsToSelector:@selector(autocorrectionController)] ? [kb autocorrectionController] : nil;
    if (!ac) return;
    if (@available(iOS 15.0, *)) {
        if ([ac respondsToSelector:@selector(setAutocorrectionList:)]) {
            [ac setAutocorrectionList:nil];
        }
    } else if ([ac respondsToSelector:@selector(setTextSuggestionList:)]) {
        [ac setTextSuggestionList:nil];
    }
}

- (void)didMoveToWindow {
    %orig;
    if (gClipEnabled && !self.window) {
        notify_post(kLPNotifyClipHide.UTF8String);
    }
}

%end

%hook UIKeyboardAutocorrectionController

- (void)setAutocorrectionList:(TIAutocorrectionList *)list {
    if (gClipEnabled && gActivationMode == LPClipActivationPredictionBar && gShowCustomPredictions) {
        TIAutocorrectionList *custom = createCustomPredictions();
        if (custom) {
            %orig(custom);
            return;
        }
    }
    %orig;
}

- (void)setTextSuggestionList:(TIAutocorrectionList *)list {
    if (gClipEnabled && gActivationMode == LPClipActivationPredictionBar && gShowCustomPredictions) {
        TIAutocorrectionList *custom = createCustomPredictions();
        if (custom) {
            %orig(custom);
            return;
        }
    }
    %orig;
}

%end

%hook UIPredictionViewController

- (BOOL)isVisibleForInputDelegate:(id)delegate inputViews:(id)inputViews {
    if (gClipEnabled && gActivationMode == LPClipActivationPredictionBar && gShowCustomPredictions) {
        return YES;
    }
    return %orig;
}

- (void)predictionView:(TUIPredictionView *)predictionView didSelectCandidate:(TIZephyrCandidate *)candidate {
    if (gClipEnabled &&
        [candidate respondsToSelector:@selector(fromBundleId)] &&
        [[candidate fromBundleId] isEqualToString:kLPBundleID]) {
        NSString *label = [candidate respondsToSelector:@selector(label)] ? [candidate label] : @"";
        if ([label isEqualToString:@"Lịch sử"]) {
            notify_post(kLPNotifyClipShow.UTF8String);
        } else if ([label isEqualToString:@"Sao chép"]) {
            copySelectedTextFromKeyboard();
        } else if ([label isEqualToString:@"Dán"]) {
            performAutoPaste();
        }
        return;
    }
    %orig;
}

%end

%end // LPKeyboardHooks

static BOOL shouldLoadInCurrentProcess(void) {
    NSProcessInfo *info = [NSProcessInfo processInfo];
    if (!info) return NO;

    NSString *procName = info.processName;
    if ([procName isEqualToString:@"SpringBoard"]) {
        return YES;
    }

    NSArray<NSString *> *args = info.arguments;
    if (args.count == 0) return NO;
    NSString *execPath = args[0];
    if (execPath.length == 0) return NO;

    BOOL isApp = ([execPath rangeOfString:@"/Application/"].location != NSNotFound ||
                  [execPath rangeOfString:@"/Applications/"].location != NSNotFound);
    if (!isApp) return NO;

    if ([execPath rangeOfString:@".appex/"].location != NSNotFound) return NO;

    NSString *binName = execPath.lastPathComponent;
    if ([[binName lowercaseString] rangeOfString:@"fileprovider"].location != NSNotFound) return NO;

    NSSet<NSString *> *skip = [NSSet setWithArray:@[
        @"AdSheet",
        @"CoreAuthUI",
        @"InCallService",
        @"MessagesNotificationViewService"
    ]];
    if ([skip containsObject:binName]) return NO;

    return YES;
}

%ctor {
    if (!shouldLoadInCurrentProcess()) {
        return;
    }

    reloadHelperPrefs();
    %init(LPKeyboardHooks);

    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        gAppInForeground = YES;
    }];
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationWillResignActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        gAppInForeground = NO;
    }];

    int prefsToken = 0;
    notify_register_dispatch(kLPNotifyPrefsChanged.UTF8String, &prefsToken, dispatch_get_main_queue(), ^(int token) {
        reloadHelperPrefs();
    });

    int pasteToken = 0;
    notify_register_dispatch(kLPNotifyClipPaste.UTF8String, &pasteToken, dispatch_get_main_queue(), ^(int token) {
        performAutoPaste();
    });
}
