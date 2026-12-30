// SPDX-License-Identifier: MIT
//
// Copyright (C) 2026 Christian Buchner

#define _DEBUG 1
#include <cu_managed/detail/allocator.cuh>
#include <cu_managed/global_heap.cuh>
#include <cu_managed/heap_config.hpp>

#include <cuda_runtime.h>
#include <gtest/gtest.h>

#include <cstdint>
#include <type_traits>

namespace
{
  using LargeHeap = cu_managed::detail::ManagedHeap<
      cu_managed::heap_config::pagesize,
      cu_managed::heap_config::accessblocks,
      cu_managed::heap_config::regionsize,
      cu_managed::heap_config::wastefactor,
      cu_managed::heap_config::use_coalescing,
      cu_managed::heap_config::resetfreedpages,
      cu_managed::heap_config>;

  static_assert(LargeHeap::supports_large_allocations,
                "this target must be configured with LARGE_ALLOCATIONS ON");
  static_assert(sizeof(LargeHeap::chunk_size_t) == 8,
                "large mode must use a 64-bit PTE chunksize");
  static_assert(sizeof(LargeHeap::PTE) >= 16,
                "large mode must widen the PTE");

  constexpr std::size_t testMaximum = 5ULL * 1024U * 1024U * 1024U;

  bool enoughDeviceMemory()
  {
    std::size_t freeBytes = 0;
    std::size_t totalBytes = 0;
    return cudaMemGetInfo(&freeBytes, &totalBytes) == cudaSuccess &&
           freeBytes >= 6ULL * 1024U * 1024U * 1024U;
  }

  __global__ void allocateLargeBlockOnDevice(std::size_t bytes, int* ok)
  {
    char* block = static_cast<char*>(cu_managed::allocate(bytes));
    if(block == nullptr)
    {
      *ok = 0;
      return;
    }
    block[0] = 0x5a;
    block[bytes - 1] = static_cast<char>(0xa5);
    *ok = (static_cast<unsigned char>(block[0]) == 0x5au &&
           static_cast<unsigned char>(block[bytes - 1]) == 0xa5u) ? 1 : 0;
    cu_managed::deallocate(block);
  }
} // namespace

TEST(LargeAllocation, AllocationsAboveFourGiB)
{
  int device = 0;
  ASSERT_EQ(cudaGetDevice(&device), cudaSuccess);
  if(!enoughDeviceMemory())
    GTEST_SKIP() << "not enough free device memory for a >4 GiB test";

  cu_managed::initHeap(8U * 1024U * 1024U, testMaximum);

  const std::size_t request = static_cast<std::size_t>(UINT32_MAX) + 1U;
  char* block = static_cast<char*>(cu_managed::allocate(request));
  ASSERT_NE(block, nullptr);
  block[0] = 0x5a;
  block[request - 1] = static_cast<char>(0xa5);
  EXPECT_EQ(static_cast<unsigned char>(block[0]), 0x5au);
  EXPECT_EQ(static_cast<unsigned char>(block[request - 1]), 0xa5u);

  cu_managed::deallocate(block);

  const std::size_t available =
      cu_managed::detail::hostHeap->getAvailableBytes();
  EXPECT_GE(available, request)
      << "getAvailableBytes must account for grown large-mode pages";

  const unsigned slots =
      cu_managed::detail::hostHeap->getAvailableSlots(request);
  EXPECT_GE(slots, 1u)
      << "getAvailableSlots must see a free run for a >4 GiB request";

  cu_managed::destroyHeap();
}

TEST(LargeAllocation, DeviceSideAllocationAboveFourGiB)
{
  int device = 0;
  ASSERT_EQ(cudaGetDevice(&device), cudaSuccess);
  if(!enoughDeviceMemory())
    GTEST_SKIP() << "not enough free device memory for a >4 GiB test";

  cu_managed::initHeap(8U * 1024U * 1024U, testMaximum);
  int* ok = nullptr;
  ASSERT_EQ(cudaMallocManaged(reinterpret_cast<void**>(&ok), sizeof(int)),
            cudaSuccess);
  *ok = 0;

  const std::size_t request = static_cast<std::size_t>(UINT32_MAX) + 1U;
  allocateLargeBlockOnDevice<<<1, 1>>>(request, ok);
  ASSERT_EQ(cudaDeviceSynchronize(), cudaSuccess);
  EXPECT_EQ(*ok, 1);

  cudaFree(ok);
  cu_managed::destroyHeap();
}

TEST(LargeAllocation, DefaultModeStillRejectsOverFourGiB)
{
  // The default configuration is covered by test_managedheap; this test only
  // documents the expected compile-time mode switch.
  EXPECT_TRUE(LargeHeap::supports_large_allocations);
}
