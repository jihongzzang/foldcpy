#include "common.h"

#include <assert.h>
#include <inttypes.h>
#include <stdio.h>
#include <string.h>

#include "cli.h"
#include "fold.h"
#include "options.h"

static void test_flag_version(void) {
    struct scrcpy_cli_args args = {
        .opts = scrcpy_options_default,
        .help = false,
        .version = false,
    };

    char *argv[] = {"scrcpy", "-v"};

    bool ok = scrcpy_parse_args(&args, 2, argv);
    assert(ok);
    assert(!args.help);
    assert(args.version);
}

static void test_flag_help(void) {
    struct scrcpy_cli_args args = {
        .opts = scrcpy_options_default,
        .help = false,
        .version = false,
    };

    char *argv[] = {"scrcpy", "-v"};

    bool ok = scrcpy_parse_args(&args, 2, argv);
    assert(ok);
    assert(!args.help);
    assert(args.version);
}

static void test_options(void) {
    struct scrcpy_cli_args args = {
        .opts = scrcpy_options_default,
        .help = false,
        .version = false,
    };

    char *argv[] = {
        "scrcpy",
        "--always-on-top",
        "--video-bit-rate", "5M",
        "--crop", "100:200:300:400",
        "--fullscreen",
        "--max-fps", "30",
        "--max-size", "1024",
        // "--no-control" is not compatible with "--turn-screen-off"
        // "--no-playback" is not compatible with "--fulscreen"
        "--port", "1234:1236",
        "--push-target", "/sdcard/Movies",
        "--record", "file",
        "--record-format", "mkv",
        "--serial", "0123456789abcdef",
        "--show-touches",
        "--turn-screen-off",
        "--prefer-text",
        "--window-title", "my device",
        "--window-x", "100",
        "--window-y", "-1",
        "--window-width", "600",
        "--window-height", "0",
        "--window-borderless",
    };

    bool ok = scrcpy_parse_args(&args, ARRAY_LEN(argv), argv);
    assert(ok);

    const struct scrcpy_options *opts = &args.opts;
    assert(opts->always_on_top);
    assert(opts->video_bit_rate == 5000000);
    assert(!strcmp(opts->crop, "100:200:300:400"));
    assert(opts->fullscreen);
    assert(!strcmp(opts->max_fps, "30"));
    assert(opts->max_size == 1024);
    assert(opts->port_range.first == 1234);
    assert(opts->port_range.last == 1236);
    assert(!strcmp(opts->push_target, "/sdcard/Movies"));
    assert(!strcmp(opts->record_filename, "file"));
    assert(opts->record_format == SC_RECORD_FORMAT_MKV);
    assert(!strcmp(opts->serial, "0123456789abcdef"));
    assert(opts->show_touches);
    assert(opts->turn_screen_off);
    assert(opts->key_inject_mode == SC_KEY_INJECT_MODE_TEXT);
    assert(!strcmp(opts->window_title, "my device"));
    assert(opts->window_x == 100);
    assert(opts->window_y == -1);
    assert(opts->window_width == 600);
    assert(opts->window_height == 0);
    assert(opts->window_borderless);
}

static void test_options2(void) {
    struct scrcpy_cli_args args = {
        .opts = scrcpy_options_default,
        .help = false,
        .version = false,
    };

    char *argv[] = {
        "scrcpy",
        "--no-control",
        "--no-playback",
        "--record", "file.mp4", // cannot enable --no-playback without recording
    };

    bool ok = scrcpy_parse_args(&args, ARRAY_LEN(argv), argv);
    assert(ok);

    const struct scrcpy_options *opts = &args.opts;
    assert(!opts->control);
    assert(!opts->video_playback);
    assert(!opts->audio_playback);
    assert(!strcmp(opts->record_filename, "file.mp4"));
    assert(opts->record_format == SC_RECORD_FORMAT_MP4);
}

// foldcpy
static bool parse_fold_args(int argc, char *argv[],
                            struct scrcpy_options *out) {
    struct scrcpy_cli_args args = {
        .opts = scrcpy_options_default,
        .help = false,
        .version = false,
    };
    bool ok = scrcpy_parse_args(&args, argc, argv);
    *out = args.opts;
    return ok;
}

static void fold_screen_string(const char *id, bool cover, char *buf,
                               size_t len) {
    int index = sc_fold_presets_find(id);
    assert(index != -1);
    const struct sc_fold_screen *fs =
        sc_fold_preset_screen(sc_fold_presets_get(index), cover);
    snprintf(buf, len, "%" PRIu16 "x%" PRIu16 "/%" PRIu16,
             fs->width, fs->height, fs->dpi);
}

