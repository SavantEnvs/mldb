#!/usr/bin/env bash
# mayhem/build.sh — builds the self-contained mldb libraries (sanitized, SanCov) and the libFuzzer harnesses.
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS
SRC=${SRC:-/mayhem}
cd "$SRC"

# upstream's .gitignore ignores any directory named `build`, so `git clean -ffdX` removes these
OUT=$SRC/mayhem/build/fuzz
TOUT=$SRC/mayhem/build/test
# 1) project libs, sanitized + SanCov, DWARF 3
bash mayhem/libs.sh "$OUT" $SANITIZER_FLAGS $DEBUG_FLAGS -fsanitize=fuzzer-no-link

SHIM=/opt/toolchains/deps/mldb-shim/include
LIBS="-Wl,--whole-archive $OUT/libmldb.a -Wl,--no-whole-archive -licuuc -licui18n -licudata -lboost_regex -lboost_date_time -lboost_system -lzstd -lsnappy -lbz2 -llzma -lz -lre2 -ldl -lpthread -lrt"
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c mayhem/lsan_off.cc -o "$OUT/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$OUT/standalone_main.o"

# 2) harnesses: libFuzzer binary + -standalone reproducer
for h in fuzz_decompress fuzz_json fuzz_date fuzz_path_url fuzz_filter_stream fuzz_parse_context fuzz_csv fuzz_tokenize fuzz_boolean_expression fuzz_behavior_domain; do
  $CXX -std=gnu++20 -w $SANITIZER_FLAGS $DEBUG_FLAGS -I"$SHIM" -I"$SRC" -c mayhem/harnesses/$h.cc -o "$OUT/$h.o"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$OUT/$h.o" "$OUT/lsan_off.o" "$OUT/libbehavior.a" $LIBS -o "$SRC/$h"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS "$OUT/$h.o" "$OUT/standalone_main.o" "$OUT/lsan_off.o" "$OUT/libbehavior.a" $LIBS -o "$SRC/$h-standalone"
done

# per-codec decompress targets: one source, -DCODEC picks the codec (see the harness for why)
for c in lz4 bzip2 lzma zstd snappy; do
  h=fuzz_decompress_$c
  $CXX -std=gnu++20 -w $SANITIZER_FLAGS $DEBUG_FLAGS -DCODEC=\"$c\" -I"$SHIM" -I"$SRC" -c mayhem/harnesses/fuzz_decompress_codec.cc -o "$OUT/$h.o"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$OUT/$h.o" "$OUT/lsan_off.o" $LIBS -o "$SRC/$h"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS "$OUT/$h.o" "$OUT/standalone_main.o" "$OUT/lsan_off.o" $LIBS -o "$SRC/$h-standalone"
done

# per-extension filter_istream targets: one source, -DEXT picks the file extension (see the harness for why)
for e in gz lz4 bz2 xz zst snappy plain; do
  h=fuzz_filter_stream_$e
  ext=".$e"; [ "$e" = plain ] && ext=""
  $CXX -std=gnu++20 -w $SANITIZER_FLAGS $DEBUG_FLAGS -DEXT=\"$ext\" -I"$SHIM" -I"$SRC" -c mayhem/harnesses/fuzz_filter_stream_codec.cc -o "$OUT/$h.o"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$OUT/$h.o" "$OUT/lsan_off.o" $LIBS -o "$SRC/$h"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS "$OUT/$h.o" "$OUT/standalone_main.o" "$OUT/lsan_off.o" $LIBS -o "$SRC/$h-standalone"
done

# 3) test oracle: the same libraries with NORMAL flags (no sanitizers) + known-answer selftest
bash mayhem/libs.sh "$TOUT" ${COVERAGE_FLAGS:-}
$CXX -std=gnu++20 -w -O1 ${COVERAGE_FLAGS:-} -I"$SHIM" -I"$SRC" mayhem/selftest.cc \
  -Wl,--whole-archive "$TOUT/libmldb.a" -Wl,--no-whole-archive \
  -licuuc -licui18n -licudata -lboost_regex -lboost_date_time -lboost_system -lzstd -lsnappy -lbz2 -llzma -lz -lre2 -ldl -lpthread -lrt \
  -o "$TOUT/selftest"

# 4) upstream's own tests (list and the reasons for the omissions: mayhem/upstream-tests.txt), same normal-flags libs.
# The library archive goes BEFORE the test object: static-init order follows link order, and the tests register URI
# handlers etc. at static init, which needs the library's registries constructed first (upstream gets that from shared libs).
mkdir -p "$TOUT/ut"
build_ut() {
  src=$1; name=$(echo "${src%_test.cc}" | tr / _)
  main=""; grep -q catch2 "$src" && main="-lCatch2Main -lCatch2"
  $CXX -std=gnu++20 -w -O1 ${COVERAGE_FLAGS:-} -DBOOST_TEST_DYN_LINK -I"$SHIM" -I"$SRC" -I"$SRC/ext" -c "$src" -o "$TOUT/ut/$name.o"
  $CXX ${COVERAGE_FLAGS:-} -Wl,--whole-archive "$TOUT/libmldb.a" -Wl,--no-whole-archive "$TOUT/ut/$name.o" $main \
    -licuuc -licui18n -licudata -lboost_regex -lboost_date_time -lboost_system -lboost_unit_test_framework \
    -lzstd -lsnappy -lbz2 -llzma -lz -lre2 -ldl -lpthread -lrt -o "$TOUT/ut/$name"
}
export -f build_ut; export CXX SHIM SRC TOUT COVERAGE_FLAGS
grep -v -e '^#' -e '^$' mayhem/upstream-tests.txt | cut -d' ' -f1 | xargs -P "$MAYHEM_JOBS" -I{} bash -c 'build_ut {}'
