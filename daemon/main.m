#import <Foundation/Foundation.h>
#import <notify.h>
#import <signal.h>
#import <sys/stat.h>
#import <unistd.h>
#import "LPCommon.h"
#import "LPPowerController.h"

@interface LPConfig : NSObject
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) NSInteger maxCharge;
@property (nonatomic, assign) NSInteger minCharge;
@property (nonatomic, assign) BOOL useRawCapacity;
@property (nonatomic, assign) LPCutoffMode cutoffMode;
@property (nonatomic, assign) BOOL thermalProtect;
@property (nonatomic, assign) double tempCutoffC;
@property (nonatomic, assign) double tempResumeC;
@property (nonatomic, assign) NSInteger pollIntervalSec;
+ (instancetype)loadFromDisk;
@end

@implementation LPConfig

+ (instancetype)loadFromDisk {
    LPConfig *cfg = [LPConfig new];
    cfg.enabled         = YES;
    cfg.maxCharge       = 80;
    cfg.minCharge       = 75;
    cfg.useRawCapacity  = NO;
    cfg.cutoffMode      = LPCutoffModeBypass;
    cfg.thermalProtect  = YES;
    cfg.tempCutoffC     = 39.0;
    cfg.tempResumeC     = 35.0;
    cfg.pollIntervalSec = 15;

    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:kLPPrefsPath];
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return cfg;
    }

    if (dict[kLPPrefBatteryEnabled])  cfg.enabled         = [dict[kLPPrefBatteryEnabled] boolValue];
    if (dict[kLPPrefMaxCharge])       cfg.maxCharge       = [dict[kLPPrefMaxCharge] integerValue];
    if (dict[kLPPrefMinCharge])       cfg.minCharge       = [dict[kLPPrefMinCharge] integerValue];
    if (dict[kLPPrefUseRawCapacity])  cfg.useRawCapacity  = [dict[kLPPrefUseRawCapacity] boolValue];
    if (dict[kLPPrefCutoffMode])      cfg.cutoffMode      = (LPCutoffMode)[dict[kLPPrefCutoffMode] integerValue];
    if (dict[kLPPrefThermalProtect])  cfg.thermalProtect  = [dict[kLPPrefThermalProtect] boolValue];
    if (dict[kLPPrefTempCutoffC])     cfg.tempCutoffC     = [dict[kLPPrefTempCutoffC] doubleValue];
    if (dict[kLPPrefTempResumeC])     cfg.tempResumeC     = [dict[kLPPrefTempResumeC] doubleValue];
    if (dict[kLPPrefPollIntervalSec]) cfg.pollIntervalSec = [dict[kLPPrefPollIntervalSec] integerValue];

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

@interface LPDaemonEngine : NSObject
@property (nonatomic, strong) LPPowerController *power;
@property (nonatomic, strong) LPConfig *config;
@property (nonatomic, strong) dispatch_queue_t workQueue;
@property (nonatomic, strong) dispatch_source_t pollTimer;
@property (nonatomic, assign) BOOL timerRunning;

@property (nonatomic, assign) LPChargeState state;
@property (nonatomic, assign) BOOL overrideOnceActive;
@property (nonatomic, assign) BOOL lastExternalConnected;
@property (nonatomic, assign) BOOL currentlyInhibited;
@property (nonatomic, assign) NSTimeInterval lastApplyTime;

- (void)start;
- (void)shutdownAndRestore;
@end

@implementation LPDaemonEngine

