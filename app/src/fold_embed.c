#include "fold_embed.h"

#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <libavutil/hwcontext.h>
#include <libavutil/pixdesc.h>
#include <libswscale/swscale.h>

#include "util/binary.h"
#include "util/log.h"

/** Downcast frame_sink to sc_fold_embed */
#define DOWNCAST(SINK) container_of(SINK, struct sc_fold_embed, frame_sink)

// File layout (see fold_control.h)
#define SC_FOLD_EMBED_MAGIC "FCPYFRM1"
#define SC_FOLD_EMBED_VERSION 1
#define SC_FOLD_EMBED_HEADER_SIZE 64
#define SC_FOLD_EMBED_FORMAT_BGRA8 1

#define SC_FOLD_EMBED_OFFSET_VERSION 8
#define SC_FOLD_EMBED_OFFSET_HEADER_SIZE 12
#define SC_FOLD_EMBED_OFFSET_WIDTH 16
#define SC_FOLD_EMBED_OFFSET_HEIGHT 20
#define SC_FOLD_EMBED_OFFSET_STRIDE 24
#define SC_FOLD_EMBED_OFFSET_FORMAT 28
#define SC_FOLD_EMBED_OFFSET_SEQ 32

// Rows are aligned for the SIMD paths of libswscale
#define SC_FOLD_EMBED_STRIDE_ALIGN 64

#if defined(__BYTE_ORDER__) && __BYTE_ORDER__ != __ORDER_LITTLE_ENDIAN__
# error "The seq field is written in the host byte order (little endian)"
#endif

static inline uint64_t *
sc_fold_embed_seq_ptr(struct sc_fold_embed *fe) {
    // The mapping is page-aligned, so this is 8-byte aligned
    return (uint64_t *) (fe->map + SC_FOLD_EMBED_OFFSET_SEQ);
}

// Grow the file (never shrink it) and remap it if necessary
static bool
sc_fold_embed_reserve(struct sc_fold_embed *fe, size_t size) {
    if (size <= fe->map_size) {
        return true;
    }

    if (ftruncate(fe->fd, (off_t) size)) {
        LOGE("Embed: could not resize %s: %s", fe->path, strerror(errno));
        return false;
    }

    void *map = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fe->fd,
                     0);
    if (map == MAP_FAILED) {
        LOGE("Embed: could not map %s: %s", fe->path, strerror(errno));
        return false;
    }

    if (fe->map) {
        munmap(fe->map, fe->map_size);
    }
    fe->map = map;
    fe->map_size = size;
    return true;
}

static inline bool
sc_fold_embed_conv_equals(const struct sc_fold_embed_conv *a,
                          const struct sc_fold_embed_conv *b) {
    return a->width == b->width && a->height == b->height
        && a->format == b->format && a->colorspace == b->colorspace
        && a->full_range == b->full_range;
}

static enum AVPixelFormat
sc_fold_embed_src_format(const AVFrame *frame, bool *full_range) {
    enum AVPixelFormat format = frame->format;
    *full_range = frame->color_range == AVCOL_RANGE_JPEG;
    // Avoid the deprecated "J" formats (libswscale warns about them)
    if (format == AV_PIX_FMT_YUVJ420P) {
        format = AV_PIX_FMT_YUV420P;
        *full_range = true;
    }
    return format;
}

