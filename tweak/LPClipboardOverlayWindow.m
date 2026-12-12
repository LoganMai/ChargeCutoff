#import "LPClipboardOverlayWindow.h"
#import "LPCommon.h"
#import "LPPasteboardStore.h"

static const CGFloat kLPSheetHeight = 370.0;

@interface LPClipboardOverlayWindow () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
@property (nonatomic, strong) UIView *dimView;
@property (nonatomic, strong) UIVisualEffectView *sheetView;
@property (nonatomic, strong) UISegmentedControl *segmentControl;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray<LPClipItem *> *filteredItems;
@property (nonatomic, assign) BOOL isShowing;
@end

static LPClipboardOverlayWindow *gSharedOverlayInstance = nil;

@implementation LPClipboardOverlayWindow

+ (instancetype)sharedOverlay {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        gSharedOverlayInstance = [[LPClipboardOverlayWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    });
    return gSharedOverlayInstance;
}

+ (instancetype)existingOverlay {
    return gSharedOverlayInstance;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.windowLevel = UIWindowLevelAlert + 50.0;
        self.backgroundColor = [UIColor clearColor];
        self.hidden = YES;
        _autoPasteEnabled = YES;
        _filteredItems = @[];

        UIViewController *vc = [UIViewController new];
        vc.view.backgroundColor = [UIColor clearColor];
        self.rootViewController = vc;

        // Lop nen toi cham de dong
        self.dimView = [[UIView alloc] initWithFrame:frame];
        self.dimView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.35];
        self.dimView.alpha = 0.0;
        UITapGestureRecognizer *tapDim = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(hideOverlay)];
        [self.dimView addGestureRecognizer:tapDim];
        [vc.view addSubview:self.dimView];

        // Sheet mo kieu Kayoko / iOS native
        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial];
        self.sheetView = [[UIVisualEffectView alloc] initWithEffect:blur];
        self.sheetView.frame = CGRectMake(0, frame.size.height, frame.size.width, kLPSheetHeight);
        self.sheetView.layer.cornerRadius = 22.0;
        self.sheetView.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
        self.sheetView.clipsToBounds = YES;
        [vc.view addSubview:self.sheetView];

        UIView *content = self.sheetView.contentView;
        CGFloat w = frame.size.width;

        // Thanh keo tren cung
        UIView *grabber = [[UIView alloc] initWithFrame:CGRectMake((w - 40.0) / 2.0, 8.0, 40.0, 4.5)];
        grabber.backgroundColor = [UIColor tertiaryLabelColor];
        grabber.layer.cornerRadius = 2.25;
        [content addSubview:grabber];

        UISwipeGestureRecognizer *swipeDown = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(hideOverlay)];
        swipeDown.direction = UISwipeGestureRecognizerDirectionDown;
        [content addGestureRecognizer:swipeDown];

        // Tieu de + nut Xoa / Dong
        UILabel *titleLbl = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 18.0, w - 150.0, 24.0)];
        titleLbl.text = @"LoganPre Clipboard";
        titleLbl.font = [UIFont boldSystemFontOfSize:16.0];
        titleLbl.textColor = [UIColor labelColor];
        [content addSubview:titleLbl];

        UIButton *clearBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        clearBtn.frame = CGRectMake(w - 134.0, 16.0, 58.0, 28.0);
        clearBtn.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightMedium];
        [clearBtn setTitle:@"Xóa hết" forState:UIControlStateNormal];
        [clearBtn setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
        [clearBtn addTarget:self action:@selector(onClearTap) forControlEvents:UIControlEventTouchUpInside];
        [content addSubview:clearBtn];

        UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        closeBtn.frame = CGRectMake(w - 70.0, 16.0, 56.0, 28.0);
        closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
        [closeBtn setTitle:@"Đóng" forState:UIControlStateNormal];
        [closeBtn addTarget:self action:@selector(hideOverlay) forControlEvents:UIControlEventTouchUpInside];
        [content addSubview:closeBtn];

        // Tab Lich su / Da ghim
        self.segmentControl = [[UISegmentedControl alloc] initWithItems:@[@"Lịch sử", @"Đã ghim ★"]];
        self.segmentControl.selectedSegmentIndex = 0;
        self.segmentControl.frame = CGRectMake(16.0, 48.0, w - 32.0, 30.0);
        [self.segmentControl addTarget:self action:@selector(onSegmentChanged) forControlEvents:UIControlEventValueChanged];
        [content addSubview:self.segmentControl];

        // Thanh tim kiem nhanh
        self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(8.0, 82.0, w - 16.0, 40.0)];
        self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
        self.searchBar.placeholder = @"Tìm trong lịch sử sao chép...";
        self.searchBar.delegate = self;
        [content addSubview:self.searchBar];

        // Bang hien thi danh sach
        self.tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, 126.0, w, kLPSheetHeight - 126.0) style:UITableViewStylePlain];
        self.tableView.backgroundColor = [UIColor clearColor];
        self.tableView.dataSource = self;
        self.tableView.delegate = self;
        self.tableView.rowHeight = 62.0;
        self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
        self.tableView.tableFooterView = [UIView new];
        [content addSubview:self.tableView];

        self.emptyLabel = [[UILabel alloc] initWithFrame:CGRectMake(24.0, 180.0, w - 48.0, 60.0)];
        self.emptyLabel.textAlignment = NSTextAlignmentCenter;
        self.emptyLabel.numberOfLines = 2;
        self.emptyLabel.font = [UIFont systemFontOfSize:14.0];
        self.emptyLabel.textColor = [UIColor secondaryLabelColor];
        self.emptyLabel.hidden = YES;
        [content addSubview:self.emptyLabel];
    }
    return self;
}

