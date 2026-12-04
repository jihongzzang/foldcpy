#include "fold_control.h"

#include <math.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <SDL3/SDL.h>

#include "android/input.h"
#include "android/keycodes.h"
#include "control_msg.h"
#include "controller.h"
#include "device_msg.h"
#include "events.h"
#include "fold.h"
#include "screen.h"
#include "util/log.h"
#include "util/str.h"
#include "util/thread.h"

// Limits for a custom screen (to reject clearly absurd values)
#define SC_FOLD_SIZE_MIN 100
#define SC_FOLD_SIZE_MAX 8000
#define SC_FOLD_DPI_MIN 72
#define SC_FOLD_DPI_MAX 1000

static atomic_bool control_started;

// Whether the primary pointer of the "touch" command is down (only accessed
// from the main thread)
static bool touch_down;

struct sc_fold_command {
    struct sc_screen *screen;
    char text[1024];
};

static void
push_quit(void) {
    SDL_Event event = {
        .type = SDL_EVENT_QUIT,
    };
    SDL_PushEvent(&event);
}

static inline bool
is_space(char c) {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r';
}

static bool
push_msg(struct sc_screen *screen, struct sc_control_msg *msg,
         const char *name) {
    if (!sc_controller_push_msg(screen->controller, msg)) {
        LOGW("Could not request '%s'", name);
        return false;
    }
    return true;
}

// Check that input can be injected, and get the current video size (the
// coordinates of the input commands are relative to it)
static bool
get_input_frame_size(struct sc_screen *screen, struct sc_size *size) {
    if (!screen->controller) {
        LOGW("Cannot inject input: control is disabled");
        return false;
    }
    if (!screen->frame_size.width || !screen->frame_size.height) {
        LOGW("Cannot inject input: no video frame yet");
        return false;
    }
    *size = screen->frame_size;
    return true;
}

// Parse a coordinate (a finite number), rounded to the nearest pixel
static bool
parse_coord(const char *s, int64_t *out) {
    char *end;
    double v = strtod(s, &end);
    if (end == s || *end || !isfinite(v) || v < -1e9 || v > 1e9) {
        return false;
    }
    *out = (int64_t) lround(v);
    return true;
}

static inline bool
is_in_frame(int64_t x, int64_t y, struct sc_size size) {
    return x >= 0 && y >= 0 && x < size.width && y < size.height;
}

static inline int32_t
clamp_coord(int64_t v, uint16_t len) {
    return v < 0 ? 0 : v >= len ? len - 1 : (int32_t) v;
}

// Split "a b c..." into at most max words (modifies the string)
static int
split_words(char *s, char *words[], int max) {
    int n = 0;
    char *saveptr;
    for (char *w = strtok_r(s, " \t", &saveptr); w;
            w = strtok_r(NULL, " \t", &saveptr)) {
        if (n == max) {
            return max + 1; // too many words
        }
        words[n++] = w;
    }
    return n;
}

// touch <down|move|up> <x> <y>
static void
command_touch(struct sc_screen *screen, char *args) {
    char *w[3];
    int64_t x, y;
    if (split_words(args, w, 3) != 3 || !parse_coord(w[1], &x)
            || !parse_coord(w[2], &y)) {
        LOGW("Invalid command (expected touch <down|move|up> <x> <y>)");
        return;
    }

    enum android_motionevent_action action;
    if (!strcmp(w[0], "down")) {
        action = AMOTION_EVENT_ACTION_DOWN;
    } else if (!strcmp(w[0], "move")) {
        action = AMOTION_EVENT_ACTION_MOVE;
    } else if (!strcmp(w[0], "up")) {
        action = AMOTION_EVENT_ACTION_UP;
    } else {
        LOGW("Invalid touch action (expected down, move or up): %s", w[0]);
        return;
    }

    struct sc_size size;
    if (!get_input_frame_size(screen, &size)) {
        return;
    }

    if (action == AMOTION_EVENT_ACTION_DOWN) {
        if (!is_in_frame(x, y, size)) {
            LOGW("Touch out of the frame (%" PRIu16 "x%" PRIu16 "): %"
                 PRIi64 ",%" PRIi64, size.width, size.height, x, y);
            return;
        }
    } else {
        if (!touch_down) {
            // No pointer to move or release
            LOGW("Touch %s without touch down, ignored", w[0]);
            return;
        }
        // A drag may continue outside the frame: clamp
    }

    bool down = action != AMOTION_EVENT_ACTION_UP;
    struct sc_control_msg msg = {
        .type = SC_CONTROL_MSG_TYPE_INJECT_TOUCH_EVENT,
        .inject_touch_event = {
            .action = action,
            // Like a left click (injected as a finger by the server)
            .pointer_id = SC_POINTER_ID_MOUSE,
            .position = {
                .screen_size = size,
                .point = {
                    .x = clamp_coord(x, size.width),
                    .y = clamp_coord(y, size.height),
                },
            },
            .pressure = down ? 1.f : 0.f,
            .action_button = action == AMOTION_EVENT_ACTION_MOVE
                           ? 0 : AMOTION_EVENT_BUTTON_PRIMARY,
            .buttons = down ? AMOTION_EVENT_BUTTON_PRIMARY : 0,
        },
    };
    if (push_msg(screen, &msg, "inject touch")) {
        touch_down = down;
    }
}