static bool
sc_fold_embed_write_frame(struct sc_fold_embed *fe, const AVFrame *frame) {
    if (frame->hw_frames_ctx) {
        // Download the frame from the hardware decoder
        av_frame_unref(fe->sw_frame);
        int r = av_hwframe_transfer_data(fe->sw_frame, frame, 0);
        if (r < 0) {
            LOGE("Embed: could not download the hardware frame");
            return false;
        }
        av_frame_copy_props(fe->sw_frame, frame);
        frame = fe->sw_frame;
    }

    if (frame->width <= 0 || frame->height <= 0) {
        LOGW("Embed: invalid frame size %dx%d", frame->width, frame->height);
        return true; // not fatal
    }

    uint32_t width = frame->width;
    uint32_t height = frame->height;

    bool full_range;
    enum AVPixelFormat src_format = sc_fold_embed_src_format(frame,
                                                             &full_range);

    // Same conversion as the screenshots (BT.709 or BT.601)
    int cs = frame->colorspace == AVCOL_SPC_BT709 ? SWS_CS_ITU709
                                                  : SWS_CS_DEFAULT;

    struct sc_fold_embed_conv conv = {
        .width = width,
        .height = height,
        .format = src_format,
        .colorspace = cs,
        .full_range = full_range,
    };
    if (!fe->sws || !sc_fold_embed_conv_equals(&conv, &fe->conv)) {
        sws_freeContext(fe->sws);
        fe->sws = sws_getContext(width, height, src_format, width, height,
                                 AV_PIX_FMT_BGRA, SWS_BILINEAR, NULL, NULL,
                                 NULL);
        if (!fe->sws) {
            const char *name = av_get_pix_fmt_name(src_format);
            LOGE("Embed: unsupported pixel format %s", name ? name : "?");
            return false;
        }
        const int *coefs = sws_getCoefficients(cs);
        sws_setColorspaceDetails(fe->sws, coefs, full_range ? 1 : 0, coefs, 1,
                                 0, 1 << 16, 1 << 16);
        fe->conv = conv;
        LOGD("Embed: %" PRIu32 "x%" PRIu32 " %s", width, height,
             av_get_pix_fmt_name(src_format));
    }
    struct SwsContext *sws = fe->sws;

    size_t stride = ((size_t) width * 4 + SC_FOLD_EMBED_STRIDE_ALIGN - 1)
                  & ~(size_t) (SC_FOLD_EMBED_STRIDE_ALIGN - 1);
    size_t needed = SC_FOLD_EMBED_HEADER_SIZE + stride * height;
    // Grow before writing (readers remap when the file is larger than their
    // mapping)
    if (!sc_fold_embed_reserve(fe, needed)) {
        return false;
    }

    uint64_t *seq = sc_fold_embed_seq_ptr(fe);

    // Seqlock: odd while writing
    __atomic_store_n(seq, ++fe->seq, __ATOMIC_RELAXED);
    atomic_thread_fence(memory_order_release);

    uint8_t *header = fe->map;
    sc_write32le(&header[SC_FOLD_EMBED_OFFSET_WIDTH], width);
    sc_write32le(&header[SC_FOLD_EMBED_OFFSET_HEIGHT], height);
    sc_write32le(&header[SC_FOLD_EMBED_OFFSET_STRIDE], stride);
    sc_write32le(&header[SC_FOLD_EMBED_OFFSET_FORMAT],
                 SC_FOLD_EMBED_FORMAT_BGRA8);

    uint8_t *dst[4] = {fe->map + SC_FOLD_EMBED_HEADER_SIZE, NULL, NULL, NULL};
    int dst_stride[4] = {(int) stride, 0, 0, 0};
    int r = sws_scale(sws, (const uint8_t *const *) frame->data,
                      frame->linesize, 0, height, dst, dst_stride);

    // Even again: the frame is complete
    __atomic_store_n(seq, ++fe->seq, __ATOMIC_RELEASE);

    if (r < 0) {
        LOGE("Embed: could not convert the frame");
        return false;
    }

    return true;
}

static int
run_fold_embed(void *data) {
    struct sc_fold_embed *fe = data;

    for (;;) {
        sc_mutex_lock(&fe->mutex);

        while (!fe->stopped && !fe->has_frame) {
            sc_cond_wait(&fe->cond, &fe->mutex);
        }

        if (fe->stopped) {
            sc_mutex_unlock(&fe->mutex);
            break;
        }

        fe->has_frame = false;
        sc_frame_buffer_consume(&fe->fb, fe->frame);
        sc_mutex_unlock(&fe->mutex);

        bool ok = sc_fold_embed_write_frame(fe, fe->frame);
        av_frame_unref(fe->frame);
        if (!ok) {
            // Do not stop the mirroring: the next frame may succeed
            LOGW("Embed: frame not written");
        }
    }

    LOGD("Embed thread ended");
    return 0;
}

static bool
sc_fold_embed_open(struct sc_fold_embed *fe) {
    bool ok = sc_frame_buffer_init(&fe->fb);
    if (!ok) {
        return false;
    }

    ok = sc_mutex_init(&fe->mutex);
    if (!ok) {
        goto error_frame_buffer_destroy;
    }

    ok = sc_cond_init(&fe->cond);
    if (!ok) {
        goto error_mutex_destroy;
    }

    fe->frame = av_frame_alloc();
    if (!fe->frame) {
        LOG_OOM();
        goto error_cond_destroy;
    }

    fe->sw_frame = av_frame_alloc();
    if (!fe->sw_frame) {
        LOG_OOM();
        goto error_frame_free;
    }

    fe->sws = NULL;
    fe->has_frame = false;
    fe->stopped = false;

    ok = sc_thread_create(&fe->thread, run_fold_embed, "scrcpy-embed", fe);
    if (!ok) {
        LOGE("Could not start embed thread");
        goto error_sw_frame_free;
    }

    return true;

error_sw_frame_free:
    av_frame_free(&fe->sw_frame);
error_frame_free:
    av_frame_free(&fe->frame);
error_cond_destroy:
    sc_cond_destroy(&fe->cond);
error_mutex_destroy:
    sc_mutex_destroy(&fe->mutex);
error_frame_buffer_destroy:
    sc_frame_buffer_destroy(&fe->fb);

    return false;
}