- (void)attachToActiveScene {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]] &&
            scene.activationState == UISceneActivationStateForegroundActive) {
            self.windowScene = (UIWindowScene *)scene;
            break;
        }
    }
}

- (void)reloadList {
    BOOL showFavs = (self.segmentControl.selectedSegmentIndex == 1);
    NSArray<LPClipItem *> *source = showFavs
        ? [[LPPasteboardStore sharedStore] favoriteItems]
        : [[LPPasteboardStore sharedStore] historyItems];

    NSString *query = [self.searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (query.length > 0) {
        NSMutableArray<LPClipItem *> *matched = [NSMutableArray new];
        for (LPClipItem *it in source) {
            if ([it.content localizedCaseInsensitiveContainsString:query] ||
                [it.bundleIdentifier localizedCaseInsensitiveContainsString:query]) {
                [matched addObject:it];
            }
        }
        self.filteredItems = matched;
    } else {
        self.filteredItems = source;
    }

    self.emptyLabel.hidden = (self.filteredItems.count > 0);
    self.emptyLabel.text = showFavs
        ? @"Chưa có mục nào được ghim.\nVuốt sang phải hoặc bấm ★ để ghim mục quan trọng."
        : @"Chưa có lịch sử sao chép nào.\nHãy thử sao chép một đoạn chữ hoặc ảnh bất kỳ.";

    [self.tableView reloadData];
}

- (void)showOverlay {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self attachToActiveScene];
        CGRect bounds = [UIScreen mainScreen].bounds;
        self.frame = bounds;
        self.dimView.frame = bounds;

        [self reloadList];
        self.hidden = NO;
        self.isShowing = YES;

        CGRect startFrame = CGRectMake(0, bounds.size.height, bounds.size.width, kLPSheetHeight);
        if (self.sheetView.frame.origin.y >= bounds.size.height) {
            self.sheetView.frame = startFrame;
        }

        [UIView animateWithDuration:0.28
                              delay:0
             usingSpringWithDamping:0.86
              initialSpringVelocity:0.5
                            options:UIViewAnimationOptionCurveEaseOut
                         animations:^{
            self.dimView.alpha = 1.0;
            self.sheetView.frame = CGRectMake(0, bounds.size.height - kLPSheetHeight, bounds.size.width, kLPSheetHeight);
        } completion:nil];
    });
}

- (void)hideOverlay {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isShowing && self.hidden) return;
        self.isShowing = NO;
        [self.searchBar resignFirstResponder];

        CGRect bounds = self.bounds;
        [UIView animateWithDuration:0.22 animations:^{
            self.dimView.alpha = 0.0;
            self.sheetView.frame = CGRectMake(0, bounds.size.height, bounds.size.width, kLPSheetHeight);
        } completion:^(BOOL finished) {
            if (!self.isShowing) {
                self.hidden = YES;
            }
        }];
    });
}

