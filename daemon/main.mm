#import <Foundation/Foundation.h>
#import <notify.h>
#import <signal.h>
#import <sys/stat.h>
#import <unistd.h>
#import "CCCommon.h"
#import "CCPowerController.h"

@interface CCConfig : NSObject
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) NSInteger maxCharge;
@property (nonatomic, assign) NSInteger minCharge;
@property (nonatomic, assign) BOOL useRawCapacity;
@property (nonatomic, assign) CCCutoffMode cutoffMode;
@property (nonatomic, assign) BOOL thermalProtect;
@property (nonatomic, assign) double tempCutoffC;
@property (nonatomic, assign) double tempResumeC;
@property (nonatomic, assign) NSInteger pollIntervalSec;
+ (instancetype)loadFromDisk;
@end

@implementation CCConfig

+ (instancetype)loadFromDisk {
    CCConfig *cfg = [CCConfig new];
    // Gia tri mac dinh an toan
    cfg.enabled         = YES;
    cfg.maxCharge       = 80;
    cfg.minCharge       = 75;
    cfg.useRawCapacity  = NO;
    cfg.cutoffMode      = CCCutoffModeBypass;
    cfg.thermalProtect  = YES;
    cfg.tempCutoffC     = 39.0;
    cfg.tempResumeC     = 35.0;
    cfg.pollIntervalSec = 15;

    NSString *path = CC_ROOT_PATH_NS(kCCPrefsPath);
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:path];
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return cfg;
    }

    if (dict[kCCPrefEnabled])         cfg.enabled         = [dict[kCCPrefEnabled] boolValue];
    if (dict[kCCPrefMaxCharge])       cfg.maxCharge       = [dict[kCCPrefMaxCharge] integerValue];
    if (dict[kCCPrefMinCharge])       cfg.minCharge       = [dict[kCCPrefMinCharge] integerValue];
    if (dict[kCCPrefUseRawCapacity])  cfg.useRawCapacity  = [dict[kCCPrefUseRawCapacity] boolValue];
    if (dict[kCCPrefCutoffMode])      cfg.cutoffMode      = (CCCutoffMode)[dict[kCCPrefCutoffMode] integerValue];
    if (dict[kCCPrefThermalProtect])  cfg.thermalProtect  = [dict[kCCPrefThermalProtect] boolValue];
    if (dict[kCCPrefTempCutoffC])     cfg.tempCutoffC     = [dict[kCCPrefTempCutoffC] doubleValue];
    if (dict[kCCPrefTempResumeC])     cfg.tempResumeC     = [dict[kCCPrefTempResumeC] doubleValue];
    if (dict[kCCPrefPollIntervalSec]) cfg.pollIntervalSec = [dict[kCCPrefPollIntervalSec] integerValue];

    // Rang buoc an toan (Sanity clamping)
    if (cfg.maxCharge < 40) cfg.maxCharge = 40;
    if (cfg.maxCharge > 98) cfg.maxCharge = 98;
    if (cfg.minCharge < 20) cfg.minCharge = 20;
    if (cfg.minCharge >= cfg.maxCharge - 2) {
        cfg.minCharge = MAX(20, cfg.maxCharge - 5);
    }

    if (cfg.tempCutoffC < 32.0) cfg.tempCutoffC = 32.0;
    if (cfg.tempCutoffC > 48.0) cfg.tempCutoffC = 48.0;
    if (cfg.tempResumeC >= cfg.tempCutoffC - 1.5) {
        cfg.tempResumeC = cfg.tempCutoffC - 3.0;
    }

    if (cfg.pollIntervalSec < 5)   cfg.pollIntervalSec = 5;
    if (cfg.pollIntervalSec > 120) cfg.pollIntervalSec = 120;

    return cfg;
}

@end

@interface CCDaemonEngine : NSObject
@property (nonatomic, strong) CCPowerController *power;
@property (nonatomic, strong) CCConfig *config;
@property (nonatomic, strong) dispatch_queue_t workQueue;
@property (nonatomic, strong) dispatch_source_t pollTimer;
@property (nonatomic, assign) BOOL timerRunning;

