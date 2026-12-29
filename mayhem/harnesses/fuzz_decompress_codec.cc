// Decompressor::create(CODEC) -> decompressedSize()/decompress()/finish() for ONE codec; the whole input is the
// compressed stream. Compiled once per codec (-DCODEC=\"lz4\" ...) into fuzz_decompress_<codec>.
// Why per codec: fuzz_decompress picks the codec from the first byte, but the gzip header overflow
// (GzipHeaderReader::process, vfs/gzip.cc:218) aborts the process, and so do the header-sized allocations of lzma
// and snappy (libFuzzer out-of-memory). One of those stopping the run starved the other codecs, so each codec
// gets its own run. Nothing is filtered: every input is run.
#include "mldb/vfs/compressor.h"
#include <cstdint>
#include <cstddef>
#include <exception>
#include <memory>

#ifndef CODEC
#error "compile with -DCODEC=\"<codec name>\""
#endif

using namespace MLDB;

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    const char * p = (const char *)data;
    try {
        std::unique_ptr<Decompressor> d(Decompressor::create(CODEC));
        size_t total = 0;
        auto onData = [&] (const char *, size_t n) { total += n; return n; };
        d->decompressedSize(p, size, size);
        d->decompress(p, size, onData);
        d->finish(onData);
    } catch (const std::exception &) {
    }
    return 0;
}