- (void)reloadDataIfVisible {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.isShowing && !self.hidden) {
            [self reloadList];
        }
    });
}

- (void)onSegmentChanged {
    [self reloadList];
}

- (void)onClearTap {
    BOOL keepFavs = (self.segmentControl.selectedSegmentIndex == 0);
    [[LPPasteboardStore sharedStore] clearHistoryKeepingFavorites:keepFavs];
    [self reloadList];
}

#pragma mark - UISearchBarDelegate

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    [self reloadList];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

#pragma mark - UITableViewDataSource & Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.filteredItems.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"LPClipCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
        cell.textLabel.numberOfLines = 2;
        cell.detailTextLabel.font = [UIFont systemFontOfSize:11.5];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        cell.imageView.contentMode = UIViewContentModeScaleAspectFill;
        cell.imageView.clipsToBounds = YES;
        cell.imageView.layer.cornerRadius = 6.0;
    }

    LPClipItem *item = self.filteredItems[(NSUInteger)indexPath.row];
    LPPasteboardStore *store = [LPPasteboardStore sharedStore];

    NSString *preview = [[item.content stringByReplacingOccurrencesOfString:@"\n" withString:@" "]
                         stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    cell.textLabel.text = preview;

    NSString *appName = [store displayAppNameForBundleID:item.bundleIdentifier];
    NSString *relTime = [store relativeTimeForTimestamp:item.timestamp];
    cell.detailTextLabel.text = relTime.length > 0
        ? [NSString stringWithFormat:@"%@  •  %@", appName, relTime]
        : appName;

    if (item.isImage) {
        cell.imageView.image = [store imageForItem:item];
    } else {
        cell.imageView.image = nil;
    }

    BOOL fav = [store isFavorite:item];
    UIButton *starBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    starBtn.frame = CGRectMake(0, 0, 34, 34);
    starBtn.tag = indexPath.row;
    [starBtn setTitle:(fav ? @"★" : @"☆") forState:UIControlStateNormal];
    [starBtn setTitleColor:(fav ? [UIColor systemYellowColor] : [UIColor tertiaryLabelColor]) forState:UIControlStateNormal];
    starBtn.titleLabel.font = [UIFont systemFontOfSize:18.0];
    [starBtn addTarget:self action:@selector(onStarButtonTap:) forControlEvents:UIControlEventTouchUpInside];
    cell.accessoryView = starBtn;

    return cell;
}

- (void)onStarButtonTap:(UIButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)self.filteredItems.count) return;
    LPClipItem *item = self.filteredItems[(NSUInteger)idx];
    [[LPPasteboardStore sharedStore] toggleFavorite:item];
    [self reloadList];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    LPClipItem *item = self.filteredItems[(NSUInteger)indexPath.row];

    UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [haptic impactOccurred];

    [self hideOverlay];
    [[LPPasteboardStore sharedStore] applyItemToPasteboard:item autoPaste:self.autoPasteEnabled];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    LPClipItem *item = self.filteredItems[(NSUInteger)indexPath.row];
    BOOL isFavTab = (self.segmentControl.selectedSegmentIndex == 1);

    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                      title:@"Xóa"
                                                                    handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        [[LPPasteboardStore sharedStore] deleteItem:item fromFavorites:isFavTab];
        [self reloadList];
        completionHandler(YES);
    }];
    return [UISwipeActionsConfiguration configurationWithActions:@[del]];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView leadingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    LPClipItem *item = self.filteredItems[(NSUInteger)indexPath.row];
    BOOL fav = [[LPPasteboardStore sharedStore] isFavorite:item];

    UIContextualAction *pin = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                      title:(fav ? @"Bỏ ghim" : @"Ghim ★")
                                                                    handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        [[LPPasteboardStore sharedStore] toggleFavorite:item];
        [self reloadList];
        completionHandler(YES);
    }];
    pin.backgroundColor = [UIColor systemOrangeColor];
    return [UISwipeActionsConfiguration configurationWithActions:@[pin]];
}

@end
