#import "LPBatteryListController.h"
#import <notify.h>
#import "LPCommon.h"

@interface LPBatteryListController () {
    int _statusToken;
}
@end

@implementation LPBatteryListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Battery" target:self];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"Pin & Ngắt sạc";

    UIBarButtonItem *refreshBtn = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                                                target:self
                                                                                action:@selector(refreshLiveStatus)];
    self.navigationItem.rightBarButtonItem = refreshBtn;

    __weak typeof(self) weakSelf = self;
    notify_register_dispatch(kLPNotifyStatusChanged.UTF8String, &_statusToken, dispatch_get_main_queue(), ^(int token) {
        [weakSelf refreshLiveStatus];
    });
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshLiveStatus];
}

- (void)dealloc {
    if (_statusToken != 0) {
        notify_cancel(_statusToken);
        _statusToken = 0;
    }
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    [super setPreferenceValue:value specifier:specifier];
    [self reloadSpecifiers];
}

- (void)refreshLiveStatus {
    NSDictionary *st = [NSDictionary dictionaryWithContentsOfFile:kLPStatusPath];
    PSSpecifier *stateSpec = [self specifierForID:@"LIVE_STATE_CELL"];
    PSSpecifier *metricSpec = [self specifierForID:@"LIVE_METRICS_CELL"];

    if ([st isKindOfClass:[NSDictionary class]]) {
        NSString *stateText = st[@"stateText"] ?: @"Không rõ";
        NSInteger pct = [st[@"effectivePct"] integerValue];
        NSInteger rawPct = [st[@"rawCapacity"] integerValue];
        double tempC = [st[@"temperatureC"] doubleValue];
        NSInteger amp = [st[@"amperageMA"] integerValue];
        NSInteger volt = [st[@"voltageMV"] integerValue];
        NSInteger watts = [st[@"adapterWatts"] integerValue];

        NSString *line1 = [NSString stringWithFormat:@"%@ (%ld%% / Raw %ld%%)", stateText, (long)pct, (long)rawPct];
        NSString *line2 = [NSString stringWithFormat:@"%.1f°C  •  %ld mA  •  %.2f V  •  %ld W",
                           tempC, (long)amp, volt / 1000.0, (long)watts];
        [stateSpec setName:line1];
        [stateSpec setProperty:line1 forKey:@"label"];
        [metricSpec setName:line2];
        [metricSpec setProperty:line2 forKey:@"label"];
    } else {
        NSString *line1 = @"Daemon loganpred chưa phản hồi";
        NSString *line2 = @"Chạy loganpred --diag qua SSH để kiểm tra";
        [stateSpec setName:line1];
        [stateSpec setProperty:line1 forKey:@"label"];
        [metricSpec setName:line2];
        [metricSpec setProperty:line2 forKey:@"label"];
    }

    if (stateSpec) [self reloadSpecifier:stateSpec animated:NO];
    if (metricSpec) [self reloadSpecifier:metricSpec animated:NO];
}

- (void)triggerOverrideOnce {
    notify_post(kLPNotifyOverrideOnce.UTF8String);
    [self showAlertTitle:@"Đã bật sạc đầy 100%"
                 message:@"Máy sẽ sạc đầy 100% cho lần cắm này và tự kích hoạt lại giới hạn sau khi rút cáp."];
}

- (void)triggerForceRestore {
    notify_post(kLPNotifyForceRestore.UTF8String);
    [self showAlertTitle:@"Đã khôi phục sạc mặc định"
                 message:@"Đã gửi lệnh đặt lại IsCharging = YES tới IOKit."];
}

@end
