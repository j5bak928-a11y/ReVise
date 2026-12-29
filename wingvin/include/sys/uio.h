// WingVIn port: reads of this process that fail instead of faulting.
#pragma once
#include <stddef.h>
#include <sys/types.h>
struct iovec {
    void* iov_base;
    size_t iov_len;
};
#ifdef __cplusplus
extern "C"
#endif
ssize_t process_vm_readv(int pid, const struct iovec* into, unsigned long into_count, const struct iovec* from,
                         unsigned long from_count, unsigned long flags); // this process, one piece each way
