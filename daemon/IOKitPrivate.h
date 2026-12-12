#ifndef CC_IOKIT_PRIVATE_H
#define CC_IOKIT_PRIVATE_H

#import <CoreFoundation/CoreFoundation.h>
#import <mach/mach.h>
#import <dispatch/dispatch.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef mach_port_t io_object_t;
typedef io_object_t io_registry_entry_t;
typedef io_object_t io_service_t;
typedef io_object_t io_iterator_t;
typedef struct IONotificationPort *IONotificationPortRef;
typedef char io_name_t[128];

typedef void (*IOServiceInterestCallback)(
    void *refcon,
    io_service_t service,
    uint32_t messageType,
    void *messageArgument
);

#ifndef kIOMasterPortDefault
#define kIOMasterPortDefault ((mach_port_t)0)
#endif

#ifndef kIOGeneralInterest
#define kIOGeneralInterest "IOGeneralInterest"
#endif

extern CFMutableDictionaryRef IOServiceMatching(const char *name);
extern io_service_t IOServiceGetMatchingService(mach_port_t masterPort, CFDictionaryRef matching);
extern kern_return_t IOObjectRelease(io_object_t object);
extern kern_return_t IOObjectGetClass(io_object_t object, io_name_t className);

extern kern_return_t IORegistryEntryCreateCFProperties(
    io_registry_entry_t entry,
    CFMutableDictionaryRef *properties,
    CFAllocatorRef allocator,
    uint32_t options
);

extern kern_return_t IORegistryEntrySetCFProperties(
    io_registry_entry_t entry,
    CFTypeRef properties
);

extern kern_return_t IORegistryEntrySetCFProperty(
    io_registry_entry_t entry,
    CFStringRef propertyName,
    CFTypeRef property
);

extern IONotificationPortRef IONotificationPortCreate(mach_port_t masterPort);
extern void IONotificationPortDestroy(IONotificationPortRef notify);
extern void IONotificationPortSetDispatchQueue(IONotificationPortRef notify, dispatch_queue_t queue);

extern kern_return_t IOServiceAddInterestNotification(
    IONotificationPortRef notifyPort,
    io_service_t service,
    const io_name_t interestType,
    IOServiceInterestCallback callback,
    void *refCon,
    io_object_t *notification
);

#ifdef __cplusplus
}
#endif

#endif // CC_IOKIT_PRIVATE_H
