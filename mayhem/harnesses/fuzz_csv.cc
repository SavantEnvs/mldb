// CSV reader (utils/csv.cc) over ParseContext. Byte 0 picks the separator, byte 1 the expected column count.
#include "mldb/utils/csv.h"
#include "mldb/base/parse_context.h"
#include <cstdint>
#include <cstddef>
#include <exception>
#include <string>

using namespace MLDB;

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    if (size < 2)
        return -1;
    static const char SEPS[] = {',', ';', '\t', '|'};
    char sep = SEPS[data[0] % 4];
    int len = (int)(data[1] % 8) - 1;   // -1 = any number of columns
    try {
        ParseContext ctx("fuzz", (const char *)data + 2, size - 2);
        for (int i = 0; i < 256 && !ctx.eof(); ++i) {
            auto row = expect_csv_row(ctx, len, sep);
            for (auto & f: row) (void)csv_escape(f);
        }
    } catch (const std::exception &) {
    }
    return 0;
}
