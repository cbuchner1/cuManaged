Change Log / Release Log for cuManaged
============================================

**Version 0.7.7 — 2027-01-01**

- Make device contention backoff Pascal-compatible: sm_70 and newer keep using
  `__nanosleep`, while sm_60/sm_61 use a bounded `clock64()` spin. The allocator
  growth/page-based ticket locks and `system_mutex` now share the internal
  `cu_managed/detail/backoff.cuh` helper. System-scope atomics still require
  compute capability 6.0 or newer.
- Serialize direct heap allocations per warp on pre-Volta devices
  (sm_60/sm_61) so multiple lanes cannot deadlock on the arena growth lock or
  another lane's lock holder. The page-based ticket lock was already
  `warp_serial`-guarded; the growth path now shares that protection. Skip the
  serialization when at most one lane of the warp has a nonzero request, since
  no same-warp lock contention is possible on that path.
- Document the pre-Volta `system_mutex` restriction: sm_60/sm_61 device code
  must not contend on the same mutex from multiple lanes of one warp. The
  `clock64()` backoff is a busy wait and does not provide independent thread
  scheduling. Add a Pascal-safe one-lane-per-warp host/device mutex test and
  make the synchronous example use that pattern; the same-warp contention test
  skips on compute capability below 7.0.
- Make the default CUDA architecture selection automatic for top-level builds:
  query the GPUs installed on the build host with `nvidia-smi`, intersect their
  compute capabilities with the architectures supported by the CUDA Toolkit
  (`nvcc --list-gpu-arch`), and select every architecture compatible with
  cuManaged's sm_60 minimum. Unsupported GPUs are reported and ignored; missing
  detection, cross-compilation, or no compatible GPU falls back to sm_70 for
  CUDA 12.x and sm_75 for CUDA 13.x. Explicit
  `-DCMAKE_CUDA_ARCHITECTURES=...` and the `CUDAARCHS` environment variable
  always win.
- Remove the hardcoded sm_70 from the CMake presets and honor CMake's
  `CUDAARCHS` environment variable instead of letting the project default
  overwrite the value CMake applies after `project()`.
- Propagate the CUDA toolkit include directories through `CUDA::cudart` on
  `cu_managed::library` (and therefore `cu_managed::runtime`). This supplies
  CUDA 13's separate `include/cccl` directory to Clang builds and installed
  package consumers, where nvcc adds it implicitly.
- Validate Clang/CUDA combinations during configure: Clang with CUDA 13.x
  requires CMake 4.5 or newer (4.5.0 and 4.5.2 tested) and Clang 22+, and Clang
  RDC checks for both
  `llvm-offload-binary` and `clang-linker-wrapper`. nvcc remains usable with
  older CMake; CMake 4.2.x emits an obsolete `fatbinary -im` step when Clang is
  the CUDA compiler. The install-consumer test now forwards `CUDAToolkit_ROOT`
  so nonstandard toolkit locations work with that check.
- Document the tested CUDA 12.9 (Pascal/Volta, nvcc and Clang) and CUDA 13.5
  (sm_75+, nvcc and Clang) toolchain matrix and the CUDA 13 removal of
  pre-sm_75 offline compilation.
- Fix a remaining lost page-reset race in `allocChunked`: a fresh-page probe
  that acquired a page's fill lock after other threads had formatted and
  emptied that page could release a nonzero `chunksize` without resetting it,
  leaving the page empty but still formatted. The probe now resets the empty
  chunked page under the lock (guarded by a `chunksize` CAS so page-based
  allocations are untouched), preventing `getAvailableBytes()` mismatches and
  the intermittent `ConcurrentHostDeviceAllocFree` failure.
- Size the dedicated test heaps for `ConcurrentLargeAllocations` and
  `HostMultiThreadStress` from the active CPU-thread count when the fixed
  8 MiB fixture heap is insufficient. The sizing accounts for the largest
  per-worker working set, PTE/region overhead, region rounding, and
  fragmentation headroom, so the tests remain valid on hosts with many CPU
  threads (the 128 KiB `ConcurrentLargeAllocations` configuration previously
  failed at 24 threads).

**Version 0.7.6 — 2026-12-30**

- Add a unified root `CU_MANAGED_HOST_ONLY` mode so downstream projects can
  fetch the cuManaged root and consume `cu_managed_host::host_only` without
  using `SOURCE_SUBDIR host`.
