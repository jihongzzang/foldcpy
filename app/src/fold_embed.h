#ifndef SC_FOLD_EMBED_H
#define SC_FOLD_EMBED_H

#include "common.h"

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <libavutil/frame.h>

#include "frame_buffer.h"
#include "trait/frame_sink.h"
#include "util/thread.h"

// foldcpy: write every decoded frame as BGRA into a memory-mapped file, so
// that another process (the Foldcpy app) can display it in its own window
// (--fold-embed). The file format is documented in fold_control.h.

struct SwsContext;

struct sc_fold_embed {
    struct sc_frame_sink frame_sink; // frame sink trait

    char *path;
    int fd;
    uint8_t *map;
    size_t map_size;
    uint64_t seq; // last value written to the header

    struct sc_frame_buffer fb;
    sc_thread thread;
    sc_mutex mutex;
    sc_cond cond;
    bool has_frame;
    bool stopped;

    AVFrame *frame;
    AVFrame *sw_frame;
    struct SwsContext *sws;
    // The parameters sws was created for
    struct sc_fold_embed_conv {
        uint32_t width;
        uint32_t height;
        int format; // enum AVPixelFormat
        int colorspace; // SWS_CS_*
        bool full_range;
    } conv;
};

// Create (or truncate) the file, with an empty header (seq == 0)
bool
sc_fold_embed_init(struct sc_fold_embed *fe, const char *path);

// Unmap and delete the file
void
sc_fold_embed_destroy(struct sc_fold_embed *fe);

#endif