@property (nonatomic, assign) CCChargeState state;
@property (nonatomic, assign) BOOL overrideOnceActive;
@property (nonatomic, assign) BOOL lastExternalConnected;
@property (nonatomic, assign) BOOL currentlyInhibited;
@property (nonatomic, assign) NSTimeInterval lastApplyTime;

- (void)start;
- (void)shutdownAndRestore;
@end

@implementation CCDaemonEngine

- (instancetype)init {
    self = [super init];
    if (self) {
        _power = [CCPowerController new];
        _config = [CCConfig loadFromDisk];
        _workQueue = dispatch_queue_create("com.local.chargecutoffd.work", DISPATCH_QUEUE_SERIAL);
        _state = CCChargeStateIdleUnplugged;
        _overrideOnceActive = NO;
        _lastExternalConnected = NO;
        _currentlyInhibited = NO;
        _lastApplyTime = 0;
    }
    return self;
}

- (void)start {
    dispatch_async(self.workQueue, ^{
        if (![self.power connect]) {
            NSLog(@"[ChargeCutoff] Khong tim thay IOPMPowerSource / AppleSmartBattery!");
        } else {
            NSLog(@"[ChargeCutoff] Da ket noi IOKit service: %@", self.power.serviceClassName);
        }

        // 1. Lang nghe su kien phan cung tu IOKit (khong ton pin khi khong cam sac)
        __weak typeof(self) weakSelf = self;
        [self.power startMonitoringOnQueue:self.workQueue handler:^{
            [weakSelf evaluateStateWithReason:@"iokit-event"];
        }];

        // 2. Timer du phong (chi chay khi dang cam sac de giu trang thai neu powerd ghi de)
        self.pollTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, self.workQueue);
        dispatch_source_set_event_handler(self.pollTimer, ^{
            [weakSelf evaluateStateWithReason:@"poll-timer"];
        });
        [self updateTimerInterval];

        // 3. Lang nghe Darwin notifications tu Settings / SpringBoard
        int prefsToken = 0;
        notify_register_dispatch(kCCNotifyPrefsChanged.UTF8String, &prefsToken, self.workQueue, ^(int token) {
            self.config = [CCConfig loadFromDisk];
            [self updateTimerInterval];
            NSLog(@"[ChargeCutoff] Reload config: enabled=%d max=%ld min=%ld mode=%ld thermal=%d(%.1f/%.1f)",
                  self.config.enabled, (long)self.config.maxCharge, (long)self.config.minCharge,
                  (long)self.config.cutoffMode, self.config.thermalProtect,
                  self.config.tempCutoffC, self.config.tempResumeC);
            [self evaluateStateWithReason:@"prefs-changed"];
        });

        int overrideToken = 0;
        notify_register_dispatch(kCCNotifyOverrideOnce.UTF8String, &overrideToken, self.workQueue, ^(int token) {
            self.overrideOnceActive = YES;
            NSLog(@"[ChargeCutoff] Kich hoat sac day 100%% 1 lan (overrideOnce=YES)");
            [self evaluateStateWithReason:@"override-once"];
        });

        int restoreToken = 0;
        notify_register_dispatch(kCCNotifyForceRestore.UTF8String, &restoreToken, self.workQueue, ^(int token) {
            self.overrideOnceActive = NO;
            self.currentlyInhibited = NO;
            [self.power restoreDefaults];
            NSLog(@"[ChargeCutoff] Khoi phuc trang thai sac mac dinh theo yeu cau");
            [self evaluateStateWithReason:@"force-restore"];
        });

        // Danh gia lan dau ngay khi khoi dong daemon
        [self evaluateStateWithReason:@"startup"];
    });
}

