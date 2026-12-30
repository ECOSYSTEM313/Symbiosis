// The official sources of MTS-ESP, as ODDSound publishes them: build.zig.zon says which.
// They would look for the library as soon as a program starts, which already opens memory
// that all programs share. Here their object becomes a function, so that nothing happens
// before somebody asks, and mts.zig decides which library it is.
#include <dlfcn.h>
#include <math.h>

#ifndef SYMBIOSIS_PLUG
extern "C" void *symbiosis_mts_open(const char *path, int mode);
extern "C" void *symbiosis_mts_find(void *library, const char *name);
#define dlopen symbiosis_mts_open
#define dlsym symbiosis_mts_find
#endif

#define global (*theirs())
#ifdef SYMBIOSIS_MASTER
#include "libMTSMaster.cpp"
typedef mtsmasterglobal Theirs;
#else
#include "libMTSClient.cpp"
typedef mtsclientglobal Theirs;
#endif
#undef global

// Only the main thread asks. It stays until the end, as plug-ins may still use the library.
static Theirs *theirs() {
    static Theirs *it = 0;
    if (!it) it = new Theirs;
    return it;
}
