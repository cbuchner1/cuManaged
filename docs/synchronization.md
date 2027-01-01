# Host/device synchronization

`<cu_managed/sync.cuh>` provides a test-and-set lock whose state can live in
managed memory and be contended by host and device threads.

```cpp
struct Counter
{
  cu_managed::system_mutex mutex;
  int value = 0;
};

__global__ void increment(Counter* counter)
{
  // On sm_60/sm_61, only one lane per warp may contend on the mutex.
  if ((threadIdx.x % warpSize) != 0)
    return;
  cu_managed::system_lock_guard guard(counter->mutex);
  ++counter->value;
}
```

## Types

- `cu_managed::system_mutex` — non-copyable, non-recursive mutex.
  - `lock()`, `try_lock()`, `unlock()`.
- `cu_managed::system_lock_guard` — scoped lock; unlocks in its destructor.
- `cu_managed::dual_system_lock` — locks two mutexes in address order so
  opposite lock orders cannot deadlock. If both arguments are the same mutex,
  it is locked once.

Host waiters yield the CPU thread; device waiters use `__nanosleep` on sm_70+
and a bounded `clock64()` spin on sm_60/sm_61 (Pascal). The lock is not fair and
should be used for correctness, not as a high-throughput scheduling primitive.

## Requirements

- The mutex must be in memory visible to every contending host and device
  thread, normally managed memory.
- Host/device contention requires concurrent managed access and system-scope
  atomics.
- The host-only path uses `std::atomic_ref`; it does not require a CUDA device.
- The mutex does not make arbitrary payload data thread-safe; it only protects
  code that consistently acquires the lock.
- A mutex in device-local memory works for objects that live on a device stack,
  but such an object is private to one device thread, so the lock provides no
  cross-thread exclusion. Use managed memory for a lock shared across threads.
- On sm_60/sm_61, restrict device contention to one lane per warp; see the
  pre-Volta limitation below.

## Pre-Volta (Pascal) limitation

Compute capability 6.0 and 6.1 (Pascal) use a single program counter per warp,
so threads of the same warp cannot make independent forward progress. A
device-side `system_mutex` must not be contended by multiple lanes of the same
warp: one lane can acquire the lock while another lane spins waiting for it,
and the pre-Volta scheduler may never let the path that releases the lock run.
The `clock64()` backoff used on sm_60/sm_61 is still a busy wait; it does not
provide independent forward progress.

Contention between different warps, blocks, SMs, and the host is safe. On
sm_60/sm_61, restrict each warp to one contender (for example, only lane 0) or
aggregate per-warp updates and have one lane apply them under the lock. The
cuManaged heap serializes its own allocations per warp on these architectures.
Volta and newer (compute capability 7.0 and up) have independent thread
scheduling and support same-warp contention.

Do **not** hold a `system_mutex` across a blocking CUDA API, especially
`cudaDeviceSynchronize`, or across any host operation that can block
indefinitely. A host thread can be preempted while holding the lock and stall
the GPU; a device thread holding the lock while the host performs a device-wide
synchronization can deadlock. Keep critical sections short and non-blocking.

A readers/writer lock is intentionally not provided yet; its fairness and
host-preemption behavior need a separate design.

See [examples/system_mutex/main.cu](../examples/system_mutex/main.cu).
