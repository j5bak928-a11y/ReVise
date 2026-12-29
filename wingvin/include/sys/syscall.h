// WingVIn port: only the thread id is asked this way.
#pragma once
#define SYS_gettid 186
#ifdef __cplusplus
extern "C"
#endif
long syscall(long number, ...);
