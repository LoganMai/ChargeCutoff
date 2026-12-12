#import <UIKit/UIKit.h>
#import <notify.h>
#import "CCCommon.h"

static CCChargeState gCurrentState = CCChargeStateIdleUnplugged;
static BOOL gIsInhibited = NO;
static BOOL gMuteChimeWhilePaused = YES;
static BOOL gShowBanner = YES;
static NSTimeInterval gLastBannerTime = 0;

// Cua so banner noi (khong phu thuoc libbulletin, tuong thich iOS 13-17)
@interface CCBannerWindow : UIWindow
@property (nonatomic, strong) UIView *pillView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIButton *overrideBtn;
@property (nonatomic, strong) dispatch_block_t hideTask;
+ (instancetype)sharedBanner;
- (void)showWithTitle:(NSString *)title detail:(NSString *)detail allowOverride:(BOOL)allowOverride;
@end

@implementation CCBannerWindow

+ (instancetype)sharedBanner {
    static CCBannerWindow *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGRect bounds = [UIScreen mainScreen].bounds;
        instance = [[CCBannerWindow alloc] initWithFrame:CGRectMake(0, 0, bounds.size.width, 130)];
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
        self.pillView.backgroundColor = [[UIColor colorWithWhite:0.10 alpha:0.92] colorWithAlphaComponent:0.94];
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

// Chi nhan cham trong pham vi pillView, khong chan thao tac man hinh ben duoi
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self || hit == self.rootViewController.view) {
        return nil;
    }
    return hit;
}

- (void)onOverrideTap {
    notify_post(kCCNotifyOverrideOnce.UTF8String);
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

        // Gan vao active UIWindowScene tren iOS 13+ neu co
        if (@available(iOS 13.0, *)) {
            for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
                if ([scene isKindOfClass:[UIWindowScene class]] &&
                    scene.activationState == UISceneActivationStateForegroundActive) {
                    self.windowScene = (UIWindowScene *)scene;
                    break;
                }
            }
        }

        CGFloat topInset = 44.0;
        if (@available(iOS 11.0, *)) {
            topInset = MAX(self.safeAreaInsets.top + 8.0, 44.0);
        }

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
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:CC_ROOT_PATH_NS(kCCPrefsPath)];
    if ([prefs isKindOfClass:[NSDictionary class]]) {
        gMuteChimeWhilePaused = prefs[kCCPrefMuteChime] ? [prefs[kCCPrefMuteChime] boolValue] : YES;
        gShowBanner = prefs[@"showBanner"] ? [prefs[@"showBanner"] boolValue] : YES;
    }
}

static void handleStatusChanged(void) {
    NSDictionary *status = [NSDictionary dictionaryWithContentsOfFile:CC_ROOT_PATH_NS(kCCStatusPath)];
    if (![status isKindOfClass:[NSDictionary class]]) return;

    CCChargeState prevState = gCurrentState;
    CCChargeState newState = (CCChargeState)[status[@"state"] integerValue];
    gCurrentState = newState;
    gIsInhibited = [status[@"inhibited"] boolValue];

    if (!gShowBanner) return;

    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (newState == prevState || (now - gLastBannerTime) < 3.0) {
        return;
    }

    NSInteger pct = [status[@"effectivePct"] integerValue];
    double tempC = [status[@"temperatureC"] doubleValue];

    if (newState == CCChargeStatePausedLimit) {
        gLastBannerTime = now;
        NSString *detail = [NSString stringWithFormat:@"Pin %ld%% • %.1f°C • Đang giữ ngưỡng", (long)pct, tempC];
        [[CCBannerWindow sharedBanner] showWithTitle:@"ChargeCutoff: Đã ngắt sạc"
                                              detail:detail
                                       allowOverride:YES];
    } else if (newState == CCChargeStatePausedThermal) {
        gLastBannerTime = now;
        NSString *detail = [NSString stringWithFormat:@"Pin %.1f°C (%ld%%) • Chờ nguội để sạc lại", tempC, (long)pct];
        [[CCBannerWindow sharedBanner] showWithTitle:@"ChargeCutoff: Bảo vệ quá nhiệt"
                                              detail:detail
                                       allowOverride:NO];
    }
}

@interface SBUIController : NSObject
- (void)playConnectedToPowerSoundIfNecessary;
@end

%hook SBUIController

// Ngan iOS phat am thanh cam sac / danh thuc man hinh lap di lap lai khi daemon dang giu nguong sac
- (void)playConnectedToPowerSoundIfNecessary {
    if (gMuteChimeWhilePaused && gIsInhibited &&
        (gCurrentState == CCChargeStatePausedLimit || gCurrentState == CCChargeStatePausedThermal)) {
        return;
    }
    %orig;
}

%end

%ctor {
    reloadPrefs();
    handleStatusChanged();

    int prefsToken = 0;
    notify_register_dispatch(kCCNotifyPrefsChanged.UTF8String, &prefsToken, dispatch_get_main_queue(), ^(int token) {
        reloadPrefs();
    });

    int statusToken = 0;
    notify_register_dispatch(kCCNotifyStatusChanged.UTF8String, &statusToken, dispatch_get_main_queue(), ^(int token) {
        handleStatusChanged();
    });
}
