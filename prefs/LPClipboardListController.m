#import "LPClipboardListController.h"
#import <notify.h>
#import "LPCommon.h"
#import "LPPasteboardStore.h"

@implementation LPClipboardListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Clipboard" target:self];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"Lịch sử Clipboard";
}

- (void)openOverlayPreview {
    notify_post(kLPNotifyClipShow.UTF8String);
}

- (void)clearHistoryOnly {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Xóa lịch sử sao chép?"
                                                                   message:@"Xóa toàn bộ mục lịch sử thường (vẫn giữ nguyên các mục Đã ghim ★)."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Xóa lịch sử" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[LPPasteboardStore sharedStore] clearHistoryKeepingFavorites:YES];
        notify_post(kLPNotifyClipClearHistory.UTF8String);
        [self showAlertTitle:@"Đã xóa" message:@"Lịch sử sao chép đã được dọn sạch (giữ lại mục ghim)."];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)clearEverything {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Xóa tất cả kể cả mục ghim?"
                                                                   message:@"Hành động này sẽ xóa sạch toàn bộ lịch sử, ảnh lưu tạm và cả các mục Đã ghim."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Xóa tất cả" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[LPPasteboardStore sharedStore] clearHistoryKeepingFavorites:NO];
        notify_post(kLPNotifyClipClearAll.UTF8String);
        [self showAlertTitle:@"Đã xóa sạch" message:@"Đã xóa toàn bộ dữ liệu Clipboard của LoganPre."];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
