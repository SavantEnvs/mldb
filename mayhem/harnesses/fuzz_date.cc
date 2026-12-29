// Date parsers. First byte picks the parser; for the format-taking ones the input is
// "<date>\n<format>" (a missing newline means an empty format).
#include "mldb/types/date.h"
#include <cstdint>
#include <cstddef>
#include <exception>
#include <string>

using namespace MLDB;

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    if (size < 1)
        return -1;
    int which = data[0] % 6;
    std::string s((const char *)data + 1, size - 1);
    std::string fmt;
    auto nl = s.find('\n');
    if (nl != std::string::npos) {
        fmt = s.substr(nl + 1);
        s.resize(nl);
    }
    try {
        switch (which) {
        case 0: (void)Date::parseDefaultUtc(s); break;
        case 1: (void)Date::parseIso8601DateTime(s); break;
        case 2: (void)Date::parseIso8601(s); break;
        case 3: (void)Date::parseSecondsSinceEpoch(s); break;
        case 4: (void)Date::parse(s, fmt); break;
        case 5: (void)Date::parse_date_time(s, fmt, fmt); break;
        }
    } catch (const std::exception &) {
    }
    return 0;
}