static void test_fold_virtual(void) {
    char *argv[] = {"scrcpy", "--fold=fold8"};
    struct scrcpy_options opts;
    bool ok = parse_fold_args(ARRAY_LEN(argv), argv, &opts);
    assert(ok);

    char expected[32];
    fold_screen_string("fold8", false, expected, sizeof(expected));
    assert(opts.new_display);
    assert(!strcmp(opts.new_display, expected));
    assert(!opts.fold_physical);
}

static void test_fold_physical(void) {
    char *argv[] = {"scrcpy", "--fold=fold8", "--fold-cover",
                    "--fold-physical", "--fold-control"};
    struct scrcpy_options opts;
    bool ok = parse_fold_args(ARRAY_LEN(argv), argv, &opts);
    assert(ok);

    char expected[32];
    fold_screen_string("fold8", true, expected, sizeof(expected));
    // The main display is mirrored, no virtual display is created
    assert(!opts.new_display);
    assert(opts.display_id == 0);
    assert(opts.fold_physical);
    assert(!strcmp(opts.fold_physical, expected));
    assert(opts.fold_control);
    assert(opts.fold_cover);
}

static void test_fold_physical_invalid(void) {
    struct scrcpy_options opts;

    char *argv1[] = {"scrcpy", "--fold-physical"};
    assert(!parse_fold_args(ARRAY_LEN(argv1), argv1, &opts));

    char *argv2[] = {"scrcpy", "--fold", "--fold-physical", "--no-cleanup"};
    assert(!parse_fold_args(ARRAY_LEN(argv2), argv2, &opts));

    char *argv3[] = {"scrcpy", "--fold", "--fold-physical", "--display-id=1"};
    assert(!parse_fold_args(ARRAY_LEN(argv3), argv3, &opts));
}

static void test_fold_embed(void) {
    struct scrcpy_options opts;

    char *argv1[] = {"scrcpy", "--fold=fold8", "--fold-control",
                     "--fold-embed=/tmp/frames"};
    assert(parse_fold_args(ARRAY_LEN(argv1), argv1, &opts));
    assert(opts.fold_embed);
    assert(!strcmp(opts.fold_embed, "/tmp/frames"));
    assert(opts.new_display);
    assert(!opts.fold_physical);

    // Also with the real-screen mode
    char *argv2[] = {"scrcpy", "--fold", "--fold-physical",
                     "--fold-embed=/tmp/frames"};
    assert(parse_fold_args(ARRAY_LEN(argv2), argv2, &opts));
    assert(opts.fold_embed);
    assert(opts.fold_physical);

    // Not set by default
    char *argv3[] = {"scrcpy", "--fold"};
    assert(parse_fold_args(ARRAY_LEN(argv3), argv3, &opts));
    assert(!opts.fold_embed);
}

static void test_fold_embed_invalid(void) {
    struct scrcpy_options opts;

    char *argv1[] = {"scrcpy", "--fold-embed=/tmp/frames"};
    assert(!parse_fold_args(ARRAY_LEN(argv1), argv1, &opts));

    char *argv2[] = {"scrcpy", "--fold", "--fold-embed="};
    assert(!parse_fold_args(ARRAY_LEN(argv2), argv2, &opts));

    char *argv3[] = {"scrcpy", "--fold", "--fold-embed=/tmp/frames",
                     "--no-window"};
    assert(!parse_fold_args(ARRAY_LEN(argv3), argv3, &opts));

    char *argv4[] = {"scrcpy", "--fold", "--fold-embed=/tmp/frames",
                     "--no-video-playback"};
    assert(!parse_fold_args(ARRAY_LEN(argv4), argv4, &opts));
}

static void test_parse_shortcut_mods(void) {
    uint8_t mods;
    bool ok;

    ok = sc_parse_shortcut_mods("lctrl", &mods);
    assert(ok);
    assert(mods == SC_SHORTCUT_MOD_LCTRL);

    ok = sc_parse_shortcut_mods("rctrl,lalt", &mods);
    assert(ok);
    assert(mods == (SC_SHORTCUT_MOD_RCTRL | SC_SHORTCUT_MOD_LALT));

    ok = sc_parse_shortcut_mods("lsuper,rsuper,lctrl", &mods);
    assert(ok);
    assert(mods == (SC_SHORTCUT_MOD_LSUPER
                  | SC_SHORTCUT_MOD_RSUPER
                  | SC_SHORTCUT_MOD_LCTRL));

    ok = sc_parse_shortcut_mods("", &mods);
    assert(!ok);

    ok = sc_parse_shortcut_mods("lctrl+", &mods);
    assert(!ok);

    ok = sc_parse_shortcut_mods("lctrl,", &mods);
    assert(!ok);
}

int main(int argc, char *argv[]) {
    (void) argc;
    (void) argv;

    test_flag_version();
    test_flag_help();
    test_options();
    test_options2();
    test_parse_shortcut_mods();
    test_fold_virtual();
    test_fold_physical();
    test_fold_physical_invalid();
    test_fold_embed();
    test_fold_embed_invalid();
    return 0;
}