- (void)updateTimerInterval {
    if (!self.pollTimer) return;
    uint64_t intervalNs = (uint64_t)self.config.pollIntervalSec * NSEC_PER_SEC;
    dispatch_source_set_timer(
        self.pollTimer,
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)intervalNs),
        intervalNs,
        1 * NSEC_PER_SEC
    );
}

- (void)setPollingActive:(BOOL)active {
    if (!self.pollTimer) return;
    if (active && !self.timerRunning) {
        dispatch_resume(self.pollTimer);
        self.timerRunning = YES;
    } else if (!active && self.timerRunning) {
        dispatch_suspend(self.pollTimer);
        self.timerRunning = NO;
    }
}

- (void)applyInhibit:(BOOL)inhibit {
    // Debounce 1.5s neu trang thai khong doi va vua ghi
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (inhibit == self.currentlyInhibited && (now - self.lastApplyTime) < 1.5) {
        return;
    }

    kern_return_t kr = KERN_SUCCESS;
    if (inhibit) {
        if (self.config.cutoffMode == CCCutoffModeDisableInflow) {
            kr = [self.power setInflowEnabled:NO];
        } else {
            kr = [self.power setChargingEnabled:NO];
        }
    } else {
        // Khi mo sac lai, luon khoi phuc ca inflow va charging
        kr = [self.power restoreDefaults];
    }

    if (kr == KERN_SUCCESS) {
        self.currentlyInhibited = inhibit;
        self.lastApplyTime = now;
    } else {
        NSLog(@"[ChargeCutoff] Canh bao: IOKit write that bai (kr=0x%x, inhibit=%d)", kr, inhibit);
    }
}

