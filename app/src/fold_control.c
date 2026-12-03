#include "fold_control.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <SDL3/SDL.h>

#include "events.h"
#include "fold.h"
#include "screen.h"
#include "util/log.h"
#include "util/thread.h"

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

// Executed on the main thread
static void
run_command(void *userdata) {
    struct sc_fold_command *cmd = userdata;
    struct sc_screen *screen = cmd->screen;
    const char *text = cmd->text;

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
        if (sscanf(text + 5, "%ux%u/%u%c", &w, &h, &dpi, &extra) != 3
                || !w || !h || !dpi
                || w > 0xFFFF || h > 0xFFFF || dpi > 0xFFFF) {
            LOGW("Invalid size (expected <w>x<h>/<dpi>): %s", text + 5);
        } else {
            sc_screen_fold_set_custom(screen, w, h, dpi);
        }
    } else if (!strncmp(text, "screenshot ", 11)) {
        const char *path = text + 11;
        bool ok = sc_screen_save_screenshot(screen, path);
        printf("FOLDCPY screenshot %s %s\n", ok ? "ok" : "error", path);
        fflush(stdout);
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

    char line[1024];
    while (fgets(line, sizeof(line), stdin)) {
        size_t len = strlen(line);
        while (len && (line[len - 1] == '\n' || line[len - 1] == '\r'
                    || line[len - 1] == ' ')) {
            line[--len] = '\0';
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
    bool ok = sc_thread_create(&thread, run_fold_control, "scrcpy-foldctl",
                               screen);
    if (!ok) {
        LOGE("Could not start fold control thread");
        return false;
    }
    return true;
}
