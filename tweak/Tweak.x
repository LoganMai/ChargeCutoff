#import <UIKit/UIKit.h>
#import <notify.h>
#import "LPCommon.h"
#import "LPPasteboardStore.h"
#import "LPClipboardOverlayWindow.h"

@interface SBApplication : NSObject
@property (nonatomic, readonly) NSString *bundleIdentifier;
@end

@interface UIApplication (LPPrivate)
- (SBApplication *)_accessibilityFrontMostApplication;
@end

@interface SBUIController : NSObject
- (void)playConnectedToPowerSoundIfNecessary;
@end

@interface UIStatusBarWindow : UIWindow
- (void)lp_handleStatusBarDoubleTap:(UITapGestureRecognizer *)gesture;
@end

static LPChargeState gCurrentState = LPChargeStateIdleUnplugged;
static BOOL gIsInhibited = NO;
static BOOL gMuteChimeWhilePaused = YES;
static BOOL gShowBanner = YES;
static BOOL gSpringBoardReady = NO;
static NSTimeInterval gLastBannerTime = 0;

// Clipboard prefs (respringless)
static BOOL gClipEnabled = YES;
static BOOL gClipSaveText = YES;
static BOOL gClipSaveImages = YES;
static BOOL gClipAutoPaste = YES;
static BOOL gClipStatusBarDoubleTap = YES;
static NSUInteger gClipMaxItems = 50;

// Banner thong bao noi cho tinh nang ngat sac
@interface LPBannerWindow : UIWindow
@property (nonatomic, strong) UIView *pillView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIButton *overrideBtn;
@property (nonatomic, strong) dispatch_block_t hideTask;
+ (instancetype)sharedBanner;
- (void)showWithTitle:(NSString *)title detail:(NSString *)detail allowOverride:(BOOL)allowOverride;
@end

@implementation LPBannerWindow

+ (instancetype)sharedBanner {
    static LPBannerWindow *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGRect bounds = [UIScreen mainScreen].bounds;
        instance = [[LPBannerWindow alloc] initWithFrame:CGRectMake(0, 0, bounds.size.width, 130)];
    });
    return instance;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.windowLevel = UIWindowLevelStatusBar + 100.0;
        self.backgroundColor = [UIColor clearColor];
        self.hidden = YES;

        UIViewController *vc = [UIViewController new];
        vc.view.backgroundColor = [UIColor clearColor];
        self.rootViewController = vc;

        CGFloat width = MIN(frame.size.width - 32.0, 360.0);
        CGFloat x = (frame.size.width - width) / 2.0;

        self.pillView = [[UIView alloc] initWithFrame:CGRectMake(x, -90, width, 68)];
        self.pillView.backgroundColor = [UIColor colorWithWhite:0.10 alpha:0.94];
        self.pillView.layer.cornerRadius = 18.0;
        self.pillView.layer.shadowColor = [UIColor blackColor].CGColor;
        self.pillView.layer.shadowOpacity = 0.28;
        self.pillView.layer.shadowRadius = 10.0;
        self.pillView.layer.shadowOffset = CGSizeMake(0, 4);

        self.titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 12, width - 122, 20)];
        self.titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
        self.titleLabel.textColor = [UIColor whiteColor];
        [self.pillView addSubview:self.titleLabel];

        self.detailLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 34, width - 122, 20)];
        self.detailLabel.font = [UIFont systemFontOfSize:12.0];
        self.detailLabel.textColor = [UIColor colorWithWhite:0.82 alpha:1.0];
        [self.pillView addSubview:self.detailLabel];

        self.overrideBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        self.overrideBtn.frame = CGRectMake(width - 98, 17, 86, 34);
        self.overrideBtn.backgroundColor = [UIColor colorWithRed:0.19 green:0.82 blue:0.35 alpha:1.0];
        self.overrideBtn.layer.cornerRadius = 10.0;
        self.overrideBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
        [self.overrideBtn setTitle:@"Sạc 100%" forState:UIControlStateNormal];
        [self.overrideBtn setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
        [self.overrideBtn addTarget:self action:@selector(onOverrideTap) forControlEvents:UIControlEventTouchUpInside];
        [self.pillView addSubview:self.overrideBtn];

        UISwipeGestureRecognizer *swipeUp = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(dismissBanner)];
        swipeUp.direction = UISwipeGestureRecognizerDirectionUp;
        [self.pillView addGestureRecognizer:swipeUp];

        [vc.view addSubview:self.pillView];
    }
    return self;
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self || hit == self.rootViewController.view) {
        return nil;
    }
    return hit;
}

- (void)onOverrideTap {
    notify_post(kLPNotifyOverrideOnce.UTF8String);
    [self dismissBanner];
}

