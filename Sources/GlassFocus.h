// SPDX-License-Identifier: BSD-2-Clause-Patent
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
typedef NS_ENUM(NSInteger, GlassFocus) { GlassFocusChanging, GlassFocusField, GlassFocusEmpty };
void GlassObserve(void (^changed)(GlassFocus, NSRect));
void GlassForget(void);
BOOL GlassCanTerminate(void);
BOOL GlassServe(BOOL (^allowed)(void));
NS_ASSUME_NONNULL_END
