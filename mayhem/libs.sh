#!/usr/bin/env bash
# Builds the self-contained mldb libraries (arch, base, types, vfs, ...) by hand into one static lib.
# Usage: libs.sh <outdir> <extra clang flags...>
# (The upstream CMake build drags in the whole server and ~40 submodules; these libs need none.)
set -euo pipefail
OUT=$1; shift
FLAGS="$*"
SRC=${SRC:-/mayhem}
SHIM=/opt/toolchains/deps/mldb-shim/include
INC="-I$SHIM -I$SRC -I$SRC/ext -I$SRC/ext/googleurl -I$SRC/ext/cityhash/src"
mkdir -p "$OUT/obj"; OUT=$(cd "$OUT" && pwd)
JOBS=${MAYHEM_JOBS:-$(nproc)}
cd "$SRC"

cxx_srcs="
$(ls arch/{simd_vector,demangle,tick_counter,cpuid,simd,exception,exception_handler,backtrace,format,fslock,gpgpu,environment_static,cpu_info,vm,info,rtti_utils,rt,abort,spinlock,dlopen_mutex,file_functions,wait_on_address,wakeup_fd,thread_specific,simd_vector_avx,gc_lock,shared_gc_lock,exception_hook}.cc)
base/compute_context.cc base/iostream_adaptors.cc ext/highwayhash.cc types/structure_description.cc types/generic_array_description.cc types/generic_atom_description.cc types/exception_description.cc base/parse_context.cc base/thread_pool.cc base/parallel.cc base/optimized_path.cc base/hex_dump.cc
types/string.cc types/value_description.cc types/basic_value_descriptions.cc types/libc_value_descriptions.cc
types/json_parsing.cc types/json_printing.cc types/dtoa_impl.cc types/meta_value_description.cc
types/distribution_description.cc types/any.cc
types/date.cc types/localdate.cc types/url.cc types/periodic_utils.cc types/regex.cc
types/periodic_utils_value_descriptions.cc types/path.cc types/annotated_exception.cc
ext/jsoncpp/json_reader.cpp ext/jsoncpp/json_writer.cpp ext/jsoncpp/json_value.cpp
utils/csv.cc utils/json_utils.cc utils/string_functions.cc
sql/tokenize.cc sql/cell_value.cc sql/interval.cc
types/db/compact_size_types.cc types/db/nested_archive.cc types/db/portable_iarchive.cc types/db/portable_oarchive.cc types/db/file_read_buffer.cc
vfs/fs_utils.cc vfs/filter_streams.cc vfs/compressor.cc vfs/exception_ptr.cc vfs/libdb_init.cc
vfs/gzip.cc vfs/bzip2.cc vfs/lzma.cc vfs/zstandard.cc vfs/snappy.cc vfs/lz4.cc
ext/cityhash/src/city.cc
$(ls ext/googleurl/src/{gurl,url_canon_etc,url_parse_file,url_canon_mailtourl,url_canon_icu,url_canon_fileurl,url_canon_pathurl,url_parse,url_canon_host,url_canon_relative,url_canon_ip,url_util,url_canon_filesystemurl,url_canon_internal,url_canon_stdurl,url_canon_path,url_canon_query}.cc) ext/googleurl/base/string16.cc
"
# plugins/behavior: the boolean expression parser and its behavior-domain dependencies. Not whole-archived (see below):
# the domain classes reference engine code that the boolean expression parser never reaches.
behavior_srcs="$(ls plugins/behavior/*.cc)"
c_srcs="types/dtoa.c ext/lz4/lz4.c ext/lz4/lz4hc.c ext/lz4/lz4frame.c ext/xxhash/xxhash.c"
HH=/opt/toolchains/deps/highwayhash-419ce24/src  # pinned in mayhem/Dockerfile
EXTRA_SRCS="$(ls $HH/highwayhash/{sip_hash,hh_portable,arch_specific,instruction_sets,nanobenchmark,os_specific,c_bindings,hh_avx2,hh_sse41}.cc)"

compile() {
  src=$1; o="$OUT/obj/$(echo "$src" | tr / _).o"
  case "$src" in
    *.c) cc="${CC:-clang} -std=gnu11" ;;
    *) cc="${CXX:-clang++} -std=gnu++20 -fpermissive" ;;
  esac
  extra=""
  case "$src" in
    arch/simd_vector_avx.cc) extra="-mavx" ;;
    */hh_avx2.cc) extra="-mavx2 -I$HH" ;;
    */hh_sse41.cc) extra="-msse4.1 -I$HH" ;;
    ext/googleurl/*) extra="-Duint64=uint64_t" ;;
    # lz4.c:1113 computes (const BYTE*)dictStart + dictSize with dictStart == NULL, dictSize == 0 on every
    # LZ4_decompress_safe call: UBSan pointer-overflow "applying zero offset to null pointer", benign (vendored code)
    ext/lz4/*) extra="-I$SRC/ext/xxhash -fno-sanitize=pointer-overflow" ;;
    # memcpy(dst, nullptr, 0) on an empty stream buffer: benign libc UB (nonnull-attribute) hit by every empty input file
    base/iostream_adaptors.cc) extra="-fno-sanitize=nonnull-attribute" ;;
    # same class: after the end mark setCur(FINISHED, nullptr, 0) leaves cur == nullptr, and the copy loop then calls
    # memcpy(nullptr, data, 0) before it throws "Extra data after finished" (lz4.cc:498)
    vfs/lz4.cc) extra="-fno-sanitize=nonnull-attribute" ;;
    ext/highwayhash.cc|$HH/*) extra="-I$HH" ;;
  esac
  # -O1: the project is sanitized, but path.cc and friends are unusably slow at -O0
  $cc -w -O1 $FLAGS $extra $INC -c "$src" -o "$o"
}
export -f compile; export OUT FLAGS INC CC CXX HH SRC
printf '%s\n' $cxx_srcs $behavior_srcs $c_srcs $EXTRA_SRCS | xargs -P "$JOBS" -I{} bash -c 'compile {}'
rm -f "$OUT/libmldb.a"
# Static-init order matters: vfs/compressor.cc and filter_streams.cc hold the global registries that the
# codec TUs register into from their own static initializers, so their objects must come first in the archive
# (init order follows link order; upstream gets this from the shared-library link order).
first="$OUT/obj/vfs_compressor.cc.o $OUT/obj/vfs_filter_streams.cc.o"
rest=$(ls "$OUT"/obj/*.o | grep -v -e vfs_compressor.cc.o -e vfs_filter_streams.cc.o -e '/plugins_behavior_')
ar rcs "$OUT/libmldb.a" $first $rest
# behavior objects go in their own archive, linked WITHOUT --whole-archive so only the members a target needs are pulled
rm -f "$OUT/libbehavior.a"
ar rcs "$OUT/libbehavior.a" "$OUT"/obj/plugins_behavior_*.o
