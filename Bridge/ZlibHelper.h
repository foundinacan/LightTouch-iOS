#ifndef ZlibHelper_h
#define ZlibHelper_h

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Inflates a zlib stream. `dstLen` is in/out: capacity on entry, bytes written on success.
/// Returns 0 on success, a zlib error code otherwise.
int lt_zlib_uncompress(const void *src, size_t srcLen, void *dst, size_t *dstLen);

/// Copies a file, preferring an APFS clone so sparse NAND images stay sparse and instant.
/// Returns 0 on success.
int lt_clone_or_copy(const char *src, const char *dst);

#ifdef __cplusplus
}
#endif

#endif /* ZlibHelper_h */
