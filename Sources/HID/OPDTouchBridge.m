// SPDX-License-Identifier: BSD-2-Clause-Patent
// Device creation, cover and keyboard matching adapted from dudu-cyan's
// VKeyHidBridge.m (PR 373, 5ea33801). The Swift view owns all key lifetimes.
#import "OPDTouchBridge.h"
#import "VirtualKeyboardReport.h"
#define OPD_HID_DEVICE (!ERHAI_SIMULATED)
#if OPD_HID_DEVICE
#import <IOKit/hidsystem/IOHIDUserDevice.h>
#import <IOKit/IOMessage.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/hid/IOHIDDevice.h>
#import <IOKit/hid/IOHIDKeys.h>
#import <IOKit/hid/IOHIDManager.h>
#import <mach/mach_time.h>
#include <unistd.h>
#include "Sm8750BoardServices.h"
#endif

@interface OPDTouchBridge () {
    NSMutableSet<NSValue *> *_extKbds;
    BOOL _coverAttached;
    BOOL _consumerDown;
    NSUInteger _consumerGeneration;
#if !OPD_HID_DEVICE
    BOOL (^_reportHandler)(NSData *);
#else
    IOHIDUserDeviceRef _device;
#if OPD_HID_DEVICE
    IONotificationPortRef _coverPort;
    io_iterator_t _coverMatches;
    io_service_t _cover;
    io_object_t _coverInterest;
    IOHIDManagerRef _extKbdMgr;
#endif
#endif
}
@property (nonatomic, readwrite) BOOL hidConnected;
@property (nonatomic, readwrite) BOOL hasExternalHardwareKeyboard;
#if OPD_HID_DEVICE
- (void)coverMatched:(io_iterator_t)iterator;
- (void)coverChanged:(natural_t)type;
- (void)addExtKbd:(IOHIDDeviceRef)dev;
- (void)removeExtKbd:(IOHIDDeviceRef)dev;
#endif
@end

#if OPD_HID_DEVICE
static uint32_t hidUintProp(IOHIDDeviceRef dev, CFStringRef key) {
    CFTypeRef v = IOHIDDeviceGetProperty(dev, key);
    if (!v || CFGetTypeID(v) != CFNumberGetTypeID()) return 0;
    int32_t out = 0;
    CFNumberGetValue((CFNumberRef)v, kCFNumberSInt32Type, &out);
    return (uint32_t)out;
}

static BOOL hidBoolProp(IOHIDDeviceRef dev, CFStringRef key) {
    CFTypeRef v = IOHIDDeviceGetProperty(dev, key);
    return v && CFGetTypeID(v) == CFBooleanGetTypeID() && CFBooleanGetValue((CFBooleanRef)v);
}

static NSString *hidStringProp(IOHIDDeviceRef dev, CFStringRef key) {
    CFTypeRef value = IOHIDDeviceGetProperty(dev, key);
    return value && CFGetTypeID(value) == CFStringGetTypeID()
         ? (__bridge NSString *)value : nil;
}

static BOOL isExternalKeyboard(IOHIDDeviceRef dev) {
    NSString *transport = hidStringProp(dev, CFSTR(kIOHIDTransportKey));
    // Match erhai-osk: a pen may present as a keyboard with no letter keys.
    CFTypeRef descriptor = IOHIDDeviceGetProperty(dev, CFSTR(kIOHIDReportDescriptorKey));
    bool letters = descriptor && CFGetTypeID(descriptor) == CFDataGetTypeID() &&
        erhai_osk_types_letters(CFDataGetBytePtr(descriptor), (size_t)CFDataGetLength(descriptor));
    return erhai_osk_is_external_keyboard(hidBoolProp(dev, CFSTR(kIOHIDBuiltInKey)),
        hidUintProp(dev, CFSTR(kIOHIDVendorIDKey)),
        hidUintProp(dev, CFSTR(kIOHIDProductIDKey)), transport.UTF8String,
        hidUintProp(dev, CFSTR(kIOHIDPrimaryUsagePageKey)),
        hidUintProp(dev, CFSTR(kIOHIDPrimaryUsageKey)), letters);
}

static void onCoverMatched(void *ctx, io_iterator_t iterator) {
    [(__bridge OPDTouchBridge *)ctx coverMatched:iterator];
}

static void onCoverChanged(void *ctx, io_service_t service, natural_t type, void *argument) {
    (void)service; (void)argument;
    [(__bridge OPDTouchBridge *)ctx coverChanged:type];
}

static void onExtMatched(void *ctx, IOReturn result, void *sender, IOHIDDeviceRef dev) {
    (void)sender;
    if (result == kIOReturnSuccess) [(__bridge OPDTouchBridge *)ctx addExtKbd:dev];
}

static void onExtRemoved(void *ctx, IOReturn result, void *sender, IOHIDDeviceRef dev) {
    (void)result; (void)sender;
    [(__bridge OPDTouchBridge *)ctx removeExtKbd:dev];
}

