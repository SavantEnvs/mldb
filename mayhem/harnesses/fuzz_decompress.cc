// Decompressor::create(codec) -> decompressedSize()/decompress()/finish() over every vfs codec.
// First byte picks the codec; the rest is the compressed stream.
#include "mldb/vfs/compressor.h"
#include <cstdint>
#include <cstddef>
#include <exception>
#include <memory>
#include <string>

using namespace MLDB;

static const char * const CODECS[] = {"gzip", "lz4", "bzip2", "lzma", "zstd", "snappy"};

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    if (size < 1)
        return -1;
    const char * codec = CODECS[data[0] % (sizeof(CODECS) / sizeof(CODECS[0]))];
    const char * p = (const char *)data + 1;
    size_t len = size - 1;
    try {
        std::unique_ptr<Decompressor> d(Decompressor::create(codec));
        size_t total = 0;
        auto onData = [&] (const char *, size_t n) { total += n; return n; };
        d->decompressedSize(p, len, len);
        d->decompress(p, len, onData);
        d->finish(onData);
    } catch (const std::exception &) {
    }
    return 0;
}