static void
sc_fold_embed_close(struct sc_fold_embed *fe) {
    sc_mutex_lock(&fe->mutex);
    fe->stopped = true;
    sc_cond_signal(&fe->cond);
    sc_mutex_unlock(&fe->mutex);

    sc_thread_join(&fe->thread, NULL);

    // Release the (possibly hardware) frames before the decoder is destroyed
    sws_freeContext(fe->sws);
    fe->sws = NULL;
    av_frame_free(&fe->sw_frame);
    av_frame_free(&fe->frame);
    sc_cond_destroy(&fe->cond);
    sc_mutex_destroy(&fe->mutex);
    sc_frame_buffer_destroy(&fe->fb);
}

static enum sc_sink_result
sc_fold_embed_push(struct sc_fold_embed *fe, const AVFrame *frame) {
    sc_mutex_lock(&fe->mutex);

    if (fe->stopped) {
        sc_mutex_unlock(&fe->mutex);
        return SC_SINK_STOPPED;
    }

    // Only the last frame matters: a pending one is replaced
    bool previous_skipped = sc_frame_buffer_has_frame(&fe->fb);
    bool ok = sc_frame_buffer_push(&fe->fb, frame);
    if (!ok) {
        sc_mutex_unlock(&fe->mutex);
        return SC_SINK_KO;
    }

    if (!previous_skipped) {
        fe->has_frame = true;
        sc_cond_signal(&fe->cond);
    }

    sc_mutex_unlock(&fe->mutex);
    return SC_SINK_OK;
}

static bool
sc_fold_embed_frame_sink_open(struct sc_frame_sink *sink,
                              const AVCodecContext *ctx,
                              const struct sc_stream_session *session) {
    (void) ctx;
    (void) session;
    struct sc_fold_embed *fe = DOWNCAST(sink);
    return sc_fold_embed_open(fe);
}

static void
sc_fold_embed_frame_sink_close(struct sc_frame_sink *sink) {
    struct sc_fold_embed *fe = DOWNCAST(sink);
    sc_fold_embed_close(fe);
}

static enum sc_sink_result
sc_fold_embed_frame_sink_push(struct sc_frame_sink *sink,
                              const AVFrame *frame) {
    struct sc_fold_embed *fe = DOWNCAST(sink);
    return sc_fold_embed_push(fe, frame);
}

bool
sc_fold_embed_init(struct sc_fold_embed *fe, const char *path) {
    fe->path = strdup(path);
    if (!fe->path) {
        LOG_OOM();
        return false;
    }

    fe->fd = open(path, O_RDWR | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
    if (fe->fd == -1) {
        LOGE("Embed: could not create %s: %s", path, strerror(errno));
        goto error_free_path;
    }
    // The file may have existed with other permissions
    if (fchmod(fe->fd, 0600)) {
        LOGW("Embed: could not set the permissions of %s", path);
    }

    fe->map = NULL;
    fe->map_size = 0;
    fe->seq = 0;
    if (!sc_fold_embed_reserve(fe, SC_FOLD_EMBED_HEADER_SIZE)) {
        goto error_unlink;
    }

    // ftruncate() filled the file with zeros: seq == 0 (no frame yet)
    uint8_t *header = fe->map;
    memcpy(header, SC_FOLD_EMBED_MAGIC, 8);
    sc_write32le(&header[SC_FOLD_EMBED_OFFSET_VERSION], SC_FOLD_EMBED_VERSION);
    sc_write32le(&header[SC_FOLD_EMBED_OFFSET_HEADER_SIZE],
                 SC_FOLD_EMBED_HEADER_SIZE);
    sc_write32le(&header[SC_FOLD_EMBED_OFFSET_FORMAT],
                 SC_FOLD_EMBED_FORMAT_BGRA8);

    static const struct sc_frame_sink_ops ops = {
        .open = sc_fold_embed_frame_sink_open,
        .close = sc_fold_embed_frame_sink_close,
        .push = sc_fold_embed_frame_sink_push,
    };

    fe->frame_sink.ops = &ops;

    LOGI("Embed: writing frames to %s", path);
    return true;

error_unlink:
    unlink(path);
    close(fe->fd);
error_free_path:
    free(fe->path);
    return false;
}

void
sc_fold_embed_destroy(struct sc_fold_embed *fe) {
    if (fe->map) {
        munmap(fe->map, fe->map_size);
    }
    close(fe->fd);
    if (unlink(fe->path)) {
        LOGW("Embed: could not delete %s: %s", fe->path, strerror(errno));
    }
    free(fe->path);
}