static void closeManager(IOHIDManagerRef manager) {
    if (!manager) return;
    IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), kCFRunLoopCommonModes);
    IOHIDManagerClose(manager, kIOHIDOptionsTypeNone);
    CFRelease(manager);
}
#endif

@implementation OPDTouchBridge

- (instancetype)init {
    if ((self = [super init])) _extKbds = [NSMutableSet set];
    return self;
}

- (void)dealloc { [self stop]; }

#if !OPD_HID_DEVICE
- (instancetype)initWithReportHandler:(BOOL (^)(NSData *))handler {
    if ((self = [self init])) _reportHandler = [handler copy];
    return self;
}
- (BOOL)start {
    if (_hidConnected) return YES;
    _hidConnected = _reportHandler != nil;
    return [self clearAllKeys];
}
#if ERHAI_SIMULATED
- (void)simulateCover:(BOOL)attached {
    _coverAttached = attached;
    [self refreshExternalKeyboardState];
}
- (void)simulateExternalDevice:(uintptr_t)identifier attached:(BOOL)attached {
    NSValue *key = [NSValue valueWithPointer:(const void *)identifier];
    if (attached) [_extKbds addObject:key]; else [_extKbds removeObject:key];
    [self refreshExternalKeyboardState];
}
#endif
#else
- (BOOL)start {
    if (_device) return YES;
    NSDictionary *properties = @{
        @(kIOHIDReportDescriptorKey): [NSData dataWithBytes:erhai_keyboard_descriptor length:sizeof erhai_keyboard_descriptor],
        @(kIOHIDProductKey): @TOUCH_KEYBOARD_PRODUCT,
        @(kIOHIDSerialNumberKey): @(getuid()).stringValue,
        @(kIOHIDTransportKey): @"Virtual",
        @(kIOHIDBuiltInKey): @YES,
    };
    IOHIDUserDeviceRef device = IOHIDUserDeviceCreateWithProperties(kCFAllocatorDefault,
        (__bridge CFDictionaryRef)properties, IOHIDUserDeviceOptionsCreateOnActivate);
    if (!device) return NO;
    IOHIDUserDeviceSetDispatchQueue(device, dispatch_get_main_queue());
    IOHIDUserDeviceSetCancelHandler(device, ^{ CFRelease(device); });
    IOHIDUserDeviceActivate(device);
    _device = device;
    self.hidConnected = YES;
    if (![self clearAllKeys]) return NO;

#if OPD_HID_DEVICE
    if (!_coverPort) {
        _coverPort = IONotificationPortCreate(kIOMainPortDefault);
        if (_coverPort) {
            IONotificationPortSetDispatchQueue(_coverPort, dispatch_get_main_queue());
            if (IOServiceAddMatchingNotification(_coverPort, kIOFirstMatchNotification,
                    IOServiceNameMatching(SM8750_KEYBOARD_SERVICE), onCoverMatched, (__bridge void *)self,
                    &_coverMatches) == KERN_SUCCESS) [self coverMatched:_coverMatches];
        }
    }

    if (!_extKbdMgr) {
        _extKbdMgr = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
        if (_extKbdMgr) {
            NSDictionary *match = @{
                @(kIOHIDDeviceUsagePageKey): @(0x01),
                @(kIOHIDDeviceUsageKey): @(0x06),
            };
            IOHIDManagerSetDeviceMatching(_extKbdMgr, (__bridge CFDictionaryRef)match);
            IOHIDManagerRegisterDeviceMatchingCallback(_extKbdMgr, onExtMatched, (__bridge void *)self);
            IOHIDManagerRegisterDeviceRemovalCallback(_extKbdMgr, onExtRemoved, (__bridge void *)self);
            IOHIDManagerScheduleWithRunLoop(_extKbdMgr, CFRunLoopGetMain(), kCFRunLoopCommonModes);
            IOHIDManagerOpen(_extKbdMgr, kIOHIDOptionsTypeNone);
            NSSet *devices = CFBridgingRelease(IOHIDManagerCopyDevices(_extKbdMgr));
            for (id entry in devices) [self addExtKbd:(__bridge IOHIDDeviceRef)entry];
        }
    }

    [self refreshExternalKeyboardState];
#endif
    return YES;
}

#if OPD_HID_DEVICE
- (void)coverMatched:(io_iterator_t)iterator {
    for (io_service_t service; (service = IOIteratorNext(iterator));) {
        if (_cover) {
            IOObjectRelease(service);
            continue;
        }
        _cover = service;
        IOServiceAddInterestNotification(_coverPort, service, kIOGeneralInterest,
            onCoverChanged, (__bridge void *)self, &_coverInterest);
    }
    [self coverChanged:kIOMessageServicePropertyChange];
}

