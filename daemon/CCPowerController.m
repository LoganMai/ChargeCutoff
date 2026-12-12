#import "CCPowerController.h"
#import <math.h>
#import <string.h>

@interface CCPowerController () {
    io_service_t _service;
    IONotificationPortRef _notifyPort;
    io_object_t _interestNotification;
    dispatch_block_t _changeHandler;
}
@property (nonatomic, readwrite, copy) NSString *serviceClassName;
- (void)_handleIOKitInterest;
@end

static void CCPowerInterestCallback(void *refcon, io_service_t service, uint32_t messageType, void *messageArgument) {
    @autoreleasepool {
        CCPowerController *controller = (__bridge CCPowerController *)refcon;
        if (controller) {
            [controller _handleIOKitInterest];
        }
    }
}

@implementation CCPowerController

- (instancetype)init {
    self = [super init];
    if (self) {
        _service = 0;
        _notifyPort = NULL;
        _interestNotification = 0;
        _serviceClassName = @"Unavailable";
    }
    return self;
}

- (void)dealloc {
    [self disconnect];
}

- (BOOL)connect {
    if (_service != 0) {
        return YES;
    }

    // Thu tu uu tien matching:
    // 1. IOPMPowerSource: lop co so chung cho ca AppleARMPMUCharger (<= iPhone XS) va AppleSmartBattery (>= iPhone 11)
    // 2. Fallback truc tiep theo ten driver cu the
    const char *candidates[] = {
        "IOPMPowerSource",
        "AppleSmartBattery",
        "AppleARMPMUCharger"
    };

    for (size_t i = 0; i < sizeof(candidates) / sizeof(candidates[0]); i++) {
        CFMutableDictionaryRef matching = IOServiceMatching(candidates[i]);
        if (!matching) continue;

        // IOServiceGetMatchingService tieu thu reference cua matching dictionary
        io_service_t found = IOServiceGetMatchingService(kIOMasterPortDefault, matching);
        if (found != 0) {
            _service = found;
            io_name_t clsName = {0};
            if (IOObjectGetClass(_service, clsName) == KERN_SUCCESS) {
                self.serviceClassName = [NSString stringWithUTF8String:clsName];
            } else {
                self.serviceClassName = [NSString stringWithUTF8String:candidates[i]];
            }
            return YES;
        }
    }
    return NO;
}

- (void)disconnect {
    [self stopMonitoring];
    if (_service != 0) {
        IOObjectRelease(_service);
        _service = 0;
    }
}

- (BOOL)ensureConnected {
    if (_service != 0) return YES;
    return [self connect];
}

- (CCBatteryTelemetry)readTelemetry {
    CCBatteryTelemetry t;
    memset(&t, 0, sizeof(t));

    if (![self ensureConnected]) {
        return t;
    }

    CFMutableDictionaryRef cfProps = NULL;
    kern_return_t kr = IORegistryEntryCreateCFProperties(_service, &cfProps, kCFAllocatorDefault, 0);
    if (kr != KERN_SUCCESS || !cfProps) {
        // Neu service bi huy/reset, thu ket noi lai o lan doc ke tiep
        [self disconnect];
        return t;
    }

    NSDictionary *props = CFBridgingRelease(cfProps);
    t.valid = YES;

    t.currentCapacity       = [props[@"CurrentCapacity"] integerValue];
    t.externalConnected     = [props[@"ExternalConnected"] boolValue];
    t.externalChargeCapable = [props[@"ExternalChargeCapable"] boolValue];
    t.isCharging            = [props[@"IsCharging"] boolValue];
    t.atCriticalLevel       = [props[@"AtCriticalLevel"] boolValue];
    t.voltageMV             = [props[@"Voltage"] integerValue];
    t.amperageMA            = (NSInteger)[props[@"InstantAmperage"] longLongValue];
    t.cycleCount            = [props[@"CycleCount"] integerValue];
    t.designCapacity        = [props[@"DesignCapacity"] integerValue];
    t.nominalCapacity       = [props[@"NominalChargeCapacity"] integerValue];

    // Nhiet do trong IOKit co don vi 0.01 do C (vi du 3450 = 34.50 C)
    NSNumber *rawTemp = props[@"Temperature"];
    if (rawTemp) {
        t.temperatureC = [rawTemp doubleValue] / 100.0;
    }

    // Tinh RawCapacity % chinh xac theo cell pin (neu co)
    NSNumber *rawCur = props[@"AppleRawCurrentCapacity"] ?: props[@"RawCurrentCapacity"];
    NSNumber *rawMax = props[@"AppleRawMaxCapacity"] ?: props[@"NominalChargeCapacity"];
    if (rawCur && rawMax && [rawMax doubleValue] > 0.0) {
        double pct = ([rawCur doubleValue] / [rawMax doubleValue]) * 100.0;
        if (pct < 0.0) pct = 0.0;
        if (pct > 100.0) pct = 100.0;
        t.rawCapacity = (NSInteger)llround(pct);
    } else {
        t.rawCapacity = t.currentCapacity;
    }

    // Doc cong suat cu sac tu AdapterDetails
    NSDictionary *adapter = props[@"AdapterDetails"];
    if ([adapter isKindOfClass:[NSDictionary class]]) {
        t.adapterWatts = [adapter[@"Watts"] integerValue];
    }

    return t;
}