- (void)showWithTitle:(NSString *)title detail:(NSString *)detail allowOverride:(BOOL)allowOverride {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.hideTask) {
            dispatch_block_cancel(self.hideTask);
            self.hideTask = nil;
        }

        self.titleLabel.text = title;
        self.detailLabel.text = detail;
        self.overrideBtn.hidden = !allowOverride;

        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]] &&
                scene.activationState == UISceneActivationStateForegroundActive) {
                self.windowScene = (UIWindowScene *)scene;
                break;
            }
        }

        CGFloat topInset = MAX(self.safeAreaInsets.top + 8.0, 44.0);

        self.hidden = NO;
        [UIView animateWithDuration:0.35
                              delay:0
             usingSpringWithDamping:0.82
              initialSpringVelocity:0.4
                            options:UIViewAnimationOptionCurveEaseOut
                         animations:^{
            CGRect f = self.pillView.frame;
            f.origin.y = topInset;
            self.pillView.frame = f;
        } completion:nil];

        __weak typeof(self) weakSelf = self;
        self.hideTask = dispatch_block_create((dispatch_block_flags_t)0, ^{
            [weakSelf dismissBanner];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), self.hideTask);
    });
}

- (void)dismissBanner {
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.25 animations:^{
            CGRect f = self.pillView.frame;
            f.origin.y = -90.0;
            self.pillView.frame = f;
        } completion:^(BOOL finished) {
            self.hidden = YES;
        }];
    });
}

@end

static void reloadPrefs(void) {
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:kLPBundleID];
    NSDictionary *filePrefs = [NSDictionary dictionaryWithContentsOfFile:kLPPrefsPath];

    id (^getVal)(NSString *) = ^id(NSString *key) {
        id v = [defaults objectForKey:key];
        return v ?: filePrefs[key];
    };

    gMuteChimeWhilePaused   = getVal(kLPPrefMuteChime) ? [getVal(kLPPrefMuteChime) boolValue] : YES;
    gShowBanner             = getVal(kLPPrefShowBanner) ? [getVal(kLPPrefShowBanner) boolValue] : YES;

    gClipEnabled            = getVal(kLPPrefClipEnabled) ? [getVal(kLPPrefClipEnabled) boolValue] : YES;
    gClipSaveText           = getVal(kLPPrefClipSaveText) ? [getVal(kLPPrefClipSaveText) boolValue] : YES;
    gClipSaveImages         = getVal(kLPPrefClipSaveImages) ? [getVal(kLPPrefClipSaveImages) boolValue] : YES;
    gClipAutoPaste          = getVal(kLPPrefClipAutoPaste) ? [getVal(kLPPrefClipAutoPaste) boolValue] : YES;
    gClipStatusBarDoubleTap = getVal(kLPPrefClipStatusBarTap) ? [getVal(kLPPrefClipStatusBarTap) boolValue] : YES;
    gClipMaxItems           = getVal(kLPPrefClipMaxItems) ? (NSUInteger)[getVal(kLPPrefClipMaxItems) integerValue] : 50;

    // Chi cap nhat neu overlay da duoc tao (tuyet doi khong tao UIWindow luc khoi dong SpringBoard)
    LPClipboardOverlayWindow *existing = [LPClipboardOverlayWindow existingOverlay];
    if (existing) {
        existing.autoPasteEnabled = gClipAutoPaste;
    }
}

static void handleStatusChanged(BOOL allowBanner) {
    NSDictionary *status = [NSDictionary dictionaryWithContentsOfFile:kLPStatusPath];
    if (![status isKindOfClass:[NSDictionary class]]) return;

    LPChargeState prevState = gCurrentState;
    LPChargeState newState = (LPChargeState)[status[@"state"] integerValue];
    gCurrentState = newState;
    gIsInhibited = [status[@"inhibited"] boolValue];

    if (!allowBanner || !gSpringBoardReady || !gShowBanner) return;

    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (newState == prevState || (now - gLastBannerTime) < 3.0) {
        return;
    }

    NSInteger pct = [status[@"effectivePct"] integerValue];
    double tempC = [status[@"temperatureC"] doubleValue];

    if (newState == LPChargeStatePausedLimit) {
        gLastBannerTime = now;
        NSString *detail = [NSString stringWithFormat:@"Pin %ld%% • %.1f°C • Đang giữ ngưỡng", (long)pct, tempC];
        [[LPBannerWindow sharedBanner] showWithTitle:@"LoganPre: Đã ngắt sạc"
                                              detail:detail
                                       allowOverride:YES];
    } else if (newState == LPChargeStatePausedThermal) {
        gLastBannerTime = now;
        NSString *detail = [NSString stringWithFormat:@"Pin %.1f°C (%ld%%) • Chờ nguội để sạc lại", tempC, (long)pct];
        [[LPBannerWindow sharedBanner] showWithTitle:@"LoganPre: Bảo vệ quá nhiệt"
                                              detail:detail
                                       allowOverride:NO];
    }
}

