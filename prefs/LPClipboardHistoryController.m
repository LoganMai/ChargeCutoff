#import "LPClipboardHistoryController.h"
#import <notify.h>
#import "LPCommon.h"
#import "LPPasteboardStore.h"

@interface LPClipboardHistoryController () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate> {
    int _updatedToken;
}
@property (nonatomic, strong) UISegmentedControl *segment;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray<LPClipItem *> *items;
@end

@implementation LPClipboardHistoryController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"Kho Clipboard";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.items = @[];

    UIBarButtonItem *clearBtn = [[UIBarButtonItem alloc] initWithTitle:@"Xóa hết"
                                                                 style:UIBarButtonItemStylePlain
                                                                target:self
                                                                action:@selector(onClearAllTap)];
    clearBtn.tintColor = [UIColor systemRedColor];
    self.navigationItem.rightBarButtonItem = clearBtn;

    self.segment = [[UISegmentedControl alloc] initWithItems:@[@"Lịch sử", @"Đã ghim ★"]];
    self.segment.selectedSegmentIndex = 0;
    self.segment.translatesAutoresizingMaskIntoConstraints = NO;
    [self.segment addTarget:self action:@selector(reloadData) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.segment];

    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectZero];
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.placeholder = @"Tìm kiếm văn bản hoặc tên ứng dụng...";
    self.searchBar.delegate = self;
    self.searchBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.searchBar];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = 64.0;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tableView];

    self.emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.numberOfLines = 3;
    self.emptyLabel.font = [UIFont systemFontOfSize:14.0];
    self.emptyLabel.textColor = [UIColor secondaryLabelColor];
    self.emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.emptyLabel];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.segment.topAnchor constraintEqualToAnchor:safe.topAnchor constant:10.0],
        [self.segment.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16.0],
        [self.segment.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16.0],

        [self.searchBar.topAnchor constraintEqualToAnchor:self.segment.bottomAnchor constant:4.0],
        [self.searchBar.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:8.0],
        [self.searchBar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-8.0],

        [self.tableView.topAnchor constraintEqualToAnchor:self.searchBar.bottomAnchor constant:2.0],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.emptyLabel.centerXAnchor constraintEqualToAnchor:self.tableView.centerXAnchor],
        [self.emptyLabel.centerYAnchor constraintEqualToAnchor:self.tableView.centerYAnchor constant:-30.0],
        [self.emptyLabel.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:32.0],
        [self.emptyLabel.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-32.0]
    ]];

    __weak typeof(self) weakSelf = self;
    notify_register_dispatch(kLPNotifyClipHistoryUpdated.UTF8String, &_updatedToken, dispatch_get_main_queue(), ^(int token) {
        [weakSelf reloadData];
    });
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadData];
}

- (void)dealloc {
    if (_updatedToken != 0) notify_cancel(_updatedToken);
}

- (void)reloadData {
    BOOL favTab = (self.segment.selectedSegmentIndex == 1);
    LPPasteboardStore *store = [LPPasteboardStore sharedStore];
    NSArray<LPClipItem *> *source = favTab ? [store favoriteItems] : [store historyItems];

    NSString *q = [self.searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (q.length > 0) {
        NSMutableArray<LPClipItem *> *filtered = [NSMutableArray new];
        for (LPClipItem *it in source) {
            if ([it.content localizedCaseInsensitiveContainsString:q] ||
                [it.bundleIdentifier localizedCaseInsensitiveContainsString:q]) {
                [filtered addObject:it];
            }
        }
        self.items = filtered;
    } else {
        self.items = source;
    }

    self.emptyLabel.hidden = (self.items.count > 0);
    self.emptyLabel.text = favTab
        ? @"Chưa có mục nào được ghim ★.\nVuốt phải trên một mục ở tab Lịch sử để ghim."
        : @"Chưa có dữ liệu Clipboard.\nSao chép một đoạn chữ hoặc ảnh bất kỳ để bắt đầu lưu.";

    [self.tableView reloadData];
}

- (void)onClearAllTap {
    BOOL keepFavs = (self.segment.selectedSegmentIndex == 0);
    [[LPPasteboardStore sharedStore] clearHistoryKeepingFavorites:keepFavs];
    [self reloadData];
}

#pragma mark - UISearchBarDelegate

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    [self reloadData];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

#pragma mark - UITableViewDataSource & Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"LPHistoryCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
        cell.textLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightMedium];
        cell.textLabel.numberOfLines = 2;
        cell.detailTextLabel.font = [UIFont systemFontOfSize:12.0];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        cell.imageView.contentMode = UIViewContentModeScaleAspectFill;
        cell.imageView.clipsToBounds = YES;
        cell.imageView.layer.cornerRadius = 6.0;
    }

    LPClipItem *item = self.items[(NSUInteger)indexPath.row];
    LPPasteboardStore *store = [LPPasteboardStore sharedStore];

    NSString *preview = [[item.content stringByReplacingOccurrencesOfString:@"\n" withString:@" "]
                         stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    cell.textLabel.text = preview;

    NSString *appName = [store displayAppNameForBundleID:item.bundleIdentifier];
    NSString *rel = [store relativeTimeForTimestamp:item.timestamp];
    cell.detailTextLabel.text = rel.length > 0 ? [NSString stringWithFormat:@"%@  •  %@", appName, rel] : appName;
    cell.imageView.image = item.isImage ? [store imageForItem:item] : nil;

    BOOL fav = [store isFavorite:item];
    cell.accessoryType = fav ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    LPClipItem *item = self.items[(NSUInteger)indexPath.row];
    [[LPPasteboardStore sharedStore] applyItemToPasteboard:item autoPaste:NO];

    UIAlertController *toast = [UIAlertController alertControllerWithTitle:@"Đã sao chép lại"
                                                                   message:(item.isImage ? @"Ảnh đã được đưa vào bộ nhớ tạm." : item.content)
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [toast addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:toast animated:YES completion:nil];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    LPClipItem *item = self.items[(NSUInteger)indexPath.row];
    BOOL favTab = (self.segment.selectedSegmentIndex == 1);
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                      title:@"Xóa"
                                                                    handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        [[LPPasteboardStore sharedStore] deleteItem:item fromFavorites:favTab];
        [self reloadData];
        completionHandler(YES);
    }];
    return [UISwipeActionsConfiguration configurationWithActions:@[del]];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView leadingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    LPClipItem *item = self.items[(NSUInteger)indexPath.row];
    BOOL fav = [[LPPasteboardStore sharedStore] isFavorite:item];
    UIContextualAction *pin = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                      title:(fav ? @"Bỏ ghim" : @"Ghim ★")
                                                                    handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        [[LPPasteboardStore sharedStore] toggleFavorite:item];
        [self reloadData];
        completionHandler(YES);
    }];
    pin.backgroundColor = [UIColor systemOrangeColor];
    return [UISwipeActionsConfiguration configurationWithActions:@[pin]];
}

@end