- (void)evaluateStateWithReason:(NSString *)reason {
    CCBatteryTelemetry t = [self.power readTelemetry];
    if (!t.valid) {
        return;
    }

    NSInteger pct = self.config.useRawCapacity ? t.rawCapacity : t.currentCapacity;
    CCChargeState prevState = self.state;

    // Phat hien rut cap sac -> tu dong xoa co overrideOnce & khoi phuc sac mac dinh
    // Luu y: o che do DisableInflow, ExternalConnected co the bi an khi dang inhibit,
    // nen chi coi la rut cap neu khong o che do DisableInflow dang inhibit, hoac ExternalChargeCapable == NO.
    BOOL cablePresent = t.externalConnected || (self.currentlyInhibited && self.config.cutoffMode == CCCutoffModeDisableInflow && t.externalChargeCapable);

    if (self.lastExternalConnected && !cablePresent) {
        self.overrideOnceActive = NO;
        if (self.currentlyInhibited) {
            [self applyInhibit:NO];
        }
    }
    self.lastExternalConnected = cablePresent;

    // Chi bat timer du phong khi dang cam sac
    [self setPollingActive:cablePresent];

    // 1. Tweak bi tat
    if (!self.config.enabled) {
        self.state = CCChargeStateDisabled;
        if (self.currentlyInhibited) {
            [self applyInhibit:NO];
        }
        [self publishStatusWithTelemetry:t effectivePct:pct forceNotify:(prevState != self.state)];
        return;
    }

    // 2. Khong cam sac
    if (!cablePresent) {
        self.state = CCChargeStateIdleUnplugged;
        if (self.currentlyInhibited) {
            [self applyInhibit:NO];
        }
        [self publishStatusWithTelemetry:t effectivePct:pct forceNotify:(prevState != self.state)];
        return;
    }

    // 3. Failsafe: pin yeu nguy hiem -> LUON cho phep sac
    if (t.atCriticalLevel || pct <= kCCFailsafeMinBatteryPct) {
        self.state = CCChargeStateFailsafeLowBattery;
        [self applyInhibit:NO];
        [self publishStatusWithTelemetry:t effectivePct:pct forceNotify:(prevState != self.state)];
        return;
    }

    // 4. Bao ve qua nhiet (uu tien cao hon ca OverrideOnce de tranh chai/phong pin)
    if (self.config.thermalProtect && t.temperatureC > 1.0) {
        if (self.state == CCChargeStatePausedThermal) {
            if (t.temperatureC > self.config.tempResumeC) {
                // Chua du nguoi -> giu ngat sac
                if (!self.currentlyInhibited || t.isCharging) {
                    [self applyInhibit:YES];
                }
                [self publishStatusWithTelemetry:t effectivePct:pct forceNotify:NO];
                return;
            }
            // Da nguoi duoi tempResumeC -> di tiep xuong logic % pin
        } else if (t.temperatureC >= self.config.tempCutoffC) {
            self.state = CCChargeStatePausedThermal;
            [self applyInhibit:YES];
            NSLog(@"[ChargeCutoff] Ngat sac do qua nhiet: %.1f C >= %.1f C", t.temperatureC, self.config.tempCutoffC);
            [self publishStatusWithTelemetry:t effectivePct:pct forceNotify:YES];
            return;
        }
    }

    // 5. Che do sac day 100% 1 lan
    if (self.overrideOnceActive) {
        self.state = CCChargeStateOverrideOnce;
        if (self.currentlyInhibited || !t.isCharging) {
            [self applyInhibit:NO];
        }
        [self publishStatusWithTelemetry:t effectivePct:pct forceNotify:(prevState != self.state)];
        return;
    }

    // 6. State Machine Hysteresis cho nguong % pin
    if (self.state == CCChargeStatePausedLimit) {
        if (pct <= self.config.minCharge) {
            // Pin tut xuong nguong duoi -> bat sac lai
            self.state = CCChargeStateCharging;
            [self applyInhibit:NO];
            NSLog(@"[ChargeCutoff] Pin dat nguong duoi (%ld%% <= %ld%%) -> bat sac lai",
                  (long)pct, (long)self.config.minCharge);
        } else {
            // Van trong vung tre (minCharge < pct) -> dam bao powerd khong tu y bat sac lai
            if (t.isCharging || !self.currentlyInhibited) {
                [self applyInhibit:YES];
            }
        }
    } else {
        if (pct >= self.config.maxCharge) {
            // Cham nguong ngat -> ngat sac
            self.state = CCChargeStatePausedLimit;
            [self applyInhibit:YES];
            NSLog(@"[ChargeCutoff] Pin dat nguong tren (%ld%% >= %ld%%) -> ngat sac (%@)",
                  (long)pct, (long)self.config.maxCharge,
                  self.config.cutoffMode == CCCutoffModeBypass ? @"Bypass" : @"DisableInflow");
        } else {
            self.state = CCChargeStateCharging;
            if (self.currentlyInhibited) {
                [self applyInhibit:NO];
            }
        }
    }

    [self publishStatusWithTelemetry:t effectivePct:pct forceNotify:(prevState != self.state)];
}

- (void)publishStatusWithTelemetry:(CCBatteryTelemetry)t effectivePct:(NSInteger)pct forceNotify:(BOOL)forceNotify {
    NSDictionary *status = @{
        @"state": @(self.state),
        @"stateText": CCStateDisplayName(self.state),
        @"effectivePct": @(pct),
        @"currentCapacity": @(t.currentCapacity),
        @"rawCapacity": @(t.rawCapacity),
        @"externalConnected": @(t.externalConnected),
        @"isCharging": @(t.isCharging),
        @"inhibited": @(self.currentlyInhibited),
        @"temperatureC": @(t.temperatureC),
        @"voltageMV": @(t.voltageMV),
        @"amperageMA": @(t.amperageMA),
        @"cycleCount": @(t.cycleCount),
        @"adapterWatts": @(t.adapterWatts),
        @"serviceClass": self.power.serviceClassName ?: @"Unknown",
        @"updatedAt": @([[NSDate date] timeIntervalSince1970])
    };

    NSString *statusPath = CC_ROOT_PATH_NS(kCCStatusPath);
    [status writeToFile:statusPath atomically:YES];
    // Dam bao SpringBoard/Settings (chay user mobile) doc duoc file status
    chmod(statusPath.fileSystemRepresentation, 0644);

    if (forceNotify) {
        notify_post(kCCNotifyStatusChanged.UTF8String);
    }
}

