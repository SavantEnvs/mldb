// JSON parsing: jsoncpp Json::Reader, and mldb's streaming expectJson over a ParseContext; re-print the result.
#include "mldb/ext/jsoncpp/json.h"
#include "mldb/types/json_parsing.h"
#include "mldb/types/json_printing.h"
#include <cstdint>
#include <cstddef>
#include <exception>
#include <string>

using namespace MLDB;

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    std::string s((const char *)data, size);
    try {
        Json::Reader reader;
        Json::Value v;
        if (reader.parse(s, v))
            (void)v.toString();
    } catch (const std::exception &) {
    }
    try {
        StringJsonParsingContext ctx(s.data(), s.size(), "fuzz");
        Json::Value v = ctx.expectJson();
        (void)v.toStringNoNewLine();
    } catch (const std::exception &) {
    }
    return 0;
}