static void handlePasteboardChanged(void) {
    if (!gSpringBoardReady || !gClipEnabled) return;
    NSString *bundleID = nil;
    UIApplication *app = [UIApplication sharedApplication];
    if ([app respondsToSelector:@selector(_accessibilityFrontMostApplication)]) {
        SBApplication *front = [app _accessibilityFrontMostApplication];
        if ([front respondsToSelector:@selector(bundleIdentifier)]) {
            bundleID = front.bundleIdentifier;
        }
    }
    [[LPPasteboardStore sharedStore] captureFromGeneralPasteboardWithMaxItems:gClipMaxItems
                                                                     saveText:gClipSaveText
                                                                   saveImages:gClipSaveImages
                                                               sourceBundleID:bundleID];
}

%hook SBUIController

- (void)playConnectedToPowerSoundIfNecessary {
    if (gMuteChimeWhilePaused && gIsInhibited &&
        (gCurrentState == LPChargeStatePausedLimit || gCurrentState == LPChargeStatePausedThermal)) {
        return;
    }
    %orig;
}

%end

%hook UIStatusBarWindow

- (instancetype)initWithFrame:(CGRect)frame {
    self = %orig;
    if (self) {
        UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(lp_handleStatusBarDoubleTap:)];
        doubleTap.numberOfTapsRequired = 2;
        doubleTap.cancelsTouchesInView = NO;
        doubleTap.delaysTouchesBegan = NO;
        [self addGestureRecognizer:doubleTap];
    }
    return self;
}

%new
- (void)lp_handleStatusBarDoubleTap:(UITapGestureRecognizer *)gesture {
    if (!gSpringBoardReady || !gClipEnabled || !gClipStatusBarDoubleTap) return;
    LPClipboardOverlayWindow *overlay = [LPClipboardOverlayWindow sharedOverlay];
    overlay.autoPasteEnabled = gClipAutoPaste;
    [overlay showOverlay];
}

%end

%ctor {
    reloadPrefs();
    handleStatusChanged(NO);

    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        gSpringBoardReady = YES;
        reloadPrefs();
    }];

    int prefsToken = 0;
    notify_register_dispatch(kLPNotifyPrefsChanged.UTF8String, &prefsToken, dispatch_get_main_queue(), ^(int token) {
        reloadPrefs();
    });

    int statusToken = 0;
    notify_register_dispatch(kLPNotifyStatusChanged.UTF8String, &statusToken, dispatch_get_main_queue(), ^(int token) {
        handleStatusChanged(YES);
    });

    int pbToken = 0;
    notify_register_dispatch(kLPNotifyPasteboardChanged.UTF8String, &pbToken, dispatch_get_main_queue(), ^(int token) {
        handlePasteboardChanged();
    });

    int showToken = 0;
    notify_register_dispatch(kLPNotifyClipShow.UTF8String, &showToken, dispatch_get_main_queue(), ^(int token) {
        if (gSpringBoardReady && gClipEnabled) {
            LPClipboardOverlayWindow *overlay = [LPClipboardOverlayWindow sharedOverlay];
            overlay.autoPasteEnabled = gClipAutoPaste;
            [overlay showOverlay];
        }
    });

    int hideToken = 0;
    notify_register_dispatch(kLPNotifyClipHide.UTF8String, &hideToken, dispatch_get_main_queue(), ^(int token) {
        [[LPClipboardOverlayWindow existingOverlay] hideOverlay];
    });

    int updatedToken = 0;
    notify_register_dispatch(kLPNotifyClipHistoryUpdated.UTF8String, &updatedToken, dispatch_get_main_queue(), ^(int token) {
        [[LPClipboardOverlayWindow existingOverlay] reloadDataIfVisible];
    });

    int clearHistToken = 0;
    notify_register_dispatch(kLPNotifyClipClearHistory.UTF8String, &clearHistToken, dispatch_get_main_queue(), ^(int token) {
        if (gSpringBoardReady) {
            [[LPPasteboardStore sharedStore] clearHistoryKeepingFavorites:YES];
        }
    });

    int clearAllToken = 0;
    notify_register_dispatch(kLPNotifyClipClearAll.UTF8String, &clearAllToken, dispatch_get_main_queue(), ^(int token) {
        if (gSpringBoardReady) {
            [[LPPasteboardStore sharedStore] clearHistoryKeepingFavorites:NO];
        }
    });
}