- (instancetype)init {
    self = [super init];
    if (self) {
        _power = [LPPowerController new];
        _config = [LPConfig loadFromDisk];
        _workQueue = dispatch_queue_create("com.loganmai.loganpred.work", DISPATCH_QUEUE_SERIAL);
        _state = LPChargeStateIdleUnplugged;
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
            NSLog(@"[LoganPre] Khong tim thay IOPMPowerSource / AppleSmartBattery!");
        } else {
            NSLog(@"[LoganPre] Da ket noi IOKit service: %@", self.power.serviceClassName);
        }

        __weak typeof(self) weakSelf = self;
        [self.power startMonitoringOnQueue:self.workQueue handler:^{
            [weakSelf evaluateStateWithReason:@"iokit-event"];
        }];

        self.pollTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, self.workQueue);
        dispatch_source_set_event_handler(self.pollTimer, ^{
            [weakSelf evaluateStateWithReason:@"poll-timer"];
        });
        [self updateTimerInterval];

        // Lang nghe thay doi cau hinh tu Settings
        int prefsToken = 0;
        notify_register_dispatch(kLPNotifyPrefsChanged.UTF8String, &prefsToken, self.workQueue, ^(int token) {
            self.config = [LPConfig loadFromDisk];
            [self updateTimerInterval];
            [self evaluateStateWithReason:@"prefs-changed"];
        });

        // Sac day 100% 1 lan
        int overrideToken = 0;
        notify_register_dispatch(kLPNotifyOverrideOnce.UTF8String, &overrideToken, self.workQueue, ^(int token) {
            self.overrideOnceActive = YES;
            [self evaluateStateWithReason:@"override-once"];
        });

        // Khoi phuc sac mac dinh
        int restoreToken = 0;
        notify_register_dispatch(kLPNotifyForceRestore.UTF8String, &restoreToken, self.workQueue, ^(int token) {
            self.overrideOnceActive = NO;
            self.currentlyInhibited = NO;
            [self.power restoreDefaults];
            [self evaluateStateWithReason:@"force-restore"];
        });

        // Kayoko-style Clipboard relay: chuyen tiep su kien thay doi Pasteboard he thong toi SpringBoard
        int pasteboardToken = 0;
        notify_register_dispatch("com.apple.pasteboard.notify.changed", &pasteboardToken, self.workQueue, ^(int token) {
            notify_post(kLPNotifyPasteboardChanged.UTF8String);
        });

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
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (inhibit == self.currentlyInhibited && (now - self.lastApplyTime) < 1.5) {
        return;
    }

    kern_return_t kr = KERN_SUCCESS;
    if (inhibit) {
        if (self.config.cutoffMode == LPCutoffModeDisableInflow) {
            kr = [self.power setInflowEnabled:NO];
        } else {
            kr = [self.power setChargingEnabled:NO];
        }
    } else {
        kr = [self.power restoreDefaults];
    }

    if (kr == KERN_SUCCESS) {
        self.currentlyInhibited = inhibit;
        self.lastApplyTime = now;
    } else {
        NSLog(@"[LoganPre] Canh bao: IOKit write that bai (kr=0x%x, inhibit=%d)", kr, inhibit);
    }
}

- (void)evaluateStateWithReason:(NSString *)reason {
    LPBatteryTelemetry t = [self.power readTelemetry];
    if (!t.valid) {
        return;
    }

    NSInteger pct = self.config.useRawCapacity ? t.rawCapacity : t.currentCapacity;
    LPChargeState prevState = self.state;

    BOOL cablePresent = t.externalConnected || (self.currentlyInhibited && self.config.cutoffMode == LPCutoffModeDisableInflow && t.externalChargeCapable);

    if (self.lastExternalConnected && !cablePresent) {
        self.overrideOnceActive = NO;
        if (self.currentlyInhibited) {
            [self applyInhibit:NO];
        }
    }
    self.lastExternalConnected = cablePresent;

    [self setPollingActive:cablePresent];

    if (!self.config.enabled) {
        self.state = LPChargeStateDisabled;
        if (self.currentlyInhibited) {
            [self applyInhibit:NO];
        }
        [self publishStatusWithTelemetry:t effectivePct:pct forceNotify:(prevState != self.state)];
        return;
    }

    if (!cablePresent) {
        self.state = LPChargeStateIdleUnplugged;
        if (self.currentlyInhibited) {
            [self applyInhibit:NO];
        }
        [self publishStatusWithTelemetry:t effectivePct:pct forceNotify:(prevState != self.state)];
        return;
    }

    if (t.atCriticalLevel || pct <= kLPFailsafeMinBatteryPct) {
        self.state = LPChargeStateFailsafeLowBattery;
        [self applyInhibit:NO];
        [self publishStatusWithTelemetry:t effectivePct:pct forceNotify:(prevState != self.state)];
        return;
    }

    if (self.config.thermalProtect && t.temperatureC > 1.0) {
        if (self.state == LPChargeStatePausedThermal) {
            if (t.temperatureC > self.config.tempResumeC) {
                if (!self.currentlyInhibited || t.isCharging) {
                    [self applyInhibit:YES];
                }
                [self publishStatusWithTelemetry:t effectivePct:pct forceNotify:NO];
                return;
            }
        } else if (t.temperatureC >= self.config.tempCutoffC) {
            self.state = LPChargeStatePausedThermal;
            [self applyInhibit:YES];
            [self publishStatusWithTelemetry:t effectivePct:pct forceNotify:YES];
            return;
        }
    }

    if (self.overrideOnceActive) {
        self.state = LPChargeStateOverrideOnce;
        if (self.currentlyInhibited || !t.isCharging) {
            [self applyInhibit:NO];
        }
        [self publishStatusWithTelemetry:t effectivePct:pct forceNotify:(prevState != self.state)];
        return;
    }

    if (self.state == LPChargeStatePausedLimit) {
        if (pct <= self.config.minCharge) {
            self.state = LPChargeStateCharging;
            [self applyInhibit:NO];
        } else {
            if (t.isCharging || !self.currentlyInhibited) {
                [self applyInhibit:YES];
            }
        }
    } else {
        if (pct >= self.config.maxCharge) {
            self.state = LPChargeStatePausedLimit;
            [self applyInhibit:YES];
        } else {
            self.state = LPChargeStateCharging;
            if (self.currentlyInhibited) {
                [self applyInhibit:NO];
            }
        }
    }

    [self publishStatusWithTelemetry:t effectivePct:pct forceNotify:(prevState != self.state)];
}

