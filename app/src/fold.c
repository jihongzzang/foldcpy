#include "fold.h"

#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "util/log.h"

#define SC_FOLD_MAX_PRESETS 64

// Built-in presets, most recent first.
//
// Each screen is {width, height, density}: the size in the natural orientation
// ("adb shell wm size") and the system density ("adb shell wm density"), not
// the panel ppi.
//
// A preset is marked as verified only if the density of both screens is backed
// by a real device reading, an official developer document or the Chrome
// DevTools device list. Otherwise the unbacked values are estimates: check
// them on a real device and override them in presets.conf.
static const struct sc_fold_preset builtin_presets[] = {
    {
        .id = "fold8-ultra",
        .label = "Galaxy Z Fold8 Ultra",
        // Sizes from spec sheets. Both densities and the natural orientation
        // of the main screen are estimates (one unconfirmed report gives 480
        // for the cover screen).
        .main = {2256, 2504, 420},
        .cover = {1080, 2520, 420},
        .verified = false,
    },
    {
        .id = "fold8",
        .label = "Galaxy Z Fold8",
        // Main screen as reported from a real device (SM-F971N) by a third
        // party, not checked by us: 933x704 dp at 420,
        // landscape natural orientation. Cover density is an estimate.
        .main = {2448, 1848, 420},
        .cover = {1248, 1972, 420},
        .verified = false,
    },
    {
        .id = "fold7",
        .label = "Galaxy Z Fold7",
        // Main screen as reported from a real device (SM-F966U) by a third
        // party, not checked by us: 750x832 dp at 420.
        // Cover density is an estimate.
        .main = {1968, 2184, 420},
        .cover = {1080, 2520, 420},
        .verified = false,
    },
    {
        .id = "fold6",
        .label = "Galaxy Z Fold6",
        // Densities are estimates: the Chrome DevTools entry (412x968 and
        // 744x860 at 2.625) does not match the panel sizes.
        .main = {1856, 2160, 420},
        .cover = {968, 2376, 420},
        .verified = false,
    },
    {
        .id = "fold5",
        .label = "Galaxy Z Fold5",
        // Chrome DevTools: 690x829 and 344x882 CSS px at 2.625 (420 dpi)
        .main = {1812, 2176, 420},
        .cover = {904, 2316, 420},
        .verified = true,
    },
    {
        .id = "fold4",
        .label = "Galaxy Z Fold4",
        // Same panels as the Fold5, but no density source of its own
        .main = {1812, 2176, 420},
        .cover = {904, 2316, 420},
        .verified = false,
    },
    {
        .id = "fold3",
        .label = "Galaxy Z Fold3",
        // Main: default smallest width reported as 673 dp (420 dpi). Cover
        // density is an estimate (832 px at 420 would be 317 dp).
        .main = {1768, 2208, 420},
        .cover = {832, 2268, 420},
        .verified = false,
    },
    {
        .id = "fold2",
        .label = "Galaxy Z Fold2",
        // As listed by Samsung Developers (Galaxy Z testing page). The cover
        // panel is 816x2260, but Samsung lists the cover screen as 960x2658
        // at 480 (320x886 dp), so that is what apps are laid out for.
        .main = {1768, 2208, 480},
        .cover = {960, 2658, 480},
        .verified = true,
    },
    {
        .id = "fold1",
        .label = "Galaxy Fold",
        // Main: 420 (585 dp) from Samsung's pre-release developer spec; Chrome
        // DevTools says 480. Cover: 720x1680 panel, density estimated from the
        // 320 dp width of the same spec; Chrome DevTools says 280 dp.
        .main = {1536, 2152, 420},
        .cover = {720, 1680, 360},
        .verified = false,
    },
};

static struct sc_fold_preset presets[SC_FOLD_MAX_PRESETS];
static size_t presets_count;
static bool presets_initialized;

static void
ensure_initialized(void) {
    if (presets_initialized) {
        return;
    }
    presets_count = ARRAY_LEN(builtin_presets);
    assert(presets_count <= SC_FOLD_MAX_PRESETS);
    memcpy(presets, builtin_presets, sizeof(builtin_presets));
    presets_initialized = true;
}

size_t
sc_fold_presets_count(void) {
    ensure_initialized();
    return presets_count;
}

const struct sc_fold_preset *
sc_fold_presets_get(size_t index) {
    ensure_initialized();
    assert(index < presets_count);
    return &presets[index];
}

int
sc_fold_presets_find(const char *id) {
    ensure_initialized();
    for (size_t i = 0; i < presets_count; ++i) {
        if (!strcmp(presets[i].id, id)) {
            return (int) i;
        }
    }
    return -1;
}