// scroll <x> <y> <hscroll> <vscroll>
static void
command_scroll(struct sc_screen *screen, char *args) {
    char *w[4];
    int64_t x, y;
    char *end_h, *end_v;
    float hscroll = 0, vscroll = 0;
    bool ok = split_words(args, w, 4) == 4 && parse_coord(w[0], &x)
           && parse_coord(w[1], &y);
    if (ok) {
        hscroll = strtof(w[2], &end_h);
        vscroll = strtof(w[3], &end_v);
        ok = end_h != w[2] && !*end_h && end_v != w[3] && !*end_v
          && isfinite(hscroll) && isfinite(vscroll);
    }
    if (!ok) {
        LOGW("Invalid command (expected scroll <x> <y> <hscroll> "
             "<vscroll>)");
        return;
    }

    struct sc_size size;
    if (!get_input_frame_size(screen, &size)) {
        return;
    }
    if (!is_in_frame(x, y, size)) {
        LOGW("Scroll out of the frame (%" PRIu16 "x%" PRIu16 "): %" PRIi64
             ",%" PRIi64, size.width, size.height, x, y);
        return;
    }

    struct sc_control_msg msg = {
        .type = SC_CONTROL_MSG_TYPE_INJECT_SCROLL_EVENT,
        .inject_scroll_event = {
            .position = {
                .screen_size = size,
                .point = {.x = (int32_t) x, .y = (int32_t) y},
            },
            .hscroll = hscroll,
            .vscroll = vscroll,
            .buttons = touch_down ? AMOTION_EVENT_BUTTON_PRIMARY : 0,
        },
    };
    push_msg(screen, &msg, "inject scroll");
}

static bool
parse_u32(const char *s, uint32_t *out) {
    if (*s < '0' || *s > '9') {
        return false; // no sign, no whitespace
    }
    char *end;
    unsigned long long v = strtoull(s, &end, 10);
    if (*end || v > UINT32_MAX) {
        return false;
    }
    *out = (uint32_t) v;
    return true;
}

static void
send_keycode(struct sc_screen *screen, enum android_keyevent_action action,
             uint32_t keycode, uint32_t metastate) {
    struct sc_control_msg msg = {
        .type = SC_CONTROL_MSG_TYPE_INJECT_KEYCODE,
        .inject_keycode = {
            .action = action,
            .keycode = keycode,
            .repeat = 0,
            .metastate = metastate,
        },
    };
    push_msg(screen, &msg, "inject keycode");
}

// key <down|up> <keycode> [<metastate>]
static void
command_key(struct sc_screen *screen, char *args) {
    char *w[3];
    int n = split_words(args, w, 3);
    uint32_t keycode, metastate = 0;
    if (n < 2 || n > 3 || (strcmp(w[0], "down") && strcmp(w[0], "up"))
            || !parse_u32(w[1], &keycode)
            || (n == 3 && !parse_u32(w[2], &metastate))) {
        LOGW("Invalid command (expected key <down|up> <keycode> "
             "[<metastate>])");
        return;
    }
    if (!screen->controller) {
        LOGW("Cannot inject input: control is disabled");
        return;
    }

    enum android_keyevent_action action = !strcmp(w[0], "down")
                                        ? AKEY_EVENT_ACTION_DOWN
                                        : AKEY_EVENT_ACTION_UP;
    send_keycode(screen, action, keycode, metastate);
}

