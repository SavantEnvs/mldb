// Path / PathElement / Utf8String / Url parsing. First byte picks the parser.
#include "mldb/types/path.h"
#include "mldb/types/string.h"
#include "mldb/types/url.h"
#include <cstdint>
#include <cstddef>
#include <exception>
#include <string>

using namespace MLDB;

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    if (size < 1)
        return -1;
    int which = data[0] % 4;
    const char * p = (const char *)data + 1;
    size_t len = size - 1;
    try {
        switch (which) {
        case 0: {
            Path path = Path::parse(p, len);
            size_t n = 0;
            for (auto && el: path) n += el.toUtf8String().rawLength();
            (void)path.toUtf8String();
            (void)n;
            break;
        }
        case 1: {
            PathElement el = PathElement::parse(p, len);
            (void)el.toUtf8String();
            break;
        }
        case 2: {
            Utf8String u(p, len, true);
            size_t n = 0;
            for (char32_t c: u) n += c;
            (void)n;
            break;
        }
        case 3: {
            Url url(std::string(p, len));
            if (url.valid())
                (void)url.toString();
            break;
        }
        }
    } catch (const std::exception &) {
    }
    return 0;
}
