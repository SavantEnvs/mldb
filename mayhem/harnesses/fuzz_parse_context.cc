// ParseContext (the tokenizer under mldb's text parsers). Byte 0 picks the source (memory / istream with a tiny
// chunk size, which exercises the buffer-refill paths); byte 1 picks the primitive; the rest is the text.
#include "mldb/base/parse_context.h"
#include "mldb/types/string.h"
#include <cstdint>
#include <cstddef>
#include <exception>
#include <sstream>
#include <string>

using namespace MLDB;

static void run(ParseContext & ctx, int which)
{
    for (int i = 0; i < 64 && !ctx.eof(); ++i) {
        std::string s;
        switch ((which + i) % 11) {
        case 0: { int v; ctx.match_int(v); break; }
        case 1: { unsigned long long v; ctx.match_unsigned_long_long(v); break; }
        case 2: { double v; ctx.match_double(v); break; }
        case 3: { float v; ctx.match_float(v); break; }
        case 4: ctx.match_text(s, ",;\n"); break;
        case 5: ctx.match_line(s); break;
        case 6: ctx.skip_whitespace(); break;
        case 7: ctx.match_literal("true"); ctx.match_test_icase("null"); break;
        case 8: { int v; ctx.match_hex4(v); break; }
        case 9: (void)ctx.expect_utf8_code_point(); break;
        case 10: { long long v; ctx.match_long_long(v); ++ctx; break; }
        }
        (void)ctx.where();
    }
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    if (size < 2)
        return -1;
    int source = data[0] & 1, which = data[1];
    const char * p = (const char *)data + 2;
    size_t len = size - 2;
    try {
        if (source == 0) {
            ParseContext ctx("fuzz", p, len);
            run(ctx, which);
            ctx.expect_eof();
        }
        else {
            std::istringstream in(std::string(p, len));
            ParseContext ctx("fuzz", in, 1, 1, 8);
            run(ctx, which);
            ctx.expect_eof();
        }
    } catch (const std::exception &) {
    }
    return 0;
}
