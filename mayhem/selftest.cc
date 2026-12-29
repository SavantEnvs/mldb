// Known-answer functional checks for the mldb libraries the fuzz targets cover (built with normal flags).
// Prints one "PASS name" / "FAIL name" line per check; mayhem/test.sh counts them.
#include "mldb/vfs/compressor.h"
#include "mldb/ext/jsoncpp/json.h"
#include "mldb/types/date.h"
#include "mldb/types/path.h"
#include "mldb/types/string.h"
#include "mldb/types/url.h"
#include "mldb/base/parse_context.h"
#include "mldb/utils/csv.h"
#include <iostream>
#include <memory>
#include <string>
#include <exception>

using namespace MLDB;

static void check(const char * name, bool ok)
{
    std::cout << (ok ? "PASS " : "FAIL ") << name << std::endl;
}

static std::string decompress(const std::string & codec, const std::string & in)
{
    std::unique_ptr<Decompressor> d(Decompressor::create(codec));
    std::string out;
    auto onData = [&] (const char * p, size_t n) { out.append(p, n); return n; };
    d->decompress(in.data(), in.size(), onData);
    d->finish(onData);
    return out;
}

static std::string compress(const std::string & codec, const std::string & in)
{
    std::unique_ptr<Compressor> c(Compressor::create(codec, -1));
    std::string out;
    auto onData = [&] (const char * p, size_t n) { out.append(p, n); return n; };
    c->compress(in.data(), in.size(), onData);
    c->finish(onData);
    return out;
}

int main()
{
    try {
        static const unsigned char gz[] = {0x1f,0x8b,0x8,0x0,0x0,0x0,0x0,0x0,0x2,0xff,0xcb,0x48,0xcd,0xc9,0xc9,0x57,0xc8,0xcd,0x49,0x49,0xe2,0x2,0x0,0x5b,0x8f,0x8d,0x19,0xb,0x0,0x0,0x0};
        check("gzip-known-answer", decompress("gzip", std::string((const char *)gz, sizeof(gz))) == "hello mldb\n");
        std::string text;
        for (int i = 0; i < 200; ++i) text += "line " + std::to_string(i) + " of the test text\n";
        for (const char * codec: {"gzip", "lz4", "bzip2", "lzma", "zstd"})
            check((std::string("roundtrip-") + codec).c_str(), decompress(codec, compress(codec, text)) == text);
        // snappy: a raw block is varint(len) + literal tag ((len-1)<<2) + bytes. The decoder must read it; the
        // compressor's output must start with the same block. (A full compress->decompress round trip does not
        // work: SnappyCompressor::compress hands onData buf.size() - written bytes, i.e. MaxCompressedLength,
        // not bytesDone, so the output carries trailing garbage and RawUncompress rejects it. Upstream bug.)
        const std::string block("\x05\x10hello", 7);
        check("snappy-known-answer", decompress("snappy", block) == "hello");
        check("snappy-compress-prefix", compress("snappy", "hello").compare(0, 7, block) == 0);
    } catch (const std::exception & exc) {
        std::cout << "FAIL compression-exception " << exc.what() << std::endl;
    }
    try {
        check("date-iso8601", Date::parseIso8601DateTime("2015-01-01T00:00:00Z").secondsSinceEpoch() == 1420070400.0);
        check("date-default-utc", Date::parseDefaultUtc("1970-01-02 00:00:00").secondsSinceEpoch() == 86400.0);
    } catch (const std::exception & exc) {
        std::cout << "FAIL date-exception " << exc.what() << std::endl;
    }
    try {
        Path p = Path::parse("a.b.c");
        check("path-size", p.size() == 3);
        check("path-roundtrip", p.toUtf8String() == "a.b.c");
        check("path-element", p[1].toUtf8String() == "b");
        Utf8String u("h\xc3\xa9llo");
        size_t n = 0;
        for (char32_t c: u) { (void)c; ++n; }
        check("utf8-codepoints", n == 5);
    } catch (const std::exception & exc) {
        std::cout << "FAIL path-exception " << exc.what() << std::endl;
    }
    try {
        Json::Value v;
        Json::Reader reader;
        check("json-parse", reader.parse("{\"a\":[1,2,3],\"b\":\"x\"}", v));
        check("json-value", v["a"][1].asInt() == 2 && v["b"].asString() == "x");
        check("json-invalid", !Json::Reader().parse("{\"a\":", v));
    } catch (const std::exception & exc) {
        std::cout << "FAIL json-exception " << exc.what() << std::endl;
    }
    try {
        Url url("HTTP://Example.COM/a/b?q=1");
        check("url-canonical", url.toString() == "http://example.com/a/b?q=1");
    } catch (const std::exception & exc) {
        std::cout << "FAIL url-exception " << exc.what() << std::endl;
    }
    try {
        const std::string text = "123 -4.5e1 a,\"b,c\",d\n";
        ParseContext ctx("t", text.data(), text.size());
        check("parsecontext-int", ctx.expect_int() == 123);
        ctx.skip_whitespace();
        check("parsecontext-double", ctx.expect_double() == -45.0);
        ctx.skip_whitespace();
        auto row = expect_csv_row(ctx);
        check("csv-row", row == std::vector<std::string>({"a", "b,c", "d"}));
    } catch (const std::exception & exc) {
        std::cout << "FAIL parse-exception " << exc.what() << std::endl;
    }
    return 0;
}