- (void)coverChanged:(natural_t)type {
    if (type == kIOMessageServiceIsTerminated) {
        if (_coverInterest) IOObjectRelease(_coverInterest);
        if (_cover) IOObjectRelease(_cover);
        _coverInterest = _cover = 0;
    } else if (type != kIOMessageServicePropertyChange) {
        return;
    }
    CFTypeRef value = _cover ? IORegistryEntryCreateCFProperty(_cover,
        CFSTR("erhai-keyboard-in-use"), kCFAllocatorDefault, 0) : NULL;
    _coverAttached = value && CFGetTypeID(value) == CFBooleanGetTypeID() && CFBooleanGetValue(value);
    if (value) CFRelease(value);
    [self refreshExternalKeyboardState];
}

- (void)addExtKbd:(IOHIDDeviceRef)dev {
    if (!isExternalKeyboard(dev)) return;
    [_extKbds addObject:[NSValue valueWithPointer:dev]];
    [self refreshExternalKeyboardState];
}

- (void)removeExtKbd:(IOHIDDeviceRef)dev {
    [_extKbds removeObject:[NSValue valueWithPointer:dev]];
    [self refreshExternalKeyboardState];
}
#endif
#endif

- (void)refreshExternalKeyboardState {
    BOOL has = _coverAttached || (_extKbds.count > 0);
    if (has != self.hasExternalHardwareKeyboard) {
        self.hasExternalHardwareKeyboard = has;
        if (self.onExternalKeyboardChanged) self.onExternalKeyboardChanged(has);
    }
}

- (void)stop {
    if (_hidConnected) [self clearAllKeys];
    _hidConnected = NO;
    ++_consumerGeneration;
    _consumerDown = NO;
#if OPD_HID_DEVICE
    if (_device) IOHIDUserDeviceCancel(_device);
    _device = NULL;
#if OPD_HID_DEVICE
    closeManager(_extKbdMgr);
    _extKbdMgr = NULL;
    if (_coverInterest) IOObjectRelease(_coverInterest);
    if (_cover) IOObjectRelease(_cover);
    if (_coverMatches) IOObjectRelease(_coverMatches);
    if (_coverPort) IONotificationPortDestroy(_coverPort);
    _coverInterest = _cover = _coverMatches = 0;
    _coverPort = NULL;
#endif
#endif
    [_extKbds removeAllObjects];
    _coverAttached = NO;
    _hasExternalHardwareKeyboard = NO;
}

- (BOOL)sendReport:(const uint8_t *)bytes length:(CFIndex)length {
    if (!_hidConnected) return NO;
#if !OPD_HID_DEVICE
    if (_reportHandler([NSData dataWithBytes:bytes length:length])) return YES;
#else
    IOReturn result = IOHIDUserDeviceHandleReportWithTimeStamp(_device, mach_absolute_time(), bytes, length);
    if (result == kIOReturnSuccess) return YES;
    IOHIDUserDeviceCancel(_device);
    _device = NULL;
#endif
    _hidConnected = NO;
    // Avoid resetting the Swift key state while it is processing a contact.
    if (self.onDeviceFailure) dispatch_async(dispatch_get_main_queue(), self.onDeviceFailure);
    return NO;
}

- (BOOL)sendKeyStateMods:(uint8_t)mods keys:(const uint8_t *)keys count:(uint32_t)count {
    uint8_t slots[6] = {0}, report[ERHAI_KEYBOARD_SIZE];
    if (count > sizeof slots || (count && !keys)) return NO;
    if (count) memcpy(slots, keys, count);
    if ((mods || memcmp(slots, (uint8_t[6]){0}, sizeof slots)) && (!_mayType || !_mayType())) return NO;
    erhai_keyboard_report(mods, slots, report);
    return [self sendReport:report length:sizeof report];
}

- (BOOL)sendConsumer:(uint16_t)usage {
    uint8_t report[ERHAI_CONSUMER_SIZE];
    erhai_consumer_report(usage, report);
    _consumerDown = usage != 0;
    return [self sendReport:report length:sizeof report];
}

- (BOOL)sendConsumerTap:(uint16_t)usage {
    if (!_mayType || !_mayType()) return NO;
    if (!usage || usage > 0x3ff || !_hidConnected) return NO;
    if (_consumerDown && ![self sendConsumer:0]) return NO;
    if (![self sendConsumer:usage]) return NO;
    const NSUInteger generation = ++_consumerGeneration;
    __weak typeof(self) weakSelf = self;
    // Keep the original #373 consumer tap width. A cancelled tap must not
    // release the next one after a hide, sleep or device recreation.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 28 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (s && generation == s->_consumerGeneration) [s sendConsumer:0];
    });
    return YES;
}

- (BOOL)clearAllKeys {
    ++_consumerGeneration;
    BOOL ok = [self sendKeyStateMods:0 keys:NULL count:0];
    if (_consumerDown) ok = [self sendConsumer:0] && ok;
    return ok;
}
@end
