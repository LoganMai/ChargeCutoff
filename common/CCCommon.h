#ifndef CC_COMMON_H
#define CC_COMMON_H

#import <Foundation/Foundation.h>

// Rootless / Rootful path compatibility helper (safe for NSString* variables)
#if __has_include(<rootless.h>)
    #import <rootless.h>
#endif

static inline NSString *CCRootPathNS(NSString *path) {
#if defined(ROOT_PATH_NS_VAR)
    return ROOT_PATH_NS_VAR(path);
#elif defined(THEOS_PACKAGE_SCHEME_ROOTLESS) || defined(ROOTLESS)
    return [@"/var/jb" stringByAppendingString:path];
#else
    return path;
#endif
}
#define CC_ROOT_PATH_NS(path) CCRootPathNS(path)

// Bundle & domain identifiers
static NSString *const kCCBundleID         = @"com.local.chargecutoff";
static NSString *const kCCPrefsPath        = @"/var/mobile/Library/Preferences/com.local.chargecutoff.plist";
static NSString *const kCCStatusPath       = @"/var/mobile/Library/Preferences/com.local.chargecutoff.status.plist";

// Darwin Notifications
static NSString *const kCCNotifyPrefsChanged  = @"com.local.chargecutoff.prefsChanged";
static NSString *const kCCNotifyStatusChanged = @"com.local.chargecutoff.statusChanged";
static NSString *const kCCNotifyOverrideOnce  = @"com.local.chargecutoff.overrideOnce";
static NSString *const kCCNotifyForceRestore  = @"com.local.chargecutoff.forceRestore";

// Preference keys
static NSString *const kCCPrefEnabled           = @"enabled";
static NSString *const kCCPrefMaxCharge         = @"maxCharge";          // % ngat sac (default 80)
static NSString *const kCCPrefMinCharge         = @"minCharge";          // % sac lai / hysteresis (default 75)
static NSString *const kCCPrefUseRawCapacity    = @"useRawCapacity";     // Dung % phan cung thay vi % iOS UI
static NSString *const kCCPrefCutoffMode        = @"cutoffMode";         // 0 = Bypass (IsCharging=NO), 1 = DisableInflow
static NSString *const kCCPrefThermalProtect    = @"thermalProtect";     // Bat bao ve nhiet do
static NSString *const kCCPrefTempCutoffC       = @"tempCutoffC";        // Nguong ngat khi nong (default 39.0 C)
static NSString *const kCCPrefTempResumeC       = @"tempResumeC";        // Nguong sac lai khi nguoi (default 35.0 C)
static NSString *const kCCPrefMuteChime         = @"muteChimeWhilePaused"; // Tat am/sang man hinh khi dang giu nguong
static NSString *const kCCPrefPollIntervalSec   = @"pollIntervalSec";    // Chu ky du phong khi cam sac (default 15s)

// Safety floor: never inhibit charging at or below this percentage
static const NSInteger kCCFailsafeMinBatteryPct = 15;

typedef NS_ENUM(NSInteger, CCCutoffMode) {
    CCCutoffModeBypass        = 0, // Ngat dong vao pin, dung nguon truc tiep tu cu sac (khuyen nghi)
    CCCutoffModeDisableInflow = 1, // Ngat hoan toan nguon vao (may xa pin toi minCharge roi sac lai)
};

typedef NS_ENUM(NSInteger, CCChargeState) {
    CCChargeStateIdleUnplugged      = 0,
    CCChargeStateCharging           = 1,
    CCChargeStatePausedLimit        = 2,
    CCChargeStatePausedThermal      = 3,
    CCChargeStateOverrideOnce       = 4,
    CCChargeStateFailsafeLowBattery = 5,
    CCChargeStateDisabled           = 6,
};

static inline NSString *CCStateDisplayName(CCChargeState state) {
    switch (state) {
        case CCChargeStateIdleUnplugged:      return @"Chưa cắm sạc";
        case CCChargeStateCharging:           return @"Đang sạc";
        case CCChargeStatePausedLimit:        return @"Đã ngắt sạc (đạt ngưỡng %)";
        case CCChargeStatePausedThermal:      return @"Đã ngắt sạc (quá nhiệt)";
        case CCChargeStateOverrideOnce:       return @"Sạc đầy 100% (1 lần)";
        case CCChargeStateFailsafeLowBattery: return @"An toàn pin yếu (ép sạc)";
        case CCChargeStateDisabled:           return @"Đã tắt tweak";
    }
    return @"Không xác định";
}

#endif // CC_COMMON_H