- (void)publishStatusWithTelemetry:(LPBatteryTelemetry)t effectivePct:(NSInteger)pct forceNotify:(BOOL)forceNotify {
    NSDictionary *status = @{
        @"state": @(self.state),
        @"stateText": LPStateDisplayName(self.state),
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

    [status writeToFile:kLPStatusPath atomically:YES];
    chmod(kLPStatusPath.fileSystemRepresentation, 0644);

    if (forceNotify) {
        notify_post(kLPNotifyStatusChanged.UTF8String);
    }
}

- (void)shutdownAndRestore {
    dispatch_sync(self.workQueue, ^{
        [self setPollingActive:NO];
        [self.power restoreDefaults];
        [self.power disconnect];
    });
}

@end

static void printUsage(void) {
    printf("Usage: loganpred [--daemon | --status | --diag | --enable | --disable | --override-once | --restore]\n");
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        if (argc > 1) {
            NSString *arg = [NSString stringWithUTF8String:argv[1]];

            if ([arg isEqualToString:@"--diag"]) {
                LPPowerController *ctrl = [LPPowerController new];
                NSDictionary *diag = [ctrl runDiagnostics];
                NSData *json = [NSJSONSerialization dataWithJSONObject:diag options:NSJSONWritingPrettyPrinted error:nil];
                if (json) {
                    printf("%.*s\n", (int)json.length, (const char *)json.bytes);
                }
                return [diag[@"iokitWriteSupported"] boolValue] ? 0 : 1;
            }
            if ([arg isEqualToString:@"--status"]) {
                NSDictionary *st = [NSDictionary dictionaryWithContentsOfFile:kLPStatusPath];
                if (!st) {
                    printf("Chua co du lieu trang thai (loganpred chua chay?).\n");
                    return 1;
                }
                NSData *json = [NSJSONSerialization dataWithJSONObject:st options:NSJSONWritingPrettyPrinted error:nil];
                printf("%.*s\n", (int)json.length, (const char *)json.bytes);
                return 0;
            }
            if ([arg isEqualToString:@"--enable"]) {
                LPPowerController *ctrl = [LPPowerController new];
                kern_return_t kr = [ctrl setChargingEnabled:YES];
                printf("setChargingEnabled(YES) -> 0x%x\n", kr);
                return kr == KERN_SUCCESS ? 0 : 1;
            }
            if ([arg isEqualToString:@"--disable"]) {
                LPPowerController *ctrl = [LPPowerController new];
                kern_return_t kr = [ctrl setChargingEnabled:NO];
                printf("setChargingEnabled(NO) -> 0x%x\n", kr);
                return kr == KERN_SUCCESS ? 0 : 1;
            }
            if ([arg isEqualToString:@"--override-once"]) {
                notify_post(kLPNotifyOverrideOnce.UTF8String);
                printf("Da gui lenh sac day 100%% 1 lan.\n");
                return 0;
            }
            if ([arg isEqualToString:@"--restore"]) {
                LPPowerController *ctrl = [LPPowerController new];
                kern_return_t kr = [ctrl restoreDefaults];
                notify_post(kLPNotifyForceRestore.UTF8String);
                printf("restoreDefaults() -> 0x%x\n", kr);
                return kr == KERN_SUCCESS ? 0 : 1;
            }
            if (![arg isEqualToString:@"--daemon"]) {
                printUsage();
                return 1;
            }
        }

        LPDaemonEngine *engine = [LPDaemonEngine new];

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