- (kern_return_t)setChargingEnabled:(BOOL)enabled {
    if (![self ensureConnected]) {
        return KERN_FAILURE;
    }

    // Co che chinh (duoc chung minh tren ChargeLimiter / iOS 12-17):
    // PredictiveChargingInhibit = @NO la cong tac tong cho phep ghi de IsCharging tren IOPMPowerSource.
    NSDictionary *props = @{
        @"IsCharging": @(enabled),
        @"PredictiveChargingInhibit": @NO
    };

    kern_return_t kr = IORegistryEntrySetCFProperties(_service, (__bridge CFTypeRef)props);
    if (kr == KERN_SUCCESS) {
        return KERN_SUCCESS;
    }

    // Fallback 1: ghi rieng key IsCharging
    kr = IORegistryEntrySetCFProperty(_service, CFSTR("IsCharging"), enabled ? kCFBooleanTrue : kCFBooleanFalse);
    if (kr == KERN_SUCCESS) {
        return KERN_SUCCESS;
    }

    // Fallback 2: mot so ban PMIC/iOS dung key BatteryCharging
    return IORegistryEntrySetCFProperty(_service, CFSTR("BatteryCharging"), enabled ? kCFBooleanTrue : kCFBooleanFalse);
}

- (kern_return_t)setInflowEnabled:(BOOL)enabled {
    if (![self ensureConnected]) {
        return KERN_FAILURE;
    }

    // Che do ngat nguon vao (Disable Inflow):
    // Can than: khong phai moi PMIC deu ho tro tat ExternalConnected bang phan mem.
    NSDictionary *props = @{
        @"ExternalConnected": @(enabled),
        @"IsCharging": @(enabled),
        @"PredictiveChargingInhibit": @NO
    };

    kern_return_t kr = IORegistryEntrySetCFProperties(_service, (__bridge CFTypeRef)props);
    if (kr != KERN_SUCCESS) {
        // Fallback sang ngat sac cell pin neu PMIC tu choi ngat inflow
        return [self setChargingEnabled:enabled];
    }
    return KERN_SUCCESS;
}

- (kern_return_t)restoreDefaults {
    if (![self ensureConnected]) {
        return KERN_FAILURE;
    }

    NSDictionary *props = @{
        @"ExternalConnected": @YES,
        @"IsCharging": @YES,
        @"PredictiveChargingInhibit": @NO
    };

    kern_return_t kr = IORegistryEntrySetCFProperties(_service, (__bridge CFTypeRef)props);
    if (kr != KERN_SUCCESS) {
        kr = [self setChargingEnabled:YES];
    }
    return kr;
}

- (BOOL)startMonitoringOnQueue:(dispatch_queue_t)queue handler:(dispatch_block_t)handler {
    [self stopMonitoring];
    if (![self ensureConnected]) {
        return NO;
    }

    _changeHandler = [handler copy];
    _notifyPort = IONotificationPortCreate(kIOMasterPortDefault);
    if (!_notifyPort) {
        return NO;
    }

    IONotificationPortSetDispatchQueue(_notifyPort, queue);

    kern_return_t kr = IOServiceAddInterestNotification(
        _notifyPort,
        _service,
        kIOGeneralInterest,
        CCPowerInterestCallback,
        (__bridge void *)self,
        &_interestNotification
    );

    if (kr != KERN_SUCCESS) {
        [self stopMonitoring];
        return NO;
    }
    return YES;
}

- (void)stopMonitoring {
    if (_interestNotification != 0) {
        IOObjectRelease(_interestNotification);
        _interestNotification = 0;
    }
    if (_notifyPort != NULL) {
        IONotificationPortDestroy(_notifyPort);
        _notifyPort = NULL;
    }
    _changeHandler = nil;
}

- (void)_handleIOKitInterest {
    if (_changeHandler) {
        _changeHandler();
    }
}

- (NSDictionary<NSString *, id> *)runDiagnostics {
    BOOL connected = [self ensureConnected];
    CCBatteryTelemetry t = [self readTelemetry];

    // Thu ghi trang thai hien tai (khong lam thay doi hanh vi sac) de kiem tra quyen entitlements
    kern_return_t writeCheck = KERN_FAILURE;
    if (connected && t.valid) {
        writeCheck = [self setChargingEnabled:t.isCharging];
    }

    return @{
        @"connected": @(connected),
        @"serviceClass": self.serviceClassName ?: @"Unknown",
        @"telemetryValid": @(t.valid),
        @"currentCapacity": @(t.currentCapacity),
        @"rawCapacity": @(t.rawCapacity),
        @"externalConnected": @(t.externalConnected),
        @"externalChargeCapable": @(t.externalChargeCapable),
        @"isCharging": @(t.isCharging),
        @"temperatureC": @(t.temperatureC),
        @"voltageMV": @(t.voltageMV),
        @"amperageMA": @(t.amperageMA),
        @"cycleCount": @(t.cycleCount),
        @"adapterWatts": @(t.adapterWatts),
        @"iokitWriteReturn": @(writeCheck),
        @"iokitWriteSupported": @(writeCheck == KERN_SUCCESS)
    };
}

@end
