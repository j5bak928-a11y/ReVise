// WingVIn port: the POSIX library calls PengVIn mods use, answered by the Windows loader.
// Declares no Windows names: the ports carry their own stand-ins for those.
#pragma once
// What Linux finds among all libraries is not looked for: dlsym answers null.
#define RTLD_DEFAULT ((void*)0)
#define RTLD_LAZY 0x1
#define RTLD_NOW 0x2
#define RTLD_NOLOAD 0x4
#define RTLD_GLOBAL 0x100
#define RTLD_LOCAL 0
#define RTLD_NODELETE 0x1000
#ifdef __cplusplus
extern "C" {
#endif
typedef struct {
    const char* dli_fname; // UTF-8, valid until this thread's next dladdr
    void* dli_fbase;
    const char* dli_sname; // always null
    void* dli_saddr;
} Dl_info;
void* dlopen(const char* utf8_path, int flags);
void* dlsym(void* handle, const char* name);
int dlclose(void* handle);
char* dlerror(void);
int dladdr(const void* address, Dl_info* info);
#ifdef __cplusplus
}
void* dlopen(const wchar_t* path, int flags);
inline void* dlopen(decltype(nullptr), int flags) { return dlopen(static_cast<const wchar_t*>(nullptr), flags); }
// A folder the libraries opened next may find their own libraries in. Null when it cannot be one.
void* wingvin_add_dll_folder(const wchar_t* folder);
void wingvin_remove_dll_folder(void* cookie);
#endif
