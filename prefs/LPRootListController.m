#import "LPRootListController.h"
#import <notify.h>
#import <spawn.h>
#import <unistd.h>
#import "LPCommon.h"
#import "LPPasteboardStore.h"

extern char **environ;

@interface LPRootListController () {
    int _statusToken;
    int _clipToken;
}
@end

@implementation LPRootListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"LoganPre";

    UIBarButtonItem *refreshBtn = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                                                target:self
                                                                                action:@selector(refreshOverview)];
    self.navigationItem.rightBarButtonItem = refreshBtn;

    [self setupHeaderView];

    __weak typeof(self) weakSelf = self;
    notify_register_dispatch(kLPNotifyStatusChanged.UTF8String, &_statusToken, dispatch_get_main_queue(), ^(int token) {
        [weakSelf refreshOverview];
    });
    notify_register_dispatch(kLPNotifyClipHistoryUpdated.UTF8String, &_clipToken, dispatch_get_main_queue(), ^(int token) {
        [weakSelf refreshOverview];
    });
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshOverview];
}

- (void)dealloc {
    if (_statusToken != 0) notify_cancel(_statusToken);
    if (_clipToken != 0) notify_cancel(_clipToken);
}

- (void)setupHeaderView {
    CGFloat width = [UIScreen mainScreen].bounds.size.width;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 128.0)];
    header.backgroundColor = [UIColor clearColor];

    NSBundle *bundle = [NSBundle bundleForClass:[self class]];
    UIImage *iconImg = [UIImage imageNamed:@"icon" inBundle:bundle compatibleWithTraitCollection:nil];

    UIImageView *iconView = [[UIImageView alloc] initWithImage:iconImg];
    iconView.frame = CGRectMake((width - 56.0) / 2.0, 14.0, 56.0, 56.0);
    iconView.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    iconView.layer.cornerRadius = 13.0;
    iconView.clipsToBounds = YES;
    [header addSubview:iconView];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 76.0, width - 32.0, 24.0)];
    title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    title.text = @"LoganPre";
    title.textAlignment = NSTextAlignmentCenter;
    title.font = [UIFont boldSystemFontOfSize:20.0];
    title.textColor = [UIColor labelColor];
    [header addSubview:title];

    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 100.0, width - 32.0, 18.0)];
    sub.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    sub.text = @"Ngắt sạc thông minh & Lịch sử Clipboard • v2.0.1";
    sub.textAlignment = NSTextAlignmentCenter;
    sub.font = [UIFont systemFontOfSize:12.5];
    sub.textColor = [UIColor secondaryLabelColor];
    [header addSubview:sub];

    UITableView *tv = self.table ?: self.tableView;
    tv.tableHeaderView = header;
}

- (void)refreshOverview {
    PSSpecifier *battSpec = [self specifierForID:@"OVERVIEW_BATTERY"];
    PSSpecifier *clipSpec = [self specifierForID:@"OVERVIEW_CLIP"];

    NSDictionary *st = [NSDictionary dictionaryWithContentsOfFile:kLPStatusPath];
    if ([st isKindOfClass:[NSDictionary class]]) {
        NSString *text = [NSString stringWithFormat:@"Pin: %@ (%@%%) • %.1f°C • %@ mA",
                          st[@"stateText"] ?: @"--",
                          st[@"effectivePct"] ?: @0,
                          [st[@"temperatureC"] doubleValue],
                          st[@"amperageMA"] ?: @0];
        [battSpec setName:text];
        [battSpec setProperty:text forKey:@"label"];
    } else {
        NSString *text = @"Pin: Chưa nhận dữ liệu từ loganpred";
        [battSpec setName:text];
        [battSpec setProperty:text forKey:@"label"];
    }

    LPPasteboardStore *store = [LPPasteboardStore sharedStore];
    NSUInteger histCount = [store historyItems].count;
    NSUInteger favCount = [store favoriteItems].count;
    NSString *clipText = [NSString stringWithFormat:@"Clipboard: %lu mục lịch sử • %lu mục đã ghim",
                          (unsigned long)histCount, (unsigned long)favCount];
    [clipSpec setName:clipText];
    [clipSpec setProperty:clipText forKey:@"label"];

    if (battSpec) [self reloadSpecifier:battSpec animated:NO];
    if (clipSpec) [self reloadSpecifier:clipSpec animated:NO];
}

- (void)openClipboardOverlayNow {
    notify_post(kLPNotifyClipShow.UTF8String);
}

- (void)showDiagnostics {
    NSDictionary *st = [NSDictionary dictionaryWithContentsOfFile:kLPStatusPath];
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
        msg = @"Chưa đọc được trạng thái từ loganpred.\nKiểm tra qua SSH: /var/jb/usr/libexec/loganpred --diag";
    }
    [self showAlertTitle:@"Chẩn đoán LoganPre" message:msg];
}

- (void)respringDevice {
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"Respring thiết bị?"
                                                                     message:@"Áp dụng ngay mọi thay đổi của bàn phím & giao diện."
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [confirm addAction:[UIAlertAction actionWithTitle:@"Respring" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        pid_t pid;
        const char *sbreloadPaths[] = { "/var/jb/usr/bin/sbreload", "/usr/bin/sbreload" };
        for (size_t i = 0; i < 2; i++) {
            if (access(sbreloadPaths[i], X_OK) == 0) {
                char *args[] = { (char *)sbreloadPaths[i], NULL };
                posix_spawn(&pid, sbreloadPaths[i], NULL, NULL, args, environ);
                return;
            }
        }
        const char *killallPaths[] = { "/var/jb/usr/bin/killall", "/usr/bin/killall" };
        for (size_t i = 0; i < 2; i++) {
            if (access(killallPaths[i], X_OK) == 0) {
                char *args[] = { (char *)killallPaths[i], "-9", "SpringBoard", NULL };
                posix_spawn(&pid, killallPaths[i], NULL, NULL, args, environ);
                return;
            }
        }
    }]];
    [self presentViewController:confirm animated:YES completion:nil];
}

@end