// text <utf-8 text>
static void
command_text(struct sc_screen *screen, const char *text) {
    if (!*text) {
        return;
    }
    if (!screen->controller) {
        LOGW("Cannot inject input: control is disabled");
        return;
    }

    // A control message holds a limited number of bytes: split the text (on
    // UTF-8 character boundaries)
    while (*text) {
        size_t len = sc_str_utf8_truncation_index(
                text, SC_CONTROL_MSG_INJECT_TEXT_MAX_LENGTH);
        if (!len) {
            break; // cannot happen with valid UTF-8
        }
        char *part = strndup(text, len);
        if (!part) {
            LOG_OOM();
            return;
        }
        struct sc_control_msg msg = {
            .type = SC_CONTROL_MSG_TYPE_INJECT_TEXT,
            .inject_text = {
                .text = part, // owned by the message
            },
        };
        if (!push_msg(screen, &msg, "inject text")) {
            free(part);
            return;
        }
        text += len;
    }
}

// Like the scrcpy shortcuts (MOD+b and right-click, MOD+h and middle-click)
static void
command_back_or_home(struct sc_screen *screen, bool back) {
    if (!screen->controller) {
        LOGW("Cannot inject input: control is disabled");
        return;
    }

    if (back) {
        // Turn the screen on if it is off, press BACK otherwise
        struct sc_control_msg msg = {
            .type = SC_CONTROL_MSG_TYPE_BACK_OR_SCREEN_ON,
            .back_or_screen_on = {.action = AKEY_EVENT_ACTION_DOWN},
        };
        if (push_msg(screen, &msg, "press back or turn screen on")) {
            msg.back_or_screen_on.action = AKEY_EVENT_ACTION_UP;
            push_msg(screen, &msg, "press back or turn screen on");
        }
    } else {
        send_keycode(screen, AKEY_EVENT_ACTION_DOWN, AKEYCODE_HOME, 0);
        send_keycode(screen, AKEY_EVENT_ACTION_UP, AKEYCODE_HOME, 0);
    }
}

