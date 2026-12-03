#ifndef SC_FOLD_H
#define SC_FOLD_H

#include "common.h"

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// foldcpy: Galaxy Z Fold presets
//
// A preset describes the two screens of a foldable device. The sizes are given
// in the natural orientation of each screen (as reported by "wm size").

struct sc_fold_screen {
    uint16_t width;
    uint16_t height;
    uint16_t dpi;
};

struct sc_fold_preset {
    char id[24];
    char label[48];
    struct sc_fold_screen main; // unfolded
    struct sc_fold_screen cover; // folded
    // false if some values (typically the density) are estimated
    bool verified;
};

#define SC_FOLD_DEFAULT_ID "fold8"

size_t
sc_fold_presets_count(void);

const struct sc_fold_preset *
sc_fold_presets_get(size_t index);

// Return the index of the preset, or -1 if not found
int
sc_fold_presets_find(const char *id);

// Add or override presets from a file (one preset per line):
//
//     id | label | <main w>x<h>/<dpi> | <cover w>x<h>/<dpi>
//
// Empty lines and lines starting with '#' are ignored.
bool
sc_fold_presets_load_file(const char *path);

// Load $FOLDCPY_PRESETS or ~/.config/foldcpy/presets.conf if it exists
void
sc_fold_presets_load_user_file(void);

// Write the list of presets to stdout
void
sc_fold_presets_print(void);

// Convert a size in pixels to dp, with the same rounding as Android uses for
// Configuration.screenWidthDp/screenHeightDp (WindowManager computes
// (int) (px / density + 0.5f), where density = dpi / 160 as a float).
//
// For example, 2448px at 420dpi is 932.57dp, reported as w933dp.
static inline unsigned
sc_fold_px_to_dp(uint16_t px, uint16_t dpi) {
    float density = dpi * (1.0f / 160);
    return (unsigned) (px / density + 0.5f);
}

static inline const struct sc_fold_screen *
sc_fold_preset_screen(const struct sc_fold_preset *preset, bool cover) {
    return cover ? &preset->cover : &preset->main;
}

#endif
