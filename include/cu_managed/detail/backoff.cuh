// SPDX-License-Identifier: MIT
//
// Copyright (C) 2026 Christian Buchner

#pragma once

// Contention backoff shared by the allocator and system_mutex. `__nanosleep`
// is only available from sm_70 (Volta); sm_60/sm_61 (Pascal) use a bounded
// clock64() spin so those architectures remain supported.

#if !defined(__CUDACC__)
#ifndef __host__
#define __host__
#endif
#ifndef __device__
#define __device__
#endif
#endif

#if defined(__CUDACC__)
#include <cuda_runtime.h>
#endif

#include <cstdint>
#ifndef __CUDA_ARCH__
#include <thread>
#endif

namespace cu_managed
{
  namespace detail
  {
    /**
     * Back off a waiting device thread for approximately `nanoseconds`.
     * On the host this yields the calling thread.
     *
     * sm_70 and newer use the hardware `__nanosleep` instruction. Older
     * supported devices (sm_60/sm_61) spin on `clock64()` for a bounded number
     * of cycles instead. The spin preserves the spinlocks' correctness while
     * avoiding a tight load loop against the contended atomic word. The
     * fallback is still a busy wait: it does not provide independent forward
     * progress between lanes of one warp on pre-Volta hardware.
     */
    __host__ __device__ inline void device_backoff(unsigned int nanoseconds) noexcept
    {
#if defined(__CUDA_ARCH__)
#if __CUDA_ARCH__ >= 700
      __nanosleep(nanoseconds);
#else
      const unsigned long long start = clock64();
      // Two cycles per requested nanosecond approximates typical SM clocks
      // (roughly 1-2 GHz) and avoids under-spinning on faster Pascal parts.
      const unsigned long long cycles =
          static_cast<unsigned long long>(nanoseconds) * 2ull;
      while(clock64() - start < cycles) {}
#endif
#else
      (void)nanoseconds;
      std::this_thread::yield();
#endif
    }
  }
}
