// WingVIn port: anonymous memory and read-only private file views.
#pragma once
#include <stddef.h>
#include <sys/types.h>
#define PROT_NONE 0
#define PROT_READ 1
#define PROT_WRITE 2
#define PROT_EXEC 4
#define MAP_SHARED 1
#define MAP_PRIVATE 2
#define MAP_ANONYMOUS 0x20
#define MAP_FAILED ((void*)-1)
#ifdef __cplusplus
extern "C" {
#endif
void* mmap(void* at, size_t len, int prot, int flags, int fd, long long offset);
int munmap(void* at, size_t len); // the whole mapping
int mprotect(void* at, size_t len, int prot);
#ifdef __cplusplus
}
#endif
