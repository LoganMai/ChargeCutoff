#import <Foundation/Foundation.h>
#import "LPCommon.h"
#import "IOKitPrivate.h"

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    BOOL valid;
    NSInteger currentCapacity;
    NSInteger rawCapacity;
    BOOL externalConnected;
    BOOL externalChargeCapable;
    BOOL isCharging;
    BOOL atCriticalLevel;
    double temperatureC;
    NSInteger voltageMV;
    NSInteger amperageMA;
    NSInteger cycleCount;
    NSInteger adapterWatts;
    NSInteger designCapacity;
    NSInteger nominalCapacity;
} LPBatteryTelemetry;

@interface LPPowerController : NSObject

@property (nonatomic, readonly, copy) NSString *serviceClassName;

- (BOOL)connect;
- (void)disconnect;
- (LPBatteryTelemetry)readTelemetry;

- (kern_return_t)setChargingEnabled:(BOOL)enabled;
- (kern_return_t)setInflowEnabled:(BOOL)enabled;
- (kern_return_t)restoreDefaults;

- (BOOL)startMonitoringOnQueue:(dispatch_queue_t)queue handler:(dispatch_block_t)handler;
- (void)stopMonitoring;

- (NSDictionary<NSString *, id> *)runDiagnostics;

@end

NS_ASSUME_NONNULL_END
