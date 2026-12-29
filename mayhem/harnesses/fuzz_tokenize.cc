// sql/tokenize.cc: tokenize() with split and quote characters taken from the first two input bytes, text from the rest.
#include "mldb/sql/tokenize.h"
#include "mldb/base/parse_context.h"
#include <cstdint>
#include <cstddef>
#include <exception>
#include <string>
#include <unordered_map>

using namespace MLDB;

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    if (size < 2)
        return -1;
    std::string text((const char *)data + 2, size - 2);
    try {
        TokenizeOptions options;
        options.splitchar = Utf8String(std::string(1, (char)data[0]), true);
        options.quotechar = Utf8String(std::string(1, (char)data[1]), true);
        ParseContext context("fuzz", text.data(), text.data() + text.size());
        std::unordered_map<Utf8String, int> bag;
        tokenize(bag, context, options);
    } catch (const std::exception &) {
    }
    return 0;
}
