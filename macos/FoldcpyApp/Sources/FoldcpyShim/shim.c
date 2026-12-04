#include "foldcpy_shim.h"

#include <stdatomic.h>

uint64_t foldcpy_load_acquire_u64(const void *ptr) {
    return atomic_load_explicit((const _Atomic uint64_t *) ptr, memory_order_acquire);
}

void foldcpy_fence_acquire(void) {
    atomic_thread_fence(memory_order_acquire);
}
