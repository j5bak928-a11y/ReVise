#pragma once
#include <stddef.h>
#include <sys/types.h>
#ifdef __cplusplus
extern "C"
#endif
ssize_t getrandom(void* out, size_t len, unsigned flags);
