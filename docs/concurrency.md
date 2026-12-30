# Concurrency and scope limitations

## Current model: one process-global heap

cuManaged supports exactly one **global** managed heap per process and device
link:

- `initHeap()` initializes it; `destroyHeap()` destroys it.
- `heap_scope` owns that one global heap.
- Nested or concurrent global `heap_scope` objects are rejected.
- Global device `new`/`delete` are bound to the single `deviceHeap` symbol.
  There is no public API to redirect that symbol to another heap.
- `cu_managed::host` and `cu_managed::allocate` resolve the same global
  singleton.

The heap's allocator is internally concurrent: multiple host threads or device
threads can allocate from the *same* heap once it is initialized. What is not
supported is selecting a different ambient heap per thread, stream, kernel, or
translation unit. The public local-heap API, including `device_heap_scope` and
the `_on` helpers, was removed in 0.7.5.

## Lifetimes

- The global heap must be quiesced before `destroyHeap()`; see the lifetime
  contract in [global device new/delete](device-new-delete.md).
- `heap_scope` destructors log and terminate on cleanup failure rather than
  silently leaving a half-destroyed heap.

## Multiple devices

`deviceHeap` is a device global, so each CUDA device has its own copy of the
symbol. The host side, however, has one `hostHeap` pointer and one initialized
arena. The current API implicitly assumes one device:

- `initHeap()` allocates the arena and writes `deviceHeap` for the device that
  is current at initialization.
- A kernel on another device sees that device's own `deviceHeap`, which is null
  unless it was explicitly written there by the implementation.
- The same heap cannot be selected on two devices concurrently. The allocator's
  system-scope atomics do not make a managed arena a portable cross-device
  concurrent allocator, and managed-page migration/coherence makes that
  configuration unsafe.

The global heap records the device that initialized it. Host-facing `initHeap`,
`destroyHeap`, `allocate`, `deallocate`, `try_allocate`, and `try_deallocate`
reject or return null for a different current device.

Device-side allocation paths use the device's `deviceHeap` symbol and cannot
perform the host device check. A per-device heap map or the explicit-context
design remains future work and is not part of the public API.

## Why not thread-local device scopes?

A quick toolchain check with nvcc 12.9 and `sm_70` showed:

- `thread_local` in device code is rejected:
  `cannot use thread_local specifier for variable declarations in device code`;
- `__device__ __thread` compiles, but in a single-kernel test every thread
  observed the same value, so it cannot provide per-thread heap selection.

Consequently the thread-local variant is not viable on this toolchain without
an explicit per-thread context array or kernel argument.

## Future work

The following are not implemented:

- per-device heap maps with a consistent host/device selection model;
- thread-local or per-context heap selection;
- explicit heap handles passed to kernels or algorithms.

Until one of these is implemented, treat the library as
**single-process/single-global-scope**. All workers that need managed
allocations must share the global heap.
