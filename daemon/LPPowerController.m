#import "LPPowerController.h"
#import <math.h>
#import <string.h>

@interface LPPowerController () {
    io_service_t _service;
    IONotificationPortRef _notifyPort;
    io_object_t _interestNotification;
    dispatch_block_t _changeHandler;
}
@property (nonatomic, readwrite, copy) NSString *serviceClassName;
- (void)_handleIOKitInterest;
@end

static void LPPowerInterestCallback(void *refcon, io_service_t service, uint32_t messageType, void *messageArgument) {
    @autoreleasepool {
        LPPowerController *controller = (__bridge LPPowerController *)refcon;
        if (controller) {
            [controller _handleIOKitInterest];
        }
    }
}

@implementation LPPowerController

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

    const char *candidates[] = {
        "IOPMPowerSource",
        "AppleSmartBattery",
        "AppleARMPMUCharger"
    };

    for (size_t i = 0; i < sizeof(candidates) / sizeof(candidates[0]); i++) {
        CFMutableDictionaryRef matching = IOServiceMatching(candidates[i]);
        if (!matching) continue;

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

- (LPBatteryTelemetry)readTelemetry {
    LPBatteryTelemetry t;
    memset(&t, 0, sizeof(t));

    if (![self ensureConnected]) {
        return t;
    }

    CFMutableDictionaryRef cfProps = NULL;
    kern_return_t kr = IORegistryEntryCreateCFProperties(_service, &cfProps, kCFAllocatorDefault, 0);
    if (kr != KERN_SUCCESS || !cfProps) {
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

    NSNumber *rawTemp = props[@"Temperature"];
    if (rawTemp) {
        t.temperatureC = [rawTemp doubleValue] / 100.0;
    }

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

    NSDictionary *props = @{
        @"IsCharging": @(enabled),
        @"PredictiveChargingInhibit": @NO
    };

    kern_return_t kr = IORegistryEntrySetCFProperties(_service, (__bridge CFTypeRef)props);
    if (kr == KERN_SUCCESS) {
        return KERN_SUCCESS;
    }

    kr = IORegistryEntrySetCFProperty(_service, CFSTR("IsCharging"), enabled ? kCFBooleanTrue : kCFBooleanFalse);
    if (kr == KERN_SUCCESS) {
        return KERN_SUCCESS;
    }

    return IORegistryEntrySetCFProperty(_service, CFSTR("BatteryCharging"), enabled ? kCFBooleanTrue : kCFBooleanFalse);
}

- (kern_return_t)setInflowEnabled:(BOOL)enabled {
    if (![self ensureConnected]) {
        return KERN_FAILURE;
    }

    NSDictionary *props = @{
        @"ExternalConnected": @(enabled),
        @"IsCharging": @(enabled),
        @"PredictiveChargingInhibit": @NO
    };

    kern_return_t kr = IORegistryEntrySetCFProperties(_service, (__bridge CFTypeRef)props);
    if (kr != KERN_SUCCESS) {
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
        LPPowerInterestCallback,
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
    LPBatteryTelemetry t = [self readTelemetry];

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
