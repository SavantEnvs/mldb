// MappedBehaviorDomain: the binary behavior-file reader (plugins/behavior/mapped_behavior_domain.cc). The input is
// written to a scratch file and opened with the domain's own file constructor, then the read API is walked.
#include "mldb/plugins/behavior/mapped_behavior_domain.h"
#include <cstdint>
#include <cstddef>
#include <cstdlib>
#include <exception>
#include <fstream>
#include <string>
#include <unistd.h>

using namespace MLDB;

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    const char * tmp = getenv("TMPDIR");
    std::string dir = std::string(tmp ? tmp : "/tmp") + "/fuzz_bd_XXXXXX";
    if (!mkdtemp(dir.data()))
        return 0;
    std::string path = dir + "/input.beh";
    {
        std::ofstream f(path, std::ios::binary);
        f.write((const char *)data, size);
    }
    try {
        MappedBehaviorDomain dom(path);
        size_t n = 0;
        for (auto sh: dom.allSubjectHashes()) {
            dom.getSubjectId(sh);
            dom.getSubjectBehaviorCounts(sh);
            if (++n >= 64) break;
        }
        n = 0;
        for (auto bh: dom.allBehaviorHashes()) {
            dom.getBehaviorId(bh);
            dom.getBehaviorSubjectCount(bh);
            if (++n >= 64) break;
        }
        dom.subjectCount();
        dom.behaviorCount();
    } catch (const std::exception &) {
    }
    unlink(path.c_str());
    rmdir(dir.c_str());
    return 0;
}
