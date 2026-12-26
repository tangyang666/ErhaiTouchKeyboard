// SPDX-License-Identifier: BSD-2-Clause-Patent
#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

// drivers/board/erhai/touch/{TouchScreenHid.h:12-34,TouchNative.h:125-165}.
// Use contact-count transitions only. The application never forwards or
// records a drag path. Coordinates are in the unrotated panel space.
enum { ErhaiScreenVendor = 0x1af4, ErhaiScreenProduct = 0x5453,
       ErhaiScreenSlots = 8, ErhaiSlotSize = 6, ErhaiScreenReportID = 1 };
typedef struct {
    bool touching;
    double x, y;
} ErhaiTouchEdges;

static inline bool erhai_touch_edge(ErhaiTouchEdges *state, const uint8_t *bytes, size_t length) {
    if (!bytes || length != 1 + ErhaiScreenSlots * ErhaiSlotSize || bytes[0] != ErhaiScreenReportID) return false;
    bool touching = false;
    for (int slot = 0; slot < ErhaiScreenSlots; ++slot) {
        const uint8_t *p = bytes + 1 + slot * ErhaiSlotSize;
        if ((p[0] & 0x0d) != 0x05 || p[1] != slot + 1) continue; // Tip + Valid, no Untouch
        unsigned x = p[2] | (p[3] << 8), y = p[4] | (p[5] << 8);
        if (x > 32767 || y > 32767) return false;
        state->x = x / 32767.0;
        state->y = y / 32767.0;
        touching = true;
        break;
    }
    if (touching == state->touching) return false;
    state->touching = touching;
    return true;
}
