#include "ZlibHelper.h"
#include <zlib.h>
#include <copyfile.h>

int lt_clone_or_copy(const char *src, const char *dst) {
    if (copyfile(src, dst, NULL, COPYFILE_ALL | COPYFILE_CLONE) == 0) return 0;
    return copyfile(src, dst, NULL, COPYFILE_ALL);
}

int lt_zlib_uncompress(const void *src, size_t srcLen, void *dst, size_t *dstLen) {
    if (!src || !dst || !dstLen) return Z_STREAM_ERROR;
    uLongf outLen = (uLongf)*dstLen;
    int rc = uncompress((Bytef *)dst, &outLen, (const Bytef *)src, (uLong)srcLen);
    if (rc == Z_OK) *dstLen = (size_t)outLen;
    return rc;
}
