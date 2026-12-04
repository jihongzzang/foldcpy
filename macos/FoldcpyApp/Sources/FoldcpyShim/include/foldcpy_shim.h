#ifndef FOLDCPY_SHIM_H
#define FOLDCPY_SHIM_H

#include <stdint.h>

// Memory ordering for the reader of the frame file (a seqlock shared with the
// engine through mmap). Swift has no fences before macOS 15.

/// Load a 64-bit value with acquire semantics.
uint64_t foldcpy_load_acquire_u64(const void *ptr);

/// Acquire fence: the loads before it are not reordered after the loads
/// which follow it.
void foldcpy_fence_acquire(void);

#endif
