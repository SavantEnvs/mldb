// filter_istream over a scratch file named input<EXT>; the extension picks the decompressor (EXT "" = plain file).
// The whole input is the file. Compiled once per extension (-DEXT=\".gz\" ...) into fuzz_filter_stream_<ext>:
// the mixed fuzz_filter_stream is dominated by the gzip header overflow (GzipHeaderReader::process, vfs/gzip.cc:218),
// which aborts the process and starves the other extensions, so gzip gets its own target and so does each codec.
// Nothing is filtered: every input is run.
#include "mldb/vfs/filter_streams.h"
#include <cstdint>
#include <cstddef>
#include <cstdlib>
#include <exception>
#include <fstream>
#include <string>
#include <unistd.h>

#ifndef EXT
#error "compile with -DEXT=\"<file extension, or empty>\""
#endif

using namespace MLDB;

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    const char * tmp = getenv("TMPDIR");
    std::string dir = std::string(tmp ? tmp : "/tmp") + "/fuzz_fs_XXXXXX";
    if (!mkdtemp(dir.data()))
        return 0;
    std::string path = dir + "/input" + EXT;
    {
        std::ofstream f(path, std::ios::binary);
        f.write((const char *)data, size);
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