- (void)shutdownAndRestore {
    dispatch_sync(self.workQueue, ^{
        NSLog(@"[ChargeCutoff] Dang dung daemon -> khoi phuc sac mac dinh...");
        [self setPollingActive:NO];
        [self.power restoreDefaults];
        [self.power disconnect];
    });
}

@end

static void printUsage(void) {
    printf("Usage: chargecutoffd [--daemon | --status | --diag | --enable | --disable | --override-once | --restore]\n");
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        if (argc > 1) {
            NSString *arg = [NSString stringWithUTF8String:argv[1]];

            if ([arg isEqualToString:@"--diag"]) {
                CCPowerController *ctrl = [CCPowerController new];
                NSDictionary *diag = [ctrl runDiagnostics];
                NSData *json = [NSJSONSerialization dataWithJSONObject:diag options:NSJSONWritingPrettyPrinted error:nil];
                if (json) {
                    printf("%.*s\n", (int)json.length, (const char *)json.bytes);
                }
                return [diag[@"iokitWriteSupported"] boolValue] ? 0 : 1;
            }
            if ([arg isEqualToString:@"--status"]) {
                NSString *statusPath = CC_ROOT_PATH_NS(kCCStatusPath);
                NSDictionary *st = [NSDictionary dictionaryWithContentsOfFile:statusPath];
                if (!st) {
                    printf("Chua co du lieu trang thai (daemon chua chay?).\n");
                    return 1;
                }
                NSData *json = [NSJSONSerialization dataWithJSONObject:st options:NSJSONWritingPrettyPrinted error:nil];
                printf("%.*s\n", (int)json.length, (const char *)json.bytes);
                return 0;
            }
            if ([arg isEqualToString:@"--enable"]) {
                CCPowerController *ctrl = [CCPowerController new];
                kern_return_t kr = [ctrl setChargingEnabled:YES];
                printf("setChargingEnabled(YES) -> 0x%x\n", kr);
                return kr == KERN_SUCCESS ? 0 : 1;
            }
            if ([arg isEqualToString:@"--disable"]) {
                CCPowerController *ctrl = [CCPowerController new];
                kern_return_t kr = [ctrl setChargingEnabled:NO];
                printf("setChargingEnabled(NO) -> 0x%x\n", kr);
                return kr == KERN_SUCCESS ? 0 : 1;
            }
            if ([arg isEqualToString:@"--override-once"]) {
                notify_post(kCCNotifyOverrideOnce.UTF8String);
                printf("Da gui lenh sac day 100%% 1 lan.\n");
                return 0;
            }
            if ([arg isEqualToString:@"--restore"]) {
                CCPowerController *ctrl = [CCPowerController new];
                kern_return_t kr = [ctrl restoreDefaults];
                notify_post(kCCNotifyForceRestore.UTF8String);
                printf("restoreDefaults() -> 0x%x\n", kr);
                return kr == KERN_SUCCESS ? 0 : 1;
            }
            if (![arg isEqualToString:@"--daemon"]) {
                printUsage();
                return 1;
            }
        }

        // Daemon mode
        CCDaemonEngine *engine = [CCDaemonEngine new];

        // Chan SIGTERM / SIGINT bang GCD de restore IOKit an toan truoc khi thoat
        signal(SIGTERM, SIG_IGN);
        signal(SIGINT, SIG_IGN);

        dispatch_source_t termSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(termSrc, ^{
            [engine shutdownAndRestore];
            exit(0);
        });
        dispatch_resume(termSrc);

        dispatch_source_t intSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGINT, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(intSrc, ^{
            [engine shutdownAndRestore];
            exit(0);
        });
        dispatch_resume(intSrc);

        [engine start];
        dispatch_main();
    }
    return 0;
}
