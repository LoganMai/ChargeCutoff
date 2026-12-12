#import <Foundation/Foundation.h>
#import "CCCommon.h"
#import "IOKitPrivate.h"

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    BOOL valid;
    NSInteger currentCapacity;      // % hien thi cua iOS (0..100)
    NSInteger rawCapacity;          // % tinh tu RawCurrentCapacity / RawMaxCapacity
    BOOL externalConnected;         // Da cam cap/de sac
    BOOL externalChargeCapable;     // Nguon sac du kha nang nap pin
    BOOL isCharging;                // Dong dien dang nap vao cell pin
    BOOL atCriticalLevel;           // Pin o muc nguy hiem
    double temperatureC;            // Nhiet do pin (do C)
    NSInteger voltageMV;            // Dien ap (mV)
    NSInteger amperageMA;           // Dong tuc thoi (mA, am = xa, duong = sac)
    NSInteger cycleCount;           // So chu ky sac
    NSInteger adapterWatts;         // Cong suat cu sac (W)
    NSInteger designCapacity;       // Dung luong thiet ke (mAh)
    NSInteger nominalCapacity;      // Dung luong thuc te (mAh)
} CCBatteryTelemetry;

@interface CCPowerController : NSObject

@property (nonatomic, readonly, copy) NSString *serviceClassName;

- (BOOL)connect;
- (void)disconnect;

- (CCBatteryTelemetry)readTelemetry;

// Bat/tat nap dien vao cell pin (che do Bypass / AlDente-style)
- (kern_return_t)setChargingEnabled:(BOOL)enabled;

// Bat/tat nguon vao (che do Disable Inflow - tuy PMIC ho tro)
- (kern_return_t)setInflowEnabled:(BOOL)enabled;

// Khoi phuc trang thai sac mac dinh (an toan)
- (kern_return_t)restoreDefaults;

// Dang ky nhan su kien IOKit thay doi trang thai nguon/pin tren queue
- (BOOL)startMonitoringOnQueue:(dispatch_queue_t)queue handler:(dispatch_block_t)handler;
- (void)stopMonitoring;

// Chay chan doan IOKit (in ra thong tin service & kiem tra quyen ghi)
- (NSDictionary<NSString *, id> *)runDiagnostics;

@end

NS_ASSUME_NONNULL_END