// Trim in place, return the trimmed string
static char *
trim(char *s) {
    while (*s == ' ' || *s == '\t') {
        ++s;
    }
    size_t len = strlen(s);
    while (len && (s[len - 1] == ' ' || s[len - 1] == '\t'
                || s[len - 1] == '\n' || s[len - 1] == '\r')) {
        s[--len] = '\0';
    }
    return s;
}

static bool
parse_screen(const char *s, struct sc_fold_screen *out) {
    unsigned w, h, dpi;
    char extra;
    if (sscanf(s, "%ux%u/%u%c", &w, &h, &dpi, &extra) != 3) {
        return false;
    }
    if (!w || !h || !dpi || w > 0xFFFF || h > 0xFFFF || dpi > 0xFFFF) {
        return false;
    }
    out->width = w;
    out->height = h;
    out->dpi = dpi;
    return true;
}

static bool
parse_line(char *line, struct sc_fold_preset *out) {
    char *fields[4];
    char *p = line;
    for (unsigned i = 0; i < 4; ++i) {
        fields[i] = p;
        char *sep = strchr(p, '|');
        if (i < 3) {
            if (!sep) {
                return false;
            }
            *sep = '\0';
            p = sep + 1;
        } else if (sep) {
            return false; // too many fields
        }
        fields[i] = trim(fields[i]);
    }

    size_t id_len = strlen(fields[0]);
    size_t label_len = strlen(fields[1]);
    if (!id_len || id_len >= sizeof(out->id)
            || !label_len || label_len >= sizeof(out->label)) {
        return false;
    }
    if (strchr(fields[0], ' ')) {
        return false;
    }

    memcpy(out->id, fields[0], id_len + 1);
    memcpy(out->label, fields[1], label_len + 1);
    out->verified = true; // values provided by the user

    return parse_screen(fields[2], &out->main)
        && parse_screen(fields[3], &out->cover);
}

bool
sc_fold_presets_load_file(const char *path) {
    ensure_initialized();

    FILE *f = fopen(path, "r");
    if (!f) {
        LOGE("Could not open fold presets file: %s", path);
        return false;
    }

    bool ok = true;
    char line[256];
    unsigned lineno = 0;
    while (fgets(line, sizeof(line), f)) {
        ++lineno;
        char *s = trim(line);
        if (!*s || *s == '#') {
            continue;
        }

        struct sc_fold_preset preset;
        if (!parse_line(s, &preset)) {
            LOGE("%s:%u: invalid fold preset (expected: "
                 "id | label | WxH/dpi | WxH/dpi)", path, lineno);
            ok = false;
            break;
        }

        int index = sc_fold_presets_find(preset.id);
        if (index != -1) {
            presets[index] = preset;
        } else if (presets_count < SC_FOLD_MAX_PRESETS) {
            presets[presets_count++] = preset;
        } else {
            LOGE("%s:%u: too many fold presets", path, lineno);
            ok = false;
            break;
        }
    }

    fclose(f);
    return ok;
}

void
sc_fold_presets_load_user_file(void) {
    const char *env = getenv("FOLDCPY_PRESETS");
    if (env && *env) {
        sc_fold_presets_load_file(env);
        return;
    }

    const char *home = getenv("HOME");
    if (!home) {
        return;
    }

    char path[1024];
    int r = snprintf(path, sizeof(path), "%s/.config/foldcpy/presets.conf",
                     home);
    if (r < 0 || (size_t) r >= sizeof(path)) {
        return;
    }

    FILE *f = fopen(path, "r");
    if (!f) {
        // The user file is optional
        return;
    }
    fclose(f);

    sc_fold_presets_load_file(path);
}

void
sc_fold_presets_print(void) {
    ensure_initialized();
    printf("%-12s  %-22s  %-14s  %-14s  %s\n", "ID", "DEVICE", "MAIN",
           "COVER", "DENSITY");
    for (size_t i = 0; i < presets_count; ++i) {
        const struct sc_fold_preset *p = &presets[i];
        char main[24];
        char cover[24];
        snprintf(main, sizeof(main), "%ux%u/%u", p->main.width, p->main.height,
                 p->main.dpi);
        snprintf(cover, sizeof(cover), "%ux%u/%u", p->cover.width,
                 p->cover.height, p->cover.dpi);
        printf("%-12s  %-22s  %-14s  %-14s  %s\n", p->id, p->label, main,
               cover, p->verified ? "verified" : "estimated");
    }
}
