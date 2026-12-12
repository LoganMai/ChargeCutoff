#import "LPBaseListController.h"
#import <CoreFoundation/CoreFoundation.h>
#import <notify.h>
#import "LPCommon.h"

@implementation LPBaseListController

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return [specifier propertyForKey:@"default"];

    CFPropertyListRef cfVal = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kLPBundleID);
    if (cfVal) {
        return CFBridgingRelease(cfVal);
    }

    NSDictionary *settings = [NSDictionary dictionaryWithContentsOfFile:kLPPrefsPath];
    return settings[key] ?: [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return;

    // 1. Ghi qua CFPreferences de SpringBoard va cac app UIKit (sandbox) doc duoc ngay khong can respring
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)kLPBundleID);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kLPBundleID);

    // 2. Dong bo file plist truc tiep cho daemon quyen root (loganpred)
    NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithContentsOfFile:kLPPrefsPath] ?: [NSMutableDictionary new];
    settings[key] = value;

    // Giu khoang tre an toan >= 2% giua maxCharge va minCharge
    if ([key isEqualToString:kLPPrefMaxCharge] || [key isEqualToString:kLPPrefMinCharge]) {
        NSInteger maxPct = settings[kLPPrefMaxCharge] ? [settings[kLPPrefMaxCharge] integerValue] : 80;
        NSInteger minPct = settings[kLPPrefMinCharge] ? [settings[kLPPrefMinCharge] integerValue] : 75;
        if (minPct >= maxPct - 2) {
            NSNumber *adjusted = @(MAX(20, maxPct - 5));
            settings[kLPPrefMinCharge] = adjusted;
            CFPreferencesSetAppValue((__bridge CFStringRef)kLPPrefMinCharge, (__bridge CFPropertyListRef)adjusted, (__bridge CFStringRef)kLPBundleID);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kLPBundleID);
        }
    }

    [settings writeToFile:kLPPrefsPath atomically:YES];
    notify_post(kLPNotifyPrefsChanged.UTF8String);
}

- (void)showAlertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
