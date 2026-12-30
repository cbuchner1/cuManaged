// SPDX-License-Identifier: MIT
//
// Copyright (C) 2026 Christian Buchner

// Internal heap fixture for the parameterized allocator tests.
//
// Unlike <cu_managed/heap.cuh>, this creates one explicit internal heap instance
// and hands its device pointer to the test kernels. That is intentional: the
// tests exercise several compile-time heap configurations in one process, which
// the single global new/delete heap cannot do. This fixture is test-only; the
// public API exposes the global heap in <cu_managed/global_heap.cuh> or
// <cu_managed/heap.cuh>.
#pragma once

#include <cu_managed/detail/allocator.cuh>
#include <cu_managed/heap_config.hpp>

typedef cu_managed::detail::ManagedHeap<
    cu_managed::heap_config::pagesize,
    cu_managed::heap_config::accessblocks,
    cu_managed::heap_config::regionsize,
    cu_managed::heap_config::wastefactor,
    cu_managed::heap_config::use_coalescing,
    cu_managed::heap_config::resetfreedpages,
    cu_managed::heap_config> heap_t;

__device__ heap_t* theHeap_pd = nullptr;
heap_t* theHeap_ph = nullptr;

inline void* initHeap(size_t memsize = 8U * 1024U * 1024U)
{
  void* heap_p = nullptr;
  theHeap_ph = heap_t::create(memsize);
  CUDA_CHECKED_CALL(cudaGetSymbolAddress(&heap_p, theHeap_pd));
  CUDA_CHECKED_CALL(cudaMemcpy(heap_p, &theHeap_ph, sizeof(heap_t*),
                               cudaMemcpyHostToDevice));
  return heap_p;
}

inline void destroyHeap()
{
  delete theHeap_ph;
  theHeap_ph = nullptr;
  void* heap_p = nullptr;
  CUDA_CHECKED_CALL(cudaGetSymbolAddress(&heap_p, theHeap_pd));
  CUDA_CHECKED_CALL(cudaMemcpy(heap_p, &theHeap_ph, sizeof(heap_t*),
                               cudaMemcpyHostToDevice));
}

#ifdef __CUDA_ARCH__
__device__ inline void* malloc(size_t size) __THROW
{
  return theHeap_pd->alloc(static_cast<unsigned int>(size));
}

__device__ inline void free(void* ptr) __THROW
{
  theHeap_pd->dealloc(ptr);
}
#endif
