#ifndef LP_COMMON_H
#define LP_COMMON_H

#import <Foundation/Foundation.h>

// Bundle & domain identifiers
static NSString *const kLPBundleID          = @"com.loganmai.loganpre";
static NSString *const kLPPrefsPath         = @"/var/mobile/Library/Preferences/com.loganmai.loganpre.plist";
static NSString *const kLPStatusPath        = @"/var/mobile/Library/Preferences/com.loganmai.loganpre.status.plist";

// Clipboard data storage (accessible by SpringBoard & Settings as mobile)
static NSString *const kLPDataDir           = @"/var/mobile/Library/LoganPre";
static NSString *const kLPClipHistoryPath   = @"/var/mobile/Library/LoganPre/history.json";
static NSString *const kLPClipImagesDir     = @"/var/mobile/Library/LoganPre/images";

// Darwin Notifications
static NSString *const kLPNotifyPrefsChanged       = @"com.loganmai.loganpre.prefsChanged";
static NSString *const kLPNotifyStatusChanged      = @"com.loganmai.loganpre.statusChanged";
static NSString *const kLPNotifyOverrideOnce       = @"com.loganmai.loganpre.overrideOnce";
static NSString *const kLPNotifyForceRestore       = @"com.loganmai.loganpre.forceRestore";
static NSString *const kLPNotifyPasteboardChanged  = @"com.loganmai.loganpre.pasteboardChanged";
static NSString *const kLPNotifyClipShow           = @"com.loganmai.loganpre.clipShow";
static NSString *const kLPNotifyClipHide           = @"com.loganmai.loganpre.clipHide";
static NSString *const kLPNotifyClipPaste          = @"com.loganmai.loganpre.clipPaste";
static NSString *const kLPNotifyClipHistoryUpdated = @"com.loganmai.loganpre.clipHistoryUpdated";
static NSString *const kLPNotifyClipClearHistory   = @"com.loganmai.loganpre.clipClearHistory";
static NSString *const kLPNotifyClipClearAll       = @"com.loganmai.loganpre.clipClearAll";

// Battery Preference keys
static NSString *const kLPPrefBatteryEnabled     = @"enabled";
static NSString *const kLPPrefMaxCharge          = @"maxCharge";
static NSString *const kLPPrefMinCharge          = @"minCharge";
static NSString *const kLPPrefUseRawCapacity     = @"useRawCapacity";
static NSString *const kLPPrefCutoffMode         = @"cutoffMode";
static NSString *const kLPPrefThermalProtect     = @"thermalProtect";
static NSString *const kLPPrefTempCutoffC        = @"tempCutoffC";
static NSString *const kLPPrefTempResumeC        = @"tempResumeC";
static NSString *const kLPPrefMuteChime          = @"muteChimeWhilePaused";
static NSString *const kLPPrefShowBanner         = @"showBanner";
static NSString *const kLPPrefPollIntervalSec    = @"pollIntervalSec";

// Clipboard Preference keys (Kayoko-style)
static NSString *const kLPPrefClipEnabled        = @"clipEnabled";
static NSString *const kLPPrefClipActivationMode = @"clipActivationMode"; // 0=DictationKey, 1=PredictionBar, 2=StatusBarOnly
static NSString *const kLPPrefClipStatusBarTap   = @"clipStatusBarDoubleTap";
static NSString *const kLPPrefClipSaveText       = @"clipSaveText";
static NSString *const kLPPrefClipSaveImages     = @"clipSaveImages";
static NSString *const kLPPrefClipAutoPaste      = @"clipAutoPaste";
static NSString *const kLPPrefClipMaxItems       = @"clipMaxItems";

// Safety floor: never inhibit charging at or below this percentage
static const NSInteger kLPFailsafeMinBatteryPct = 15;

typedef NS_ENUM(NSInteger, LPCutoffMode) {
    LPCutoffModeBypass        = 0,
    LPCutoffModeDisableInflow = 1,
};

typedef NS_ENUM(NSInteger, LPChargeState) {
    LPChargeStateIdleUnplugged      = 0,
    LPChargeStateCharging           = 1,
    LPChargeStatePausedLimit        = 2,
    LPChargeStatePausedThermal      = 3,
    LPChargeStateOverrideOnce       = 4,
    LPChargeStateFailsafeLowBattery = 5,
    LPChargeStateDisabled           = 6,
};

typedef NS_ENUM(NSInteger, LPClipActivationMode) {
    LPClipActivationDictationKey   = 0, // Nhan nut Mic doc chinh ta tren ban phim
    LPClipActivationPredictionBar  = 1, // Thanh goi y ban phim khi chuyen sang phim 123
    LPClipActivationStatusBarOnly  = 2, // Chi mo bang cham 2 lan thanh trang thai / trong Cai dat
};

static inline NSString *LPStateDisplayName(LPChargeState state) {
    switch (state) {
        case LPChargeStateIdleUnplugged:      return @"Chưa cắm sạc";
        case LPChargeStateCharging:           return @"Đang sạc";
        case LPChargeStatePausedLimit:        return @"Đã ngắt sạc (đạt ngưỡng %)";
        case LPChargeStatePausedThermal:      return @"Đã ngắt sạc (quá nhiệt)";
        case LPChargeStateOverrideOnce:       return @"Sạc đầy 100% (1 lần)";
        case LPChargeStateFailsafeLowBattery: return @"An toàn pin yếu (ép sạc)";
        case LPChargeStateDisabled:           return @"Đã tắt ngắt sạc";
    }
    return @"Không xác định";
}

#endif // LP_COMMON_H
