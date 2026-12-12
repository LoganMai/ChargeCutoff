#import "CCRootListController.h"
#import <notify.h>
#import "CCCommon.h"

@interface CCRootListController () {
    int _statusNotifyToken;
}
@end

@implementation CCRootListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"ChargeCutoff";

    UIBarButtonItem *refreshBtn = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                                                target:self
                                                                                action:@selector(refreshLiveStatus)];
    self.navigationItem.rightBarButtonItem = refreshBtn;

    __weak typeof(self) weakSelf = self;
    notify_register_dispatch(kCCNotifyStatusChanged.UTF8String, &_statusNotifyToken, dispatch_get_main_queue(), ^(int token) {
        [weakSelf refreshLiveStatus];
    });
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshLiveStatus];
}

- (void)dealloc {
    if (_statusNotifyToken != 0) {
        notify_cancel(_statusNotifyToken);
        _statusNotifyToken = 0;
    }
}

// Doc/ghi plist truc tiep tai duong dan rootful/rootless va ban notify toi chargecutoffd
- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *path = CC_ROOT_PATH_NS(kCCPrefsPath);
    NSDictionary *settings = [NSDictionary dictionaryWithContentsOfFile:path];
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return [specifier propertyForKey:@"default"];
    return settings[key] ?: [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *path = CC_ROOT_PATH_NS(kCCPrefsPath);
    NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithContentsOfFile:path] ?: [NSMutableDictionary new];
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return;

    settings[key] = value;

    // Tu dong giu khoang tre toi thieu 2% giua maxCharge va minCharge
    NSInteger maxPct = settings[kCCPrefMaxCharge] ? [settings[kCCPrefMaxCharge] integerValue] : 80;
    NSInteger minPct = settings[kCCPrefMinCharge] ? [settings[kCCPrefMinCharge] integerValue] : 75;
    if (minPct >= maxPct - 2) {
        settings[kCCPrefMinCharge] = @(MAX(20, maxPct - 5));
    }

    [settings writeToFile:path atomically:YES];
    notify_post(kCCNotifyPrefsChanged.UTF8String);
    [self reloadSpecifiers];
}

- (void)refreshLiveStatus {
    NSDictionary *st = [NSDictionary dictionaryWithContentsOfFile:CC_ROOT_PATH_NS(kCCStatusPath)];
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
        NSString *line1 = @"Daemon chargecutoffd chưa phản hồi";
        NSString *line2 = @"Kiểm tra LaunchDaemon hoặc chạy chargecutoffd --diag";
        [stateSpec setName:line1];
        [stateSpec setProperty:line1 forKey:@"label"];
        [metricSpec setName:line2];
        [metricSpec setProperty:line2 forKey:@"label"];
    }

    if (stateSpec) [self reloadSpecifier:stateSpec animated:NO];
    if (metricSpec) [self reloadSpecifier:metricSpec animated:NO];
}

- (void)triggerOverrideOnce {
    notify_post(kCCNotifyOverrideOnce.UTF8String);
    [self showAlertTitle:@"Đã bật sạc đầy 100%"
                 message:@"Máy sẽ sạc đầy 100% cho lần cắm sạc này và tự động bật lại giới hạn sau khi bạn rút cáp."];
}

- (void)triggerForceRestore {
    notify_post(kCCNotifyForceRestore.UTF8String);
    [self showAlertTitle:@"Đã khôi phục sạc mặc định"
                 message:@"Đã gửi lệnh đặt lại IsCharging = YES tới IOKit."];
}

- (void)showDiagnostics {
    NSDictionary *st = [NSDictionary dictionaryWithContentsOfFile:CC_ROOT_PATH_NS(kCCStatusPath)];
    NSString *msg = nil;
    if ([st isKindOfClass:[NSDictionary class]]) {
        msg = [NSString stringWithFormat:
               @"IOKit Service: %@\n"
               @"Trạng thái: %@\n"
               @"Pin UI / Raw: %@%% / %@%%\n"
               @"Cắm sạc: %@  |  Đang nạp: %@\n"
               @"Đang ngắt (Inhibit): %@\n"
               @"Nhiệt độ: %.1f°C\n"
               @"Dòng điện: %@ mA  |  Áp: %@ mV\n"
               @"Chu kỳ sạc: %@  |  Củ sạc: %@ W",
               st[@"serviceClass"] ?: @"N/A",
               st[@"stateText"] ?: @"N/A",
               st[@"currentCapacity"] ?: @0,
               st[@"rawCapacity"] ?: @0,
               [st[@"externalConnected"] boolValue] ? @"Có" : @"Không",
               [st[@"isCharging"] boolValue] ? @"Có" : @"Không",
               [st[@"inhibited"] boolValue] ? @"Có" : @"Không",
               [st[@"temperatureC"] doubleValue],
               st[@"amperageMA"] ?: @0,
               st[@"voltageMV"] ?: @0,
               st[@"cycleCount"] ?: @0,
               st[@"adapterWatts"] ?: @0];
    } else {
        msg = @"Chưa đọc được file status từ chargecutoffd.\nHãy kiểm tra daemon đã chạy qua SSH: chargecutoffd --diag";
    }
    [self showAlertTitle:@"Chẩn đoán IOKit" message:msg];
}

- (void)showAlertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