// Executed on the main thread
static void
run_command(void *userdata) {
    struct sc_fold_command *cmd = userdata;
    struct sc_screen *screen = cmd->screen;
    char *text = cmd->text;

    if (!strncmp(text, "text ", 5)) {
        // The text is everything after "text ", including any trailing
        // whitespace
        command_text(screen, text + 5);
        free(cmd);
        return;
    }

    // Trim the end of the other commands
    size_t len = strlen(text);
    while (len && is_space(text[len - 1])) {
        text[--len] = '\0';
    }

    if (!strcmp(text, "fold")) {
        sc_screen_fold_set_cover(screen, true);
    } else if (!strcmp(text, "unfold")) {
        sc_screen_fold_set_cover(screen, false);
    } else if (!strcmp(text, "toggle")) {
        sc_screen_fold_toggle(screen);
    } else if (!strncmp(text, "preset ", 7)) {
        int index = sc_fold_presets_find(text + 7);
        if (index == -1) {
            LOGW("Unknown fold device: %s", text + 7);
        } else {
            sc_screen_fold_set_preset(screen, index);
        }
    } else if (!strncmp(text, "set ", 4)) {
        // set <id> <main|cover>
        char id[24];
        char state[8];
        if (sscanf(text + 4, "%23s %7s", id, state) != 2
                || (strcmp(state, "main") && strcmp(state, "cover"))) {
            LOGW("Invalid command (expected set <id> <main|cover>): %s", text);
        } else {
            int index = sc_fold_presets_find(id);
            if (index == -1) {
                LOGW("Unknown fold device: %s", id);
            } else {
                sc_screen_fold_set(screen, index, !strcmp(state, "cover"));
            }
        }
    } else if (!strncmp(text, "size ", 5)) {
        unsigned w, h, dpi;
        char extra;
        if (sscanf(text + 5, "%ux%u/%u%c", &w, &h, &dpi, &extra) != 3) {
            LOGW("Invalid size (expected <w>x<h>/<dpi>): %s", text + 5);
        } else if (w < SC_FOLD_SIZE_MIN || w > SC_FOLD_SIZE_MAX
                || h < SC_FOLD_SIZE_MIN || h > SC_FOLD_SIZE_MAX
                || dpi < SC_FOLD_DPI_MIN || dpi > SC_FOLD_DPI_MAX) {
            LOGW("Size out of range (expected width and height in [%d, %d] "
                 "and dpi in [%d, %d]): %s", SC_FOLD_SIZE_MIN,
                 SC_FOLD_SIZE_MAX, SC_FOLD_DPI_MIN, SC_FOLD_DPI_MAX, text + 5);
        } else {
            sc_screen_fold_set_custom(screen, w, h, dpi);
        }
    } else if (!strncmp(text, "screenshot ", 11)) {
        const char *path = text + 11;
        bool ok = sc_screen_save_screenshot(screen, path);
        printf("FOLDCPY screenshot %s %s\n", ok ? "ok" : "error", path);
        fflush(stdout);
    } else if (!strncmp(text, "touch ", 6)) {
        command_touch(screen, text + 6);
    } else if (!strncmp(text, "scroll ", 7)) {
        command_scroll(screen, text + 7);
    } else if (!strncmp(text, "key ", 4)) {
        command_key(screen, text + 4);
    } else if (!strcmp(text, "back")) {
        command_back_or_home(screen, true);
    } else if (!strcmp(text, "home")) {
        command_back_or_home(screen, false);
    } else if (!strcmp(text, "quit")) {
        push_quit();
    } else if (*text) {
        LOGW("Unknown fold control command: %s", text);
    }

    free(cmd);
}

static int
run_fold_control(void *data) {
    struct sc_screen *screen = data;

    char buf[1024];
    bool discarding = false; // in the middle of a too long line
    while (fgets(buf, sizeof(buf), stdin)) {
        size_t len = strlen(buf);
        bool complete = len && buf[len - 1] == '\n';
        if (!complete && !feof(stdin)) {
            // The line does not fit in the buffer, discard it entirely
            if (!discarding) {
                LOGW("Fold control command too long, ignored");
                discarding = true;
            }
            continue;
        }
        if (discarding) {
            // This is the end of a too long line
            discarding = false;
            continue;
        }

        // Remove the line terminator ("\n" or "\r\n"). The other trailing
        // whitespace is trimmed by run_command(), except for "text".
        if (len && buf[len - 1] == '\n') {
            buf[--len] = '\0';
        }
        if (len && buf[len - 1] == '\r') {
            buf[--len] = '\0';
        }
        char *line = buf;
        while (is_space(*line)) {
            ++line;
            --len;
        }

        struct sc_fold_command *cmd = malloc(sizeof(*cmd));
        if (!cmd) {
            LOG_OOM();
            break;
        }
        cmd->screen = screen;
        memcpy(cmd->text, line, len + 1);

        bool ok = sc_run_on_main_thread(run_command, cmd, false);
        if (!ok) {
            free(cmd);
            return 0; // the main thread is stopping
        }
    }

    // The controlling process is gone
    push_quit();
    return 0;
}

bool
sc_fold_control_start(struct sc_screen *screen) {
    // The thread blocks on stdin, so it is never joined
    static sc_thread thread;
    atomic_store(&control_started, true);
    bool ok = sc_thread_create(&thread, run_fold_control, "scrcpy-foldctl",
                               screen);
    if (!ok) {
        LOGE("Could not start fold control thread");
        return false;
    }
    return true;
}

void
sc_fold_control_report_start_app(uint8_t status, const char *name) {
    if (!atomic_load(&control_started)) {
        return;
    }

    const char *event;
    switch (status) {
        case SC_START_APP_STARTED:
            event = "app-started";
            break;
        case SC_START_APP_NOT_FOUND:
            event = "app-not-found";
            break;
        default:
            event = "app-failed";
            break;
    }
    printf("FOLDCPY %s %s\n", event, name);
    fflush(stdout);
}
