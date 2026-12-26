// SPDX-License-Identifier: BSD-2-Clause-Patent
#pragma once
#import <Foundation/Foundation.h>
#if ERHAI_SIMULATED
#import "TouchEdges.h"
#endif
#import "OskPolicy.h"

NS_ASSUME_NONNULL_BEGIN
/// All methods and callbacks run on the main thread. Only the tablet build
/// opens HID devices. Every target uses the same report encoder.
@interface OPDTouchBridge : NSObject
@property (nonatomic, readonly) BOOL hidConnected;
@property (nonatomic, readonly) BOOL hasExternalHardwareKeyboard;
@property (nonatomic, copy, nullable) void (^onExternalKeyboardChanged)(BOOL connected);
@property (nonatomic, copy, nullable) void (^onDeviceFailure)(void);
/// Every nonempty report needs a visible, active desktop session.
@property (nonatomic, copy, nullable) BOOL (^mayType)(void);
- (BOOL)start;
- (void)stop;
- (BOOL)sendKeyStateMods:(uint8_t)mods keys:(nullable const uint8_t *)keys count:(uint32_t)count;
- (BOOL)sendConsumerTap:(uint16_t)usage;
- (BOOL)clearAllKeys;
#if ERHAI_SIMULATED
- (instancetype)initWithReportHandler:(BOOL (^)(NSData *report))handler;
#endif
#if ERHAI_SIMULATED
- (void)simulateCover:(BOOL)attached;
- (void)simulateExternalDevice:(uintptr_t)identifier attached:(BOOL)attached;
#endif
@end
NS_ASSUME_NONNULL_END
