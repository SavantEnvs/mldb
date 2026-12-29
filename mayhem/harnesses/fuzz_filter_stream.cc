// filter_istream over a file whose extension (hence decompressor) is picked by the first input byte.
#include "mldb/vfs/filter_streams.h"
#include <cstdint>
#include <cstddef>
#include <cstdio>
#include <cstdlib>
#include <exception>
#include <string>
#include <unistd.h>
#include <fstream>

using namespace MLDB;

static const char * const EXTS[] = {"", ".gz", ".lz4", ".bz2", ".xz", ".zst", ".snappy"};

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    if (size < 1)
        return -1;
    const char * tmp = getenv("TMPDIR");
    std::string dir = std::string(tmp ? tmp : "/tmp") + "/fuzz_fs_XXXXXX";
    if (!mkdtemp(dir.data()))
        return 0;
    std::string path = dir + "/input" + EXTS[data[0] % (sizeof(EXTS) / sizeof(EXTS[0]))];
    {
        std::ofstream f(path, std::ios::binary);
        f.write((const char *)data + 1, size - 1);
    }
    try {
        filter_istream in(path);
        char buf[4096];
        while (in.read(buf, sizeof(buf)) || in.gcount() > 0) {
            if (in.gcount() == 0) break;
        }
    } catch (const std::exception &) {
    }
    unlink(path.c_str());
    rmdir(dir.c_str());
    return 0;
}