- Add the build-tree `cu_managed_host` export and document the matching
  compiler matrix. Host-only builds accept GCC or Clang; CUDA source builds
  require Clang 20+ as `CMAKE_CXX_COMPILER`, while installed packages remain
  usable from supported downstream host toolchains.

**Version 0.7.5 — 2026-12-30**

- Re-publish the project as cuManaged while retaining the `cu_managed`
  namespace, headers, CMake package, and `cu_managed::library` /
  `cu_managed::runtime` targets.
- Rename the project, targets, options (`CU_MANAGED_*`), and documentation URLs
  to cuManaged.
- Remove the public translation-unit-local heap API and its explicit-heap
  helpers: `Allocator`, `AllocatorFor`, `allocator.cuh`, `device_heap_scope`,
  `readDeviceHeap`, `writeDeviceHeap`, `allocate_on`, `deallocate_on`,
  `allocate_array_on`, `deallocate_array_on`, `host_unique_ptr_on`,
  `make_host_unique_on`, `heap_deleter`, and the local-heap example/test.
- Update the alignment and large-allocation tests to exercise the global heap
  path; keep the internal multi-configuration allocator fixture test-only.
- Clean up the documentation around the global-only heap model and update the
  project branding, logo, and release metadata.

**Version 0.7.4 — 2026-12-26**

- Add over-aligned raw allocation support. `allocate_raw()` and
  `make_managed_raw_allocation()` now accept alignments above
  `heap_config::dataAlignment`; managed allocations use a hidden base-pointer
  header and return the new `allocation_source::managed_heap_aligned` source.
  Existing heap alignment and ordinary allocation behavior are unchanged.
- Allow over-aligned element types in `managed_raw_array`; object-allocation
  policies remain bounded by the configured heap alignment.
- Add host/device tests for over-aligned raw allocation, source tracking, raw
  arrays, and cross host/device deallocation.

**Version 0.7.3 — 2026-12-24**

- Replace the allocator's shared-memory warp-coalescing metadata with warp
  ballot/shuffle primitives. The coalesced allocation size and per-lane offsets
  are computed by a warp prefix sum, and the allocated base pointer is broadcast
  with `__shfl_sync`; the shared-memory `warp_sizecounter`/`warp_res` arrays are
  gone. This removes the shared-memory racecheck warnings in
  `alloc_internal_coalesced`, including the partial-warp path.
- Add the opt-in `cu_managed_check_racecheck` CMake target for running the
  managed-heap test binaries under compute-sanitizer racecheck.
- Add the opt-in `cu_managed_check_cpu_memcheck` CMake target for running
  CPU-oriented test binaries under Valgrind memcheck.
- Add the opt-in `CU_MANAGED_ENABLE_CPU_SANITIZERS` build option for
  AddressSanitizer/UndefinedBehaviorSanitizer CPU-only test builds.

**Version 0.7.2 — 2026-12-24**

- Fix high-contention page-based allocation/free hangs. Add explicit
  per-iteration warp synchronization to the `warp_serial` page allocator loop
  and replace the unfair page-allocation test-and-set spinlock with a FIFO
  ticket lock with backoff.
- Add `ManagedHeapTest.PageBasedHighContentionAllocFree`, which exercises two
  live page-sized allocations per thread at full occupancy.
- Remove two obsolete future-work notes from the README.
- Document the relationship between cuManaged and the CUDA device heap.

**Version 0.7.1 — 2026-12-21**

- Fix the nvcc host-pass link failure caused by using the CUDA device builtin
  `warpSize` from host code in the allocator hash path. The host pass now uses
  the host warp width (32) while device code keeps the native `warpSize`.

**Version 0.7.0 — 2026-12-20**

- Split the CMake surface into `cu_managed::library` and `cu_managed::runtime`; application-only headers moved to `include/cu_managed_application/cu_managed/`.
- Removed `cu_managed::allocator` and `cu_managed::heap` target names in favor of `library`/`runtime`.
- Removed pointer-only fallback APIs `host::allocate_or_malloc`, `host::deallocate_or_free`, `allocate_bytes`, and `deallocate_bytes`; use `allocate_raw`/`deallocate_raw` or the managed ownership types.
- Removed the deprecated `<cu_managed/managed_ptr.cuh>` forwarding header.
- Added `HostFallbackObject` for explicit host-fallback object policies.
- Curated the `cu_managed_host` installed header set and moved it to a host-only include root.
- Added the compatibility matrix for the codextest/cuDense and cuSTL consumers.

