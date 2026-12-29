# syntax=docker/dockerfile:1.7
#
# Commit-image Dockerfile (SMALL form, PREFERRED) — builds ON TOP of the org C/C++ base
# image (ghcr.io/savantenvs/base). The base already provides debian + clang/llvm +
# libFuzzer/afl++ + the identities + the build-contract ENV, so this only adds the
# per-commit build (built on top of the prebuilt base, rather than building the toolchain in-image).
#
# Build (from the repo root):
#   DOCKER_BUILDKIT=1 docker build -f mayhem/Dockerfile \
#       --build-arg COMMIT=$(git rev-parse HEAD) \
#       [--build-arg SOURCE_DATE_EPOCH=$(date +%s)] \
#       -t mytag .

# The org base, pinned to a fixed DATE-tagged base (YYYYMMDD; shared by all integrations
# minted against it). Use the current dated tag; pin by digest in production: ...base@sha256:<digest>.
FROM ghcr.io/savantenvs/base:20261023

ARG COMMIT
ARG REPO_URL
# SOURCE_DATE_EPOCH stays an ARG (available to build.sh); do NOT bake it as an ENV — an
# empty value breaks clang ("must be a non-negative decimal integer") both here and for
# any in-image rebuild. build.sh unsets it when empty.
ARG SOURCE_DATE_EPOCH

# Sanitizer override: the base exports SANITIZER_FLAGS (ASan+UBSan, halting) as the default.
# To change it for a build (e.g. ASan-only, or add MSan): --build-arg SANITIZER_FLAGS="...".
# Declare it WITHOUT a default (no '='): an undefaulted ARG lets the base ENV flow through to
# build.sh when not passed, and an explicit --build-arg overrides it. (An empty default — `=` —
# would instead shadow the base ENV and silently wipe the sanitizers.)
ARG SANITIZER_FLAGS
# Coverage (optional, off by default): instrument the TEST build to measure how much of the project
# the suite exercises — --build-arg COVERAGE_FLAGS="-fprofile-instr-generate -fcoverage-mapping".
# Empty by default (no effect on the normal oracle build); build.sh appends it to the test build only.
ARG COVERAGE_FLAGS=
# Build parallelism (optional). build.sh falls back to nproc when unset: --build-arg MAYHEM_JOBS=8
ARG MAYHEM_JOBS=

# Extra apt packages (re-pinned to SOURCE_DATE_EPOCH first when set) and the submodule sources that
# upstream's checkout leaves empty (a fork build has no submodules): each is fetched ONCE here from a pinned
# commit into /opt/toolchains/deps/<name>-<ver>/src (SPEC 6.2 item 19); build.sh then runs fully offline.
# mldb's string.cc hard-codes std::locale("en_US.UTF-8") at static init, so that locale must exist.
USER root
RUN [ -n "$SOURCE_DATE_EPOCH" ] && repro-sources-list.sh || true ; \
    apt-get update && apt-get install -yq --no-install-recommends \
      git ca-certificates locales libboost-dev libboost-regex-dev libboost-date-time-dev libboost-system-dev \
      libicu-dev libzstd-dev libsnappy-dev libbz2-dev liblzma-dev zlib1g-dev libre2-dev libboost-test-dev libcatch2-dev zstd lz4 tzdata \
 && sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen && locale-gen \
 && rm -rf /var/lib/apt/lists/*
# name-version|url|commit
SHELL ["/bin/bash", "-c"]
RUN set -e; for spec in \
      "utfcpp-b26a5f7|https://github.com/nemtrif/utfcpp.git|b26a5f718f4f370af1852a0d5c6ae8fa031ba7d0" \
      "concurrentqueue-3e0eac9|https://github.com/mldbai/concurrentqueue.git|3e0eac9b7a611bb8142db82789f307f2f0ad1c33" \
      "highwayhash-419ce24|https://github.com/mldbai/highwayhash.git|419ce24a89a1edf1947243000c825b5f2c9aeabf" ; do \
      IFS='|' read -r name url sha <<<"$spec"; d=/opt/toolchains/deps/$name/src; mkdir -p "$d"; \
      git -C "$d" init -q && git -C "$d" fetch -q --depth 1 "$url" "$sha" && git -C "$d" checkout -q FETCH_HEAD && rm -rf "$d/.git"; \
    done \
 && s=/opt/toolchains/deps/mldb-shim/include/mldb/ext \
 && mkdir -p $s/zstd/lib $s/re2/re2 \
 && ln -s /opt/toolchains/deps/utfcpp-b26a5f7/src $s/utfcpp \
 && ln -s /opt/toolchains/deps/concurrentqueue-3e0eac9/src $s/concurrentqueue \
 && ln -s /opt/toolchains/deps/highwayhash-419ce24/src $s/highwayhash \
 && ln -s /usr/include/zstd.h $s/zstd/lib/zstd.h \
 && for f in re2 stringpiece set filtered_re2; do ln -s /usr/include/re2/$f.h $s/re2/re2/$f.h; done \
 && chmod -R a+rX /opt/toolchains/deps
SHELL ["/bin/sh", "-c"]
USER mayhem

# Source enters from the build CONTEXT (the CI checkout): the FULL repo (incl. .git
# history) is copied to /mayhem as `mayhem`; build.sh builds in place.
USER mayhem
WORKDIR /mayhem
COPY --chown=2000:2000 . /mayhem

# Anything a Dockerfile step materializes into the tree (downloaded fixtures, generated headers,
# vendored deps) MUST be committed or (re)created by build.sh: rlenv's patch grader runs
# `git clean -ffdX` before every graded build, so a gitignored, untracked file is gone by then and
# every honest patch scores zero (SPEC §6.2 item 16; verify-repo.sh checks it).
#
# OPTIONAL compile-cache pre-fill (SPEC §6.2 item 18). Bases minted with /opt/mayhem/ccache/prefill
# run the build under rlenv's pinned ccache, so the patch grader's first (otherwise cold) rebuild is
# warm — this is what keeps large C/C++ targets inside the build time limit. Older bases fall back to
# the plain build; a missing or stale pre-fill only costs a cold cache. Never enable ccache in
# build.sh or via ENV/PATH, and keep the compiler resolving by name (CC=clang) or nothing is cached.
RUN if [ -x /opt/mayhem/ccache/prefill ]; then /opt/mayhem/ccache/prefill bash mayhem/build.sh; \
    else bash mayhem/build.sh; fi

# Run the project's functional tests at build time IF the repo ships them (mayhem/test.sh is
# optional — omit it only when the repo has no tests meaningful for RL). A failing suite fails the
# image build, so the commit image is guaranteed to build AND pass its own tests.
RUN if [ -f mayhem/test.sh ]; then bash mayhem/test.sh; else echo "no mayhem/test.sh — repo ships no functional tests"; fi

LABEL org.opencontainers.image.source="${REPO_URL}" \
      org.opencontainers.image.revision="${COMMIT}" \
      rlenv.tier="commit" \
      rlenv.source_date_epoch="${SOURCE_DATE_EPOCH}" \
      rlenv.user="mayhem"

USER mayhem
WORKDIR /mayhem
