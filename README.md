# cuManaged - a heap using CUDA managed memory for objects living on CPU and GPU.

<p align="center">
  <img src="images/cuManaged.png" alt="cuManaged logo" width="512">
</p>

<p align="center">
  cuManaged is an independent project and is not affiliated with nVidia or
  sponsored by nVidia.
</p>

<p align="center">
  <a href="https://cbuchner1.github.io/cuManaged/"><strong>Developer documentation</strong></a>
</p>


## About

This is a fork of the ScatterAlloc memory heap that was modernized for CUDA
architectures from compute capability 6.0 onward. Pascal (sm_60/sm_61) is
supported with the constraints described in
[Pascal compatibility](#pascal-compatibility); Volta (sm_70) and newer have
independent thread scheduling. The heap structure and the blocks it allocates
live in managed memory.

This also makes the heap usable from the host, allowing entire objects to reside in managed memory so
they can be shared with the GPU. Code that touches an object from the device must be decorated with
`__host__ __device__`. `cu_managed::Object` provides the class-specific `new`/`delete` path for
objects that need device allocation, while the host and smart-pointer helpers below provide
ownership without per-class allocators.

The allocate() and deallocate() helpers can also be called by host code. System wide atomics are used
in CUDA code to allow the CPU and GPU access the heap concurrently. The host side uses operations
from the \<atomic\> header. `<cu_managed/stl_allocator.hpp>` supplies an STL allocator for container
element storage on the managed heap.

### Managed smart pointers

`<cu_managed/memory>` adds standard-library-style ownership helpers for managed objects:

- `cu_managed::host_unique_ptr` / `make_host_unique` — host-owned unique access to a managed object;
  the device may use `get()`, but does not own or delete it.
- `cu_managed::device_unique_ptr` / `make_device_unique` — device-local unique ownership; the object
  is created, used, and destroyed on the device. There is intentionally no host/device ownership
  handoff.
- `cu_managed::device_shared_ptr` / `make_device_shared` — device-only shared ownership using
  device-scope atomics; `device_weak_ptr` provides device-only weak observation; the host must
  not access their control blocks.
- `cu_managed::device_intrusive_ptr` / `make_device_intrusive` — device-only intrusive
  ownership for types deriving from `device_ref_counted`, using device-scope atomics.
- `cu_managed::managed_shared_ptr` / `make_managed_shared` — shared ownership with a control block in
  managed memory and system-scope reference counting, so host and device copies can be released
  concurrently.
- `cu_managed::managed_weak_ptr` — weak observation of a shared managed object.
- `cu_managed::managed_intrusive_ptr` / `make_managed_intrusive` — intrusive ownership for types
  deriving from `cu_managed::managed_ref_counted`.

See [Managed smart pointers](docs/managed-smart-pointers.md) for requirements, a choosing guide, and benchmark notes.

### Memory, lifetime, and synchronization utilities

- `<cu_managed/atomic.cuh>` — host/device `system_atomic_ref` and
  `system_fence`.
- `<cu_managed/sync.cuh>` — host/device `system_mutex`, `system_lock_guard`, and
  address-ordered `dual_system_lock`.
- `<cu_managed/memory>` — `construct_at`, `default_construct_at`, `destroy_at`,
  `destroy_range`, `relocate_construct`, explicit-fallback raw allocation,
  over-aligned managed raw allocations, provenance-aware `raw_allocation`, RAII
  `managed_raw_allocation`, runtime shared/raw arrays, `is_heap_aligned_v<T>`,
  and the policy-aware `is_supported_allocation_v<T, Fallback>`.
- `<cu_managed/allocation_policy.hpp>` — the `allocation_fallback` policy
  (`none`, `host_malloc`, `host_only`) and alignment-support queries.
- CMake exposes `cu_managed::library` for the library headers and
  `cu_managed::runtime` for the application headers (`heap.cuh`, `launch.cuh`,
  `main.cuh`, `pinned_thread.cuh`). Applications opt into global device
  `new`/`delete` by including `<cu_managed/heap.cuh>` from the runtime component.
- CPU-only clients can consume the `cu_managed_host` package
  (`cu_managed_host::host_only`) without CUDA; its installed header set is
  curated to host-safe headers. The repository root can be configured with
  `-DCU_MANAGED_HOST_ONLY=ON`, which exposes the same host target without
  requiring a separate `SOURCE_SUBDIR host`; see
  [CMake integration](docs/cmake-integration.md#host-only-package).

See [Memory utilities](docs/memory-utilities.md) and
[Synchronization](docs/synchronization.md).

See [Pascal compatibility](#pascal-compatibility) for the sm_60/sm_61
constraints on device `system_mutex` contention and heap allocation.

See [PAPER_DIFFERENCES.md](PAPER_DIFFERENCES.md) for where this implementation differs from the
ScatterAlloc paper and which differences were inherited from the HZDR fork.

Known structural, concurrency, performance, and API weaknesses—together with
hardening guidance—are documented in [WEAKNESSES.md](WEAKNESSES.md).


## Compatibility

The CUDA heap and its CPU-only host package share one version. Consumer
libraries require the exact release because the default heap configuration and
host ABI are compile-time properties.

All targets contributing managed/device code to one final link must use the
same generated `cu_managed::heap_config`. Applications own the global heap
lifecycle and the opt-in global device `new`/`delete` replacement; libraries
should use the managed-object path and explicit allocation APIs instead.

CUDA builds require compute capability 6.0 or newer and a CUDA toolkit that
supports the requested target. Pascal (sm_60/sm_61) and Volta (sm_70) require
CUDA 12.x; CUDA 13.x supports sm_75 and newer.

When `CMAKE_CUDA_ARCHITECTURES` and the `CUDAARCHS` environment variable are
unset, a top-level build detects the GPUs installed on the build host with
`nvidia-smi` and selects every architecture supported by both cuManaged and the
CUDA Toolkit (`nvcc --list-gpu-arch`). Installed GPUs that are below sm_60 or
unsupported by the toolkit are reported and ignored. If detection is
unavailable, the build is cross-compiling, or no compatible GPU is found, the
portable fallback is 70 for CUDA 12.x and 75 for CUDA 13.x. Explicit
`CMAKE_CUDA_ARCHITECTURES` values (including `native`) and `CUDAARCHS` always
win. Detected architectures are normal CMake entries, so both real and virtual
code is generated for them. Detection is top-level only; subproject builds use
the parent's architecture setting when present, otherwise the portable
fallback. Host-only builds target no GPU. See
[Pascal compatibility](#pascal-compatibility) and [Testing](docs/testing.md)
for the target and toolchain matrix.

## Pascal compatibility

cuManaged supports CUDA compute capability 6.0 and 6.1 (Pascal) as well as
compute capability 7.0 and newer (Volta and later). System-scope atomics, which
the managed heap and the host/device shared-ownership helpers rely on, require
compute capability 6.0 or newer. Host-only builds have no GPU architecture
requirement.

| Area | Pascal (sm_60/sm_61) | Volta+ (sm_70+) |
| --- | --- | --- |
| System-scope atomics and managed memory | Supported | Supported |
| Same-warp device `system_mutex` contention | One lane per warp only | Supported |
| Contention between warps, blocks, SMs, and the host | Supported | Supported |
| `system_mutex` contention backoff | Bounded `clock64()` spin | `__nanosleep` |
| Direct device heap allocations | Per-warp serialized; fast path when at most one lane requests | Normal allocator path |

Pascal-specific details:

- A device `system_mutex` must not be contended by multiple lanes of the same
  warp. Pascal has a single program counter per warp and no independent thread
  scheduling, so a waiting lane may prevent the lock holder from reaching
  `unlock()`. This applies to `system_mutex` and the
  `system_lock_guard`/`dual_system_lock` helpers built on it. Use at most one
  lane per warp per mutex (for example, lane 0), or aggregate per-warp updates
  and have one lane apply them under the lock. Contention between different
  warps, blocks, SMs, and the host is safe. Same-warp contention is supported on
  sm_70 and newer.
- The contention backoff is a busy wait on Pascal: `clock64()` spin on
  sm_60/sm_61 and `__nanosleep` on sm_70+. The lock is not fair.
- The heap is protected against same-warp lock contention on sm_60/sm_61: its
  page-based and growth locks are guarded, and direct device allocations are
  serialized per warp. The direct-allocation serialization is skipped when at
  most one lane has a nonzero request. The allocator API and heap layout are
  unchanged.
- A mutex and its state must be in memory visible to all contending host and
  device threads, normally managed memory. A device-local mutex cannot provide
  cross-thread exclusion.

CUDA 13.0 removed offline compilation and library support for architectures
before compute capability 7.5, so Pascal (sm_60/sm_61) and Volta (sm_70) builds
require a CUDA 12.x toolkit. The tested CUDA 12.9 toolkit builds the sm_61
configuration with nvcc and with Clang 23; the heap's Pascal behavior was
validated on an sm_61 GPU. sm_60 shares the Pascal code path, and sm_70 builds
are supported by the same toolkit. CUDA 13.x supports only sm_75 and newer. See
[Synchronization](docs/synchronization.md#pre-volta-pascal-limitation) and
[Testing](docs/testing.md) for the detailed lock contract, toolchain matrix,
and test coverage. This section describes cuManaged itself; downstream
libraries may impose additional architecture or concurrency requirements.

## Heap size and metadata overhead

The default initial heap is 8 MiB, but that is a startup size, not the heap's
final capacity. With an 8 MiB arena, unused space at the end of the last
`regionsize`-page region can dominate the apparent overhead:

| Page size | Metadata overhead | Unused region tail | Total overhead at 8 MiB |
|----------:|------------------:|-------------------:|------------------------:|
| 4 KiB     | 0.39%             | 0.39%              | 0.78%                   |
| 16 KiB    | 0.10%             | 3.02%              | 3.12%                   |
| 64 KiB    | 0.02%             | 12.48%             | 12.50%                  |
| 128 KiB   | 0.01%             | 25.00%             | 25.00%                  |

The 3% figure for 16 KiB pages at 8 MiB is therefore mostly **rounding down to
whole 16-page regions**, not per-page metadata. For a full-region arena the
large-mode metadata overhead is about 0.40% at 4 KiB pages and falls to 0.012%
at 128 KiB pages. See
[Heap configuration](docs/heap-configuration.md#metadata-and-region-overhead)
for the formula and full table.

## Possible use cases

* For passing data containers between CPU and GPU in a producer / consumer pattern.

* When unable to determine in advance how much memory would be required to return a result, allocate a container on the GPU and return it with exactly the size required.

* For implementing e.g. STL-like storage containers that work on CPU and GPU alike.

* For applications that need to do a lot of dynamic memory allocations on GPU. ScatterAlloc has very high performance as it is mostly contention free. See the related paper under Resources.

* For applications that like to share heap space between CPU and GPU

## Projects using cuManaged

- [cuSTL](https://github.com/cbuchner1/cuSTL) — a subset of the STL for CUDA & CPU. It provides host/device containers, algorithms, numeric operations, and explicit device execution policies backed by cuManaged's managed heap, object lifetime, and system-scope synchronization facilities. See the [cuSTL developer documentation](https://cbuchner1.github.io/cuSTL/).

## Documentation

The documentation site is built with Sphinx from the Markdown guides in `docs/`
and a Doxygen API reference generated from the public headers. The GitHub
Actions workflow builds the site on every push to `main` and pull request. On
pushes to `main`, the deploy job publishes the site to GitHub Pages when the
`CU_MANAGED_DEPLOY_PAGES` Actions variable is enabled. The published site
is at <https://cbuchner1.github.io/cuManaged/>. See
[Contributing](CONTRIBUTING.md) for the local documentation build and the
Developer Certificate of Origin requirements.

Detailed documentation is split by topic:

- [Heap configuration](docs/heap-configuration.md)
- [Arena internals](docs/arena-internals.md)
- [Testing](docs/testing.md)
- [CMake integration](docs/cmake-integration.md)
- [Managed objects](docs/managed-objects.md)
- [Managed smart pointers](docs/managed-smart-pointers.md)
- [Memory utilities](docs/memory-utilities.md)
- [Synchronization](docs/synchronization.md)
- [System atomic facade](docs/atomics.md)
- [Pinned-stack threads](docs/pinned-stack.md)
- [Global device new/delete](docs/device-new-delete.md)
- [Host-only consumer API](docs/cmake-integration.md): `<cu_managed/host.hpp>`; call `cu_managed_configure()` before `cu_managed_enable_host_api()`
- [Known weaknesses](WEAKNESSES.md)
- [Differences from the paper](PAPER_DIFFERENCES.md)
- [Documentation index](docs/README.md)
- [Contributing](CONTRIBUTING.md)

## Quick start

```sh
cmake --preset nvcc
cmake --build --preset nvcc
ctest --preset nvcc --output-on-failure
```

The Clang configuration uses `--preset clang`; the GCC/nvcc configuration uses
`--preset nvcc-gcc`. See [Testing](docs/testing.md) and
[CMake integration](docs/cmake-integration.md) for prerequisites and
installation.

The presets leave `CMAKE_CUDA_ARCHITECTURES` unset. A top-level build detects
the installed NVIDIA GPUs and selects all compatible architectures; without a
compatible GPU it falls back to the portable default (70 for CUDA 12.x, 75 for
CUDA 13.x). Use `-DCMAKE_CUDA_ARCHITECTURES=...` or set `CUDAARCHS` to
override (for example `61` for Pascal with CUDA 12.x). The selected values are
compile targets, not runtime dispatch: a build that targets only sm_70 contains
no code that can run on an sm_61 GPU.

## Examples

- Integration example: explicit `heap_scope` + `run_on_pinned_stack` + `Object`-derived container: [examples/integration/main.cu](examples/integration/main.cu)
- `cu_managed_main` convenience header: [examples/managed_main/main.cu](examples/managed_main/main.cu)
- Host-owned unique pointer: [examples/host_unique/main.cu](examples/host_unique/main.cu)
- Device-local unique ownership: [examples/device_unique/main.cu](examples/device_unique/main.cu)
- Shared and weak smart pointers: [examples/managed_shared/main.cu](examples/managed_shared/main.cu)
- Device-only shared smart pointers: [examples/device_shared/main.cu](examples/device_shared/main.cu)
- Device-only intrusive smart pointers: [examples/device_intrusive/main.cu](examples/device_intrusive/main.cu)
- Runtime-sized shared arrays: [examples/managed_array/main.cu](examples/managed_array/main.cu)
- Host/device system mutex: [examples/system_mutex/main.cu](examples/system_mutex/main.cu)
- Intrusive smart pointers: [examples/managed_intrusive/main.cu](examples/managed_intrusive/main.cu)
- STL allocator + managed container: [examples/stl_allocator/main.cu](examples/stl_allocator/main.cu)
- Multi-translation-unit device `new`/`delete`: [docs/device-new-delete.md](docs/device-new-delete.md)
- `cu_managed::Object` inheritance: [docs/managed-objects.md](docs/managed-objects.md)
- Pinned-stack details and restrictions: [docs/pinned-stack.md](docs/pinned-stack.md)

## Additional Notes

The original TU Graz test and benchmarking suite is not available; the
parameterized suite described in [Testing](docs/testing.md) is the current
correctness and stress test set for this fork.

Compiler matrix:

- **CUDA source build:** `CMAKE_CXX_COMPILER` must be Clang 20+ or GCC 11+.
  The CUDA compiler can be Clang 20+ or nvcc. The `clang`, `nvcc` (Clang C++
  with nvcc), and `nvcc-gcc` (GCC C++ with nvcc) presets exercise the maintained
  combinations. The tested toolkits are CUDA 12.9 (Pascal/Volta and newer) and
  CUDA 13.5 (sm_75 and newer); both nvcc and Clang work with CUDA 12.9. With
  CUDA 13.x, Clang must be 22 or newer and CMake 4.5 or newer (4.5.0 and 4.5.2
  were tested; CMake 4.2.x emits a legacy Clang device link that CUDA 13
  rejects); nvcc also works with older CMake versions. Clang RDC additionally
  needs `llvm-offload-binary` and `clang-linker-wrapper` on PATH. nvcc supports
  C++20 (not C++23). See [Testing](docs/testing.md) for the full matrix.
- **Host-only source/package build:** GCC 11+ or Clang 20+, with no CUDA
  Toolkit.
- **Installed packages** can be consumed by downstream projects using a
  supported consumer compiler; installed package consumption is independent of
  which supported compiler produced the package.

A plain CUDA configure defaults to Clang; use the presets (or pass
`CMAKE_CXX_COMPILER`/`CMAKE_CUDA_COMPILER` explicitly) to choose GCC/nvcc.


## Possible Future Improvements

* support for multiple allocation arenas depending on e.g. the allocation size.

* Extending the stress tests to longer randomized runs.

## License

cuManaged is distributed under the MIT-style license in
[LICENSE](LICENSE). Copyright is retained by the original authors of each
portion of the project:

- **ScatterAlloc implementation and derived portions** retain the copyright
  notices and author attribution of the original authors:
  Copyright (C) 2012 Institute for Computer Graphics and Vision, Graz
  University of Technology; Copyright (C) 2014 Institute of Radiation Physics,
  Helmholtz-Zentrum Dresden - Rossendorf. Authors: Markus Steinberger,
  Bernhard Kainz, Michael Kenzel, and Rene Widera.
- **cuManaged-specific additions and modifications** are Copyright
  (C) 2026 Christian Buchner and contributors.
- Individual files may carry their own copyright and author notices; those
  notices govern the corresponding files.

The cuManaged notices do not replace or extend copyright in the original
ScatterAlloc code.

## Resources

An archived copy of the research paper behind ScatterAlloc is found
[here.](https://web.archive.org/web/20160201114513/http://www.icg.tugraz.at/Members/steinber/scatteralloc-1)

The MVP project web page has been archived
[here.](https://web.archive.org/web/20170311124644/http://www.icg.tugraz.at/project/mvp/)