**Version 0.6.6 — 2026-12-20**

- Add `allocation_fallback::host_only`, `is_supported_allocation_v<T, Fallback>`, and policy-aware alignment checks for raw arrays, host allocation, and `Object`.
- Make `Object` allocation alignment-aware for host/device-over-aligned types, add `BasicObject` policies (`Object`, `ManagedObject`, `HostOnlyObject`), and use arena ownership checking for host pointer-only fallback deletion.
- Lower the default `maxPoolPercent` from 90 to 50 for a less aggressive automatic arena reservation.
- Add the standalone CUDA-free `cu_managed_host` package and target, with a host-fallback smoke test.
- Add `CU_MANAGED_VERSIONED_INSTALL` and switch CMake package compatibility to `ExactVersion`.
- Add the compatibility matrix for the codextest/cuDense and cuSTL consumers.

**Version 0.6.5 — 2026-12-20**

- Enable `LARGE_ALLOCATIONS` by default, using 64-bit page-table chunk sizes and permitting single allocations above 4 GiB.
- Update tests and documentation for the default large-allocation mode.
- Add the public `<cu_managed/cuda_error.cuh>` header exposing `CUDA::error`, `CUDA::checkError`, `CUDA_CHECKED_CALL`, and `CUDA_CHECK_ERROR`.

**Version 0.6.4 — 2026-12-20**

- Expand Doxygen developer documentation for the main API surfaces: managed and device smart pointers, runtime arrays, raw allocation, lifetime utilities, synchronization, atomics, host API, global heap lifecycle, allocators, and launch helpers.
- Include public smart-pointer and memory implementation headers in the generated API reference while excluding internal allocator implementation headers.
- Add the centered project logo to the README.
- Document the Doxygen filtering and public API reference coverage.
- Add the opt-in `CU_MANAGED_BUILD_STRESS_TESTS` stress tier and the `cu_managed_check_sanitizers` developer target.

**Version 0.6.3 — 2026-12-19**

- Add the public `<cu_managed/atomic.cuh>` system-scope atomic facade with `system_atomic_ref` and `system_fence`.
- Default device operations use `cuda::atomic_ref` with system-scope memory ordering; provide a narrow relaxed direct mode for allocator metadata.
- Route the mutex, managed smart-pointer reference counts, and allocator metadata wrappers through the facade.
- Add host/device atomic-facade tests, including load value preservation, device-local operations, typed operations, and memory-order cases.

**Version 0.6.2 — 2026-12-19**

- Add move-only `managed_raw_allocation` RAII ownership for provenance-aware raw allocations.
- Add `make_managed_raw_allocation<Fallback>(bytes, alignment)` and retain the recorded allocation source across heap lifetime changes.

**Version 0.6.1 — 2026-12-19**

- Make `deallocate_raw` inline so multi-translation-unit RDC/device-link builds do not produce duplicate definitions.
- Use `cuda::atomic_ref` for the CUDA path of `system_mutex`, so device-local lock words (such as containers on a device stack) work without issuing invalid local-memory system atomics.
- Add regression tests for device-local mutexes and for multiple translation units including `<cu_managed/memory>`.

**Version 0.6.0 — 2026-12-19**

- Add public host/device `system_mutex`, `system_lock_guard`, and address-ordered `dual_system_lock`.
- Add portable `construct_at`, `default_construct_at`, `destroy_at`, `destroy_range`, and `relocate_construct`.
- Add typed host/device raw-allocation policies and provenance-aware `raw_allocation` handling.
- Add runtime-sized, fallback-aware `managed_raw_array<T, fallback>` with aligned host fallback and `managed_shared_ptr<T[]>` / `managed_weak_ptr<T[]>` array specializations.
- Add public heap alignment diagnostics and enforce alignment in host allocation helpers.
- Add tests, documentation, examples, and a negative compile check for bounded array factories.
- Retain `managed_ptr.cuh` as a deprecated forwarding header through 0.6.x; removal is scheduled for 0.7.0.

**Version 0.5.2 — 2026-12-19**

- Add the public `<cu_managed/memory>` smart-pointer/allocator umbrella.
- Move smart-pointer, allocator, array-header, and heaputils implementation headers into `cu_managed::detail`.
- Expose the public allocator aliases through `allocator.cuh`; retain `managed_ptr.cuh` as a deprecated forwarding header.

**Date:** 2025-07-06

Initital commit based on master branch of repository https://github.com/ComputationalRadiationPhysics/scatteralloc
