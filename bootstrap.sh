#!/usr/bin/env bash
# One-command casual-dev bootstrap for the servirtium-vcr monorepo.
#
# Ensures the Aether toolchain (`ae`) and the build runner (`aeb`) are present
# and recent enough, then runs `aeb` to build libservirtium_vcr, the Go
# binding, and the up_poke_down demo.
#
# The toolchains are installed via their canonical remote installers — they
# work from a bare clone (no sibling checkouts), install released builds to a
# user prefix, run no tests, build no contrib:
#     aether: https://raw.githubusercontent.com/aether-lang-dev/aether/main/get.sh
#     aeb:    https://raw.githubusercontent.com/aether-lang-dev/aeb/main/install.sh
#
# Idempotent: a no-op for the toolchain when `ae`/`aeb` are already good.
# Requires `curl` to install them; no build-from-source fallback.
#
# Env overrides:
#   PREFIX        install prefix                 (default: $HOME/.local; no sudo)
#   AETHER_REF    ae tag/branch/SHA to install   (default: $AE_FETCH below)
#   AEB_REF       aeb tag/branch/SHA to install  (default: v0.353)
#   MIN_AE        minimum acceptable ae version  (default: $AE_PIN below)
#   AEB_TIMEOUT   passed through to aeb (seconds)  (optional)
# Extra args pass through to `aeb` (e.g. ./bootstrap.sh .tests.ae).
set -euo pipefail

# ---- Aether pin: ONE number, deliberately.
#
# This used to be two numbers on two clocks (the aeb repo's
# AETHER_PIN / AETHER_FETCH pattern): a FLOOR at the oldest ae that could
# compile libservirtium_vcr, and a KNOWN-GOOD release to fetch when the floor was not
# met. That is the more permissive design, and we have collapsed it on purpose.
#
#   AE_PIN == AE_FETCH == the one Aether this repo is VERIFIED against.
#
# Why the change. The old floor (0.413.0, the release that moved base64_decode
# into std.encoding) was the last point at which anyone could name a primitive
# libservirtium_vcr needs. It was never the oldest ae that actually WORKS here — it
# was the oldest nobody had disproved. Every sweep this repo has ever published
# ran on AE_FETCH, so a permissive floor advertised support for ~250 releases
# that nothing verifies, and handed anyone sitting in that range a toolchain
# combination we have never built.
#
# It also removes a failure mode that is genuinely nasty rather than merely
# untested: `ae` and `aetherc` are separate binaries and aetherc does the
# codegen, so a box can end up mixing versions (see the AE_FETCH note below —
# it cost an afternoon). One number means "install exactly this", and the
# split cannot arise from following our own instructions.
#
# Cost, stated honestly: a user with a perfectly good ae 0.650 on PATH now
# gets a fetch they did not strictly need. That is the trade — a fetch is
# cheap, and "supported" now means "tested".
#
# Move BOTH numbers together, after a successful build+test on the new release
# (libservirtium_vcr + core_tests + the language sweep). A newer number is not
# automatically better; it is another thing to have tested. Aether cuts
# releases fast — do not chase HEAD by hand.
# 2026-11-21: ae 0.933.0 -> 0.934.0, a FLOOR move for the release leaf (aeb stays
# v0.351). Aether 0.934.0 (aether#3799) makes `ae build --emit=staticlib` archive
# the modules' @source C files and the --extra files, so release/swift-bundle.sh no
# longer compiles QuickJS and the string bridge itself and adds them with zig ar;
# it needs that, so the release leaf cannot run on 0.933.0. The core library's own
# floor stays 0.916.0. Evidence: on cachyos, core/embed.ae as a static archive for
# x86_64-linux-musl has 15 undefined qjs_* symbols with the released 0.931.0 and 0
# with the released 0.934.0 (asks/aether-staticlib-omits-source-files.md, RESOLVED).
# 2026-11-21: ae 0.931.0 -> 0.933.0, tracking-only, no new primitive needed (the
# floor stays 0.916.0; aeb stays v0.351). 0.932.0 and 0.933.0 change no stdlib
# file; the compiler change is the actor-local scoping fix.
# 2026-11-20: ae 0.927.0 -> 0.931.0 and aeb v0.344 -> v0.351. The ae move is
# tracking-only (no new primitive needed, the floor stays 0.916.0). The aeb move
# is REQUIRED: v0.344's own tools (for example topo-sort.ae and scan-ae-files.ae)
# no longer compile on 0.931.0 (E0202, a ptr given to a string parameter), so no
# aeb older than v0.347 runs here, and v0.351 is the first release with
# phpunit_phar_sha256, which the php leaf uses. Verified on the released 0.931.0
# with the tagged aeb v0.351 (get.sh into a private prefix) on Linux x86_64.
# 2026-11-20: ae 0.912.0 -> 0.927.0, REQUIRED: core/bru.ae and core/vcr.ae no
# longer compile on 0.912.0's successors. Aether 0.916.0 removed
# contrib.quickjs's set_time_limit (the deadline is now an absolute time the host
# sets with set_deadline_ns on quickjs.now_ns()'s clock) and made
# quickjs.to_string return (string, error); bru.ae now arms a deadline before each
# eval and call, which keeps the old per-entry 30 s budget, and handles the
# error. And std.http declares http_request_body_length -> long (it was int);
# vcr.ae's own extern for it conflicted in the generated C, so it now calls
# http.request_body_length. Neither spelling works across 0.916, so the real
# floor is 0.916.0, the first release with the new quickjs API; 0.927.0 is the
# latest published release and the one the full suite ran on, and this repo
# pins one number, so AE_PIN == AE_FETCH == 0.927.0. aeb stays v0.344: the run
# used an aeb built from main (b46c17a, run with AETHER= pointing at 0.927.0),
# not the v0.344 tag.
# 2026-11-12: Aether 0.912.0 for the alpha.16 XML work. Validation scope:
# pure-Aether nodes and Python; other SDK/platform lanes remain separate.
# 2026-11-08: ae 0.897.0 -> 0.898.0 and aeb v0.343 -> v0.344, REQUIRED
# on FreeBSD: older Aether spawned `sh -c -- CMD` (FreeBSD's sh runs a command
# named `--`), its FreeBSD release had no regex engine, and serve_file double-
# sent responses (aether#3624). aeb v0.344 is the first aeb built with 0.898.0.
# Linux/macOS behaviour is unchanged.
# 2026-11-08: aeb v0.340 -> v0.343, REQUIRED: janet/.tests.ae now
# uses aeb's Janet SDK (lib/janet, first released in v0.343) instead of a
# hand-rolled shell step. Aether unchanged at 0.897.0 (v0.343 pins its own
# AETHER_PIN to the 0.860.0 floor; the on-PATH 0.897.0 compiles the programs).
# 2026-11-07: ae 0.878.0 -> 0.897.0, for std.json's `pretty` (first
# released in 0.897.0, aether #3620), which the opt-in `pretty_json` recording
# option calls at tape-write time. Evidence-based floor: core/vcr.ae does not
# compile on older ae. aeb unchanged (see the VERIFIED line in the commit).
# 2026-11-04: ae 0.860.0 -> 0.878.0, for std.xml's `pretty` (first
# released in 0.878.0), which the opt-in `pretty_xml` recording option calls at
# tape-write time. Evidence-based floor: core/vcr.ae does not compile on older
# ae. aeb stays v0.340 (no aeb change needed for this feature; see the
# VERIFIED line in the commit message for what ran on 0.878).
# 2026-10-30: aeb v0.339 -> v0.340. Pure aeb release bump — Aether
# stays 0.860.0 (v0.340 pins its own AETHER_PIN/AETHER_FETCH to 0.860.0, the ae
# we already run, so std-regen and the on-PATH program compile are unchanged) and
# it also carries the bundle install.sh fix that copies the pin files on upgrade.
# No lockstep, no binding sweep: no std/ABI change, so our substitute/TLS/etc.
# surface is untouched. VERIFIED here on 0.860 + v0.340: core build (.so,
# set_tls_pem resolved) + go/rust/core-tls + the core substitute/record-scrub
# probes.
# 2026-10-29: ae 0.855.0 -> 0.860.0 / aeb v0.338 -> v0.339, for the
# in-memory TLS PEM feature (std.http's server_set_tls_pem, aether #3362) and the
# RSA/P-384/P-521/Ed25519 key support + set-time cert validation (#3326/#3328).
# UNLIKE the 0.855 bump, aeb did NOT need to move in lockstep: 0.860 std adds no
# new extern-param attribute vs 0.855 (@heap/@fresh/@c_import were already there),
# so aeb v0.339's cached 0.855 aetherc regenerates 0.860 std fine, and the program
# is compiled by the 0.860 on PATH (AETHER_PIN is aeb's own-orchestrator FLOOR,
# not a cap). v0.339 is just the current aeb release. VERIFIED here on 0.860 +
# v0.339: core build (1.6MB .so, set_tls_pem resolved) + go/rust/core-tls 1/1 +
# .NET 28/28 (incl the in-memory-PEM no-key-on-disk test) + python/zig/java/
# elixir/lua. 0.860 is a published release.
# 2026-10-28: ae 0.849.0 -> 0.855.0 / aeb v0.337 -> v0.338, for the
# HTTPS-listener feature (std.http's server_set_tls). The bump was BLOCKED until
# aeb v0.338: Aether 0.854/0.855 added the extern-param ownership attributes
# @frees/@moves (the #1300 use-after-free work) and 0.855's std USES them, but
# aeb <= v0.337 regenerated std with a cached 0.840 aetherc that rejects @frees
# (error[E0100] unknown extern-param attribute). aeb v0.338 raises its own
# AETHER_PIN/AETHER_FETCH to 0.855.0, so its std-regen parses the new attributes.
# VERIFIED here on 0.855 + v0.338: core build (840KB .so) + go/rust .tests.ae
# 1/1 + release/.version.ae pins pass; aetherc AETHER_WEAK_DEF markers present
# (=5). 0.855 is a PUBLISHED release (unlike the 0.849 pin it replaces, which was
# pinned ahead of publication).
# 2026-10-26: pinned ae 0.849.0 ahead of publication for the HTTP monitor API
# (replaces the removed server_on_start hook); superseded by the 0.855 bump above.
# 2026-10-24: aeb v0.337 adds env() support to aether.program_test;
# diagnostics and release-verifier tests now use that SDK runner. ae stays 0.841.0.
# 2026-10-23: aeb v0.334 -> v0.335 (skips dependents of a failed node;
# the sequential loop runs deps first). ae stays 0.841.0.
# 2026-10-23 (later): bumped to the verified pair 0.841.0 / aeb v0.334. ae 0.841
# makes `--emit=lib` REJECT a net/fs/os/extern import without a matching
# `--with=<cap>` — a non-issue here because core/.build.ae already declares
# caps("fs,net,extern"), which aeb's shared_lib forwards as --with=fs,net,extern.
# aeb v0.334 (its AETHER_PIN is still 0.840 — a FLOOR for aeb's own sources, not a
# cap on what it runs; anything newer on PATH is accepted). VERIFIED here on
# 0.841 + v0.334: core build (622KB .so) + go/rust .tests.ae 1/1 + release/
# .version.ae pins pass; aetherc AETHER_WEAK_DEF markers present (=5).
# 2026-10-23 (earlier): the verified pair was 0.840.0 / aeb v0.333 (tracks the
# selenium sibling, which moved 0.838/v0.330 -> 0.839/v0.332 -> 0.840/v0.333).
# The C ABI stays char* (-> ptr + vcr_embed_dup), still clean on 0.841 (see the
# AGENTS.md note on the 0.819 string-handle trap).
# 2026-10-21 (kept): 0.838 enabled distinct musl ae-add packages (aether#3073,
# aeb#17) and enforces unique short export names — the libc-aware release floor
# is still 0.838.0, which 0.840 satisfies.
# 2026-11-22: ae 0.934.0 -> 0.935.0, a tracking-only bump, no new primitive
# needed. The generated C of the core and its tests is the same on 0.934.0 and
# 0.935.0 apart from the contrib.quickjs module's own ABI change (strings by
# length), which only C that calls qjs_* directly would feel; this repo calls
# the module's Aether functions. aeb unchanged (v0.351).
# 2026-11-22: ae 0.935.0 -> 0.936.0, a tracking-only bump, no new primitive
# needed. aeb unchanged (v0.351).
# 2026-11-23: ae 0.936.0 -> 0.939.0, a FLOOR move: record mode pairs each
# client connection with an upstream connection of its own through
# std.http.client's pinned pools (client.pool_new_pinned, http.request_conn_id,
# http.server_on_conn_close; aether#3851), which 0.939.0 is the first to have.
# NTLM and Negotiate record correctly only with it (pre-recorded/ntlm). aeb
# unchanged (v0.351).
# 2026-11-24: ae 0.939.0 -> 0.941.0, a tracking-only bump, no new primitive
# needed. 0.940.0 (std.http client retries only idempotent methods after a
# failed read, new client error wording, tcp.listen backlog SOMAXCONN) and
# 0.941.0 (account trip fix) forced no change here. aeb unchanged (v0.351).
# 2026-11-25: ae 0.941.0 -> 0.945.0, a tracking-only bump, no new primitive
# needed. 0.942.0-0.945.0 are performance only (runtime actor batching, inline
# std.math scalars, inline slice-view release); no language or stdlib change.
# Verified on the released 0.945.0 with aeb v0.351: cachyos core_tests plus the
# python, go, javascript, ruby, php, lua and rust leaves exit 0; ghostbsd (FreeBSD
# 15.1) go and python exit 0 and core_tests passes but for test_vcr_content_encoding_kept
# and test_vcr_rewrite_upstream_base ("zlib unavailable", identical on 0.941.0 there).
# aeb unchanged (v0.351).
# 2026-11-25: ae 0.944.0 -> 0.945.0, a tracking-only bump, no new primitive needed.
# 0.945.0 (#3874) links a zig *-macos-none library as a Mach-O dylib itself
# (-install_name @rpath/<-o leaf>, minimum macOS 13.0), so release/build.sh's zig
# shim lost its macOS half and core/.build.ae names the macOS output
# libservirtium_vcr.dylib. The typechecker fixes (E0301 etc.) forced no source change.
# Verified on the released 0.945.0 with aeb v0.351: aarch64-macos and x86_64-macos
# dylibs cross-built from Linux (cachyos) have id @rpath/libservirtium_vcr.dylib and
# minos 13.0 and pass release/artifacts.ae's check_link_identity; cachyos core_tests,
# python, go, javascript, ruby exit 0; ghostbsd go and python exit 0 and core_tests
# fails only the two "zlib unavailable" cases that also fail on 0.941.0 and 0.944.0.
# aeb unchanged (v0.351).
# 2026-11-25: ae 0.945.0 -> 0.946.0, a tracking-only bump, no new primitive needed and no
# source change. Verified on the released 0.946.0 with aeb v0.351-era dev build on cachyos
# (Linux x86_64): core_tests plus the python, go, javascript and ruby leaves exit 0. No release
# cut: only the pins moved.
# 2026-11-28: ae 0.946.0 -> 0.949.0, a tracking-only bump, no new primitive needed. The one
# source change is migrating string.to_double -> string.to_float (integration/climate_interop),
# since 0.948.0 made to_float 64-bit strtod. Verified on the released 0.949.0 (aeb as installed): cachyos core_tests (61/61), python, go, javascript and ruby leaves pass; ghostbsd go passes and core_tests passes 59/61, the two failures being the "zlib unavailable" cases that also failed on 0.941.0 and 0.944.0. No release cut: only the pins moved.
# 2026-11-28: ae 0.949.0 -> 0.950.0, a tracking-only bump, no new primitive needed and no
# source change. 0.950.0's FreeBSD release links FreeBSD base's OpenSSL and zlib (every
# earlier FreeBSD release shipped std.zlib as its stub), which is what the two ghostbsd
# "zlib unavailable" core_tests failures were. Verified on ghostbsd with the released
# 0.950.0: both zlib cases now pass; core_tests ran 60/61, the one failure a build of
# test_vcr_stable_order that stopped with no compiler error while the ssh session dropped,
# and that test rebuilt and run alone passes all 8 cases. The Linux, macOS and Windows
# releases are as 0.949.0. No release cut: only the pins moved.
# 2026-11-28: ae 0.950.0 -> 0.951.0, a tracking-only bump, no new primitive needed and no
# source change. 0.951.0 only adds contrib.xmp setters (interpolation, stereo separation). Verified
# on the released 0.951.0 (aeb as installed): ae-x64 core_tests ran 60/61 under heavy host load, the
# one failure test_vcr_bru_upstream ("InternalError: interrupted" in the QuickJS ohm-js specs, a
# wall-clock interrupt), which fails identically on 0.949.0 there and passes on ghostbsd with 0.951.0.
# The other language leaves were not re-run. No release cut: only the pins moved.
# 2026-12-01: ae 0.951.0 -> 0.958.0, a tracking-only bump, no new primitive needed and no
# source change. 0.958.0 makes a typed declaration of a module-level slice var's name in a
# function store into the global. Verified on the released 0.958.0 (aeb as installed): ghostbsd
# core_tests 61/62 in the run, the one failure test_vcr_license_notice a build that stopped
# with no compiler error; rebuilt and run alone it passes. Cut as v2.0.0-alpha.22.
# 2026-12-05: ae 0.958.0 -> 0.967.0 with aeb v0.350 -> v0.351 (v0.351's own floor is 0.967.0, so
# both move together). 0.967.0 moved the legacy hashes out of std into aether-extra-cryptography and
# removed cryptography.sha256_file (already handled here at 473d1df); aeb v0.351 seals build files,
# so one using os/fs directly must declare aeb(cap, os, fs). Verification: see AGENTS.md.
# 2026-12-12: ae 0.967.0 -> 0.984.0, a tracking bump (aeb stays v0.353).
# 2026-12-13: ae 0.984.0 -> 0.985.0, a tracking bump again (aeb stays v0.353).
AE_PIN="0.985.0"
AE_FETCH="v0.985.0"
                       # Previous move, kept for the record: BUMPED 0.801/v0.326 -> 0.824/v0.327 (REQUIRED, not tracking).
                       # The family-wide move to 0.824.0, and a required pair
                       # again: aeb v0.326's bldr does not compile on ae 0.818+
                       # (E0902, a borrowed ptr captured by a closure); v0.327
                       # is the first aeb release that does (its AETHER_PIN is
                       # 0.823.0). libservirtium_vcr itself compiled clean across
                       # 0.818's ownership rework (no kept ptr parameter, no
                       # string[] C store, no E0901, every self-declared extern
                       # string result fine) and 0.820-0.824's changes, but it
                       # was BROKEN AT RUNTIME by 0.819's --emit=lib string
                       # handles: an export returning `string` now hands the
                       # host an Aether string handle, and vcr_embed_dup's
                       # malloc'd char* returned as `string` is first copied
                       # into a counted string. Every binding read garbage where
                       # it expects a NUL-terminated char* and
                       # vcr_embed_free_string free()d the wrong block: c/.tests
                       # aborted (exit 134, "base_url is loopback http" FAIL),
                       # and cpp/zig/go .tests + .example failed the same way.
                       # Fixed at the cause in core/embed.ae: vcr_embed_dup and
                       # the 16 string-returning exports return `ptr`, and
                       # vcr_embed_free_string takes one, so the char* crosses
                       # as itself; the C signatures every binding declares are
                       # unchanged. (0.824's #2937 hides each export under its
                       # own name; no binding uses the bare names, only the
                       # aether_vcr_embed_* ones: still 42 exports.)
                       # VERIFIED on ae 0.824.0 + aeb v0.327, both built from
                       # their tags, macOS arm64: libservirtium_vcr + CLI, all 6
                       # core_tests leaves (21/21, cli-tests 18/18), climate (5
                       # assertions) + subversion (17/17, strict 4/4),
                       # core/.getFromGitHubReleases.ae, the release/ builder
                       # loop for aarch64/x86_64 linux + macos and x86_64-windows
                       # (0 failed), c/cpp/zig/go .tests+.package+.example 12/12,
                       # java .build + .tests 13/13 (Homebrew openjdk@25),
                       # swift/ruby .package green. The c/cpp/zig/go reds were
                       # proven on the unfixed embed.ae first. ALSO on Linux with
                       # 0.824.0 built from its tag under -Werror: aether-linux
                       # (arm64 22.04) and ae-x64 (x86_64, gcc 11) each ran the
                       # lib, all 6 core_tests leaves, climate + subversion,
                       # c/cpp .tests+.package+.example and go/zig .tests, all
                       # green. And the cross-built windows-x86_64 DLL, loaded
                       # on Windows 11 (MINGW64 gcc), serves a playback tape and
                       # returns base_url/last_error as plain char* it frees.
                       # ---- prior note (0.801/v0.326) kept for the record ----
                       # BUMPED 0.778/v0.325 -> 0.801/v0.326 (REQUIRED, not tracking).
                       # aeb v0.326 (2026-10-10) pins ae 0.801.0, and v0.325's SDK
                       # modules do not compile on 0.801, so ae and aeb move as a
                       # pair again. Two things 0.801 exposed here, both fixed at
                       # their cause in the same change:
                       #  (1) #2709 structured grants: an --emit=lib build that
                       #      declares `extern`s must be granted `extern`.
                       #      libservirtium_vcr does (core/embed.ae's
                       #      vcr_embed_dup/free bridge, core/vcr.ae's std.http
                       #      and malloc/free externs), so core/.build.ae's
                       #      caps() is now "fs,net,extern" on both the host and
                       #      the SVCR_TARGET cross path (and the hand-run
                       #      `ae build --emit=lib` lines in the docs say so).
                       #  (2) a HANG, not a compile error: since 0.799
                       #      http_server_stop JOINS the background server
                       #      thread (aether #2672; it used to be detached).
                       #      http_server_start_raw's first act is
                       #      `is_running = 1`, so a stop that lands before the
                       #      spawned thread gets there is overwritten and the
                       #      loop polls a closed socket forever -- harmless
                       #      leaked thread before, deadlocked join now. Any
                       #      open -> start -> stop with no request in between
                       #      hung the host: cpp/.tests.ae's "close is
                       #      idempotent" fact did, deterministically (and the
                       #      same 4-line shape hangs in pure Aether, no vcr
                       #      involved). vcr_embed_start now returns only once
                       #      the accept loop is live (std.http's on_start hook
                       #      -- vcr.start_background_h), which is what "start"
                       #      should have meant for the embed ABI anyway. The
                       #      race itself is upstream's to fix. Side effect seen
                       #      on macOS: a stop takes ~1s (the accept loop's poll
                       #      timeout; shutdown() wakes poll on Linux only).
                       # No E0700 / `${fn}`-interpolation hits in this repo.
                       # VERIFIED on the RELEASED ae 0.801.0 + aeb v0.326,
                       # macOS arm64: libservirtium_vcr + CLI, core_tests 21/21 +
                       # cli-tests 18/18 + all 6 core_tests leaves, the offline
                       # integration probes (climate 5 assertions, subversion
                       # 17/17 + strict 4/4), core/.getFromGitHubReleases.ae, and
                       # the release/ builder-loop for aarch64-macos +
                       # x86_64-linux (0 failed), and the language leaves this
                       # Mac has toolchains for: c/cpp/zig/go
                       # .tests+.package+.example 12/12, java .build + .tests
                       # 13/13 (Homebrew openjdk@25), swift/ruby .package green.
                       # Red exactly as on 0.778 and for the same absent/too-old
                       # SDK reasons (no mvn, no pytest/build, system ruby 2.6,
                       # the SwiftPM build-input error). The cpp hang was proven
                       # against the unfixed lib first (open -> start -> stop:
                       # hangs every run; with the handshake 50/50 cycles clean).
                       # ALSO on real x86_64 Linux (ae-x64, Ubuntu 22.04, the
                       # same released pair via get.sh): libservirtium_vcr + CLI,
                       # all 6 core_tests leaves (21/21, cli-tests 18/18), climate
                       # + subversion (17/17, 4/4), c/cpp/zig/go
                       # .tests+.package+.example 12/12.
                       # ---- prior note (0.778/v0.325) kept for the record ----
                       # BUMPED 0.706/v0.324 -> 0.778/v0.325 (REQUIRED, not tracking).
                       # 0.778.0 is the floor the whole Aether family moved to on
                       # 2026-10-05. It is also a forced move for this repo: ae
                       # 0.758 (#2301) changed the byte-payload std calls to take
                       # `byte[]` slices, and aeb v0.324's SDK modules are pre-slice
                       # and do not compile on 0.758+, so ae and aeb move as a pair
                       # (aeb v0.325 pins ae 0.766). Ported to the slice forms in the
                       # same change: zlib.gzip_inflate/gzip_deflate and the
                       # body setters in core/vcr.ae (http_response_set_body_n /
                       # http_request_set_body_raw now take `ptr`, as std.http
                       # declares them -- a mismatched local extern is a C
                       # "conflicting types" error, not a warning), client.set_body
                       # in core/cli.ae + core_tests + integration/subversion_interop,
                       # fs.write_binary + client.response_body_bytes(resp).len (the
                       # old response_body_length is no longer exported) in
                       # core/.getFromGitHubReleases.ae. No behaviour change intended.
                       # VERIFIED on the RELEASED ae 0.778.0 + aeb v0.325 (get.sh),
                       # macOS arm64: libservirtium_vcr + CLI, core_tests 21/21 + all 6
                       # core_tests leaves, the offline integration probes (climate,
                       # subversion 17/17 + strict 4/4), core/.getFromGitHubReleases.ae
                       # (fetch + sha256 verify of the v2.0.0-alpha.1 dylib), the
                       # release/ builder-loop for aarch64-macos + x86_64-linux (0
                       # failed, weak-emit=4), and the language leaves this Mac has
                       # toolchains for: c/cpp/zig .tests+.package+.example 9/9,
                       # swift/ruby .package green. Compared leaf-by-leaf against
                       # 0.706.0 + aeb v0.324 on the unported HEAD: NOTHING green on
                       # 0.706 is red on 0.778. (On macOS arm64 v0.324 itself reports
                       # c/cpp/zig .tests.ae red even though the suites pass -- its
                       # generated node functions fall off the end of an `int`
                       # function with no `return`; v0.325 emits `return 0`.) Every
                       # other red leaf is red identically on both and is an absent or
                       # too-old SDK (no JDK, no pytest/build, system ruby 2.6, a
                       # SwiftPM/CLT build-input error). SDK-gated leaves (go/rust/
                       # dotnet/jvm/beam/haskell/lua/php/dart/pharo/...) are unrun
                       # here -- their aeb leaves all COMPILE on v0.325 and fail only
                       # at the missing-toolchain step; CachyOS sweep pending on
                       # 0.778/v0.325.
                       # ---- prior note (0.706/v0.324) kept for the record ----
                       # BUMPED 0.699/v0.320 -> 0.706/v0.324 (tracking): aeb v0.324
                       # pins Aether 0.706 (its AETHER_PIN; carries the #2083
                       # non-scheduler-send fix + a cold-compile gate that unmasked
                       # lazy/opt-in tools); v0.321-v0.324 are otherwise aeb tooling
                       # (--jobs / --watch validate-then-swap / --report / structured
                       # failure capture) + a gcc-16 emitted-C miscompile guard
                       # (-fno-ipa-bit-cp gated on real gcc, macOS/clang-safe).
                       # Nothing in this repo's path changed. VERIFIED here on ae
                       # 0.706 + aeb v0.324: core build + go/rust .tests.ae 1/1 +
                       # the release/ builder-loop (x86_64-linux, weak-emit=4, ae-add
                       # staged, 0 failed). SDK-gated leaves unrun here — CachyOS
                       # sweep pending on 0.706/v0.324. The floor note below (0.698,
                       # from v0.320's dotnet-rename revert) still holds.
                       # ---- prior note (0.699/v0.320) kept for the record ----
                       # THE FLOOR MOVED TO 0.698. It used to be 0.675 (aeb's SDK
                       # needing fs.make_temp_file), and this repo's own
                       # libservirtium_vcr still needs no newer primitive — but
                       # aeb v0.320 REVERTED the vr_idx/vr_entry rename in
                       # lib/dotnet now that the closure-capture codegen bug is
                       # fixed upstream. So v0.320's dotnet SDK carries the
                       # colliding idx/entry names again and CANNOT COMPILE on
                       # ae 0.675-0.697: it emits invalid C and dies at the
                       # fan-out orchestrator link, taking every node in the
                       # graph with it, not just the dotnet ones. Verified here:
                       # the reverted SDK links clean on 0.699 (fsharp rc=0,
                       # undeclared=0). We pin 0.699 to match aeb v0.320's own
                       # AETHER_PIN, keeping "one ae, matching the build runner".
                       # WHY the 0.696/v0.319 line below (bumped from 0.695/v0.317): aeb v0.319
                       # ships the emit_binary_package target() cross-emit + the
                       # 0.681 libaether FLOOR-GUARD (aeb-link now fails with a
                       # legible "runtime archive older than 0.681" instead of a
                       # cryptic `undefined reference to os_arch_raw`), and pins ae
                       # 0.696 (hardened `ae add` contract: a binary package now
                       # REQUIRES a .sha256 — emit_binary_package writes it, so
                       # release/ stays compliant). This unblocked release/build.sh
                       # switching from hand-synthesis to the aeb builder loop.
                       # PREBUILT WEAK-EMIT still clean: the @c_callback weak-emit
                       # (ae PR #2043 / AETHER_WEAK_DEF) is present in the 0.696
                       # prebuilt (`strings aetherc | grep AETHER_WEAK_DEF` = 4).
                       # VERIFIED (this box) on ae 0.696/0.698 + aeb MAIN ahead of
                       # v0.319 (v0.319-N-g…, which carried the mkdir + dotnet-rename
                       # fixes the v0.319 TAG lacked): libservirtium_vcr build +
                       # go/rust .tests.ae 1/1 + the full release/ builder-loop
                       # matrix (7/7, see release/build.sh). NOT verified on the
                       # exact v0.319 tag (its dotnet/fsharp leaves could not
                       # link); the release cross-build path doesn't touch those,
                       # but installing the bare tag and sweeping would have hit
                       # them. SUPERSEDED: v0.320 is now released and carries both
                       # fixes, AEB_REF points at it, and the 92-leaf sweep below
                       # DID run on that exact tag — so the caveat this paragraph
                       # was hedging against no longer applies. Kept as the record
                       # of what was true for v0.317-v0.319.
                       # The SDK-gated leaves (dotnet/kotlin/scala/haskell/lua/php/
                       # pharo/swift) are unrun here (no SDKs) — sweep them on the
                       # provisioned box; the dotnet closure-codegen bug below
                       # still applies until aeb ships the rename OR ae fixes it.
                       # ---- CachyOS SWEEP on ae 0.706.0 + aeb v0.324:
                       # 92 leaves, 90 green, 2 red. pharo as ever (unchanged
                       # run=12 passed=6 errors=6), AND php/.example.ae — which is
                       # NOT a 0.706 regression: it is a pre-existing intermittent
                       # SIGSEGV in the php consumer at FFI teardown, AFTER it has
                       # done its work and printed PASS. Measured at the same rate
                       # on ae 0.699 (11/20 script runs) as on 0.706 (10/20), with
                       # the leaf failing 4/6. Cause: core/embed.ae runs the accept
                       # loop on a DETACHED thread, so vcr_embed_stop cannot join
                       # it and teardown races the dying thread. Full writeup:
                       # docs/handover-php-teardown-segfault.md.
                       # CAVEAT ON THE GREEN HISTORY BELOW: the four sweeps
                       # recorded here as 29/29 .example.ae green include php. At
                       # today's rates that is roughly a 1% outcome, so either the
                       # environment changed very recently or those runs were much
                       # luckier than they read. Unexplained — do not treat the
                       # green history as evidence the crash is new.
                       # ---- CachyOS SWEEP on ae 0.699.0 + aeb v0.320 — the
                       # FIRST sweep since v0.315 run on the ACTUAL PINNED TAG
                       # rather than on aeb main: 92 leaves, 91 green. 33/34
                       # .tests.ae, 29/29 .package.ae, 29/29 .example.ae. The ONE
                       # red is pharo (unchanged run=12 passed=6 errors=6 — every
                       # record-mode test plus static content; playback fine).
                       # Identical tallies on 0.696, 0.697 and 0.698 before it, so
                       # four consecutive releases regressed nothing here.
                       # THE CLOSURE CODEGEN SAGA IS CLOSED. 0.675 introduced it;
                       # 0.697 shipped a PARTIAL fix that made upstream's own
                       # regression test pass while the real shape still failed;
                       # 0.698 completed it; aeb v0.320 then REVERTED its rename
                       # workaround, which is why this repo's floor is now 0.698.
                       # This repo filed both upstream asks (aether #2114, #2116)
                       # and aeb's v0.320 tag message cites #2116 for the bisect.
                       # Verified here on the released artifacts: the reverted
                       # lib/dotnet links clean (fsharp rc=0, undeclared=0) with
                       # no rename present in the installed SDK.
                       # ---- (0.668 note, kept — its split-toolchain warning still bites) ----
                       # verified on ae 0.668.0 + the RELEASED aeb v0.310:
                       # libservirtium_vcr + CLI + core_tests (all 6 leaves) + cli-tests,
                       # 28 of the 29 language leaves, all 29 .package.ae, and
                       # all 29 .example.ae — green in sequential sweeps.
                       # 0.668.0 is also what aeb v0.310 pins internally, so
                       # this repo and the build runner now agree on one
                       # Aether. MIND THE SPLIT TOOLCHAIN: `ae` and `aetherc`
                       # are separate binaries and aetherc does the codegen, so
                       # a half-upgrade silently mixes versions — installing
                       # 0.666 into ~/.local/bin while a version-managed
                       # ~/.aether stayed on 0.650 made every core_tests leaf
                       # fail with "Unknown option: --emit-deps" (0.666's ae
                       # passing a flag only 0.666's aetherc knows). `ae
                       # --version` prints both and warns when they disagree;
                       # `ae install <v> && ae use <v>` moves the managed
                       # install so they don't. The one that is
                       # not green is pharo (6/12 error: every record-mode test
                       # + static content; playback fine) — a real open
                       # question, not a missing tool. python/ruby/haskell need
                       # a one-time dev-dep setup that is NOT obvious on a
                       # PEP-668 distro with a dynamic-only GHC: see
                       # docs/dev-setup.md. Ratcheted to match the sibling
                       # toolchains (aeb v0.310 pins Aether 0.668.0), so
                       # servirtium builds against the same ae the build runner
                       # ships. AE_PIN moves with it (they are one number now —
                       # see the pin note above); nothing in libservirtium_vcr NEEDS a
                       # 0.668 primitive, so this is a "pin what we verify"
                       # choice, not a discovered requirement.
# ---- aeb pin: ONE number too, matching the AE_PIN policy above.
#
# v0.353 (2026-12-08): a FLOOR move, not tracking: .svn_checkout.ae now calls
# bldr.skip("svn not found"), which v0.352 does not have. v0.353 adds bldr.skip(reason)
# and --strict-skips (a node that tested nothing shows SKIPPED and can fail a strict
# run), and javac/kotlinc/scalac/groovyc/clojure AOT caches store only what the step
# produced; its floor is still Aether 0.967.0.
# Verified: the build compiles (see the commit).
# v0.352 (2026-12-08): skips up-to-date c, cpp, zig, dart and moonbit steps and works
# out regen caps over a module's whole import closure.
#   aeb floor == AEB_REF == v0.353 == the verified release for this cut.
#
# v0.327 (from v0.326) is REQUIRED, coupled with AE_PIN 0.824: v0.326's bldr
# does not compile on ae 0.818+ (E0902), and v0.327 is the first release that
# does (its AETHER_PIN is 0.823.0; verified here on 0.824.0). See the AE_FETCH
# note above for what ran. Pin AEB_REF=v0.327 wherever reproducibility matters.
#
# Previous move, kept for the record: v0.326 (from v0.325) was REQUIRED, coupled with AE_PIN 0.801: v0.325's SDK
# modules do not compile on ae 0.801, and v0.326 pins exactly 0.801.0 (its
# AETHER_PIN). See the AE_FETCH note above for what ran. (This repo has no CI
# config of its own; AEB_REF's DEFAULT below is still "latest tag" for a fresh
# bootstrap, so pin AEB_REF=v0.326 wherever reproducibility matters.)
#
# Previous move, kept for the record: v0.325 (from v0.324) was REQUIRED, coupled with AE_PIN 0.778: v0.324's SDK
# modules use the pre-0.758 byte APIs and cannot compile on ae 0.758+. v0.325
# pins ae 0.766 (its AETHER_PIN) and is verified here on 0.778 -- see the
# AE_FETCH note above for what ran.
#
# Collapsed from the old permissive floor (>= 0.308) for the same reason the
# Aether pin was: every sweep this repo publishes runs on AEB_REF, so a lower
# floor advertised support for releases nothing verifies. v0.319 pins ae 0.696
# (its AETHER_PIN), so the two toolchains move as a pair — install them together.
#
# Kept for the record, because it is the last nameable aeb requirement and
# explains why 0.308 was ever the number: scala/.tests.ae calls scala's
# source_layout("maven idiomatic"), absent before 0.308 (on 0.307 the leaf dies
# with "Undefined function 'source_layout'"); d/.tests.ae relies on d.test
# propagating the compiler/test exit code instead of tee's (before 0.308 a
# failing D suite — or one that did not compile at all — reported PASS); and
# groovy needs 0.308's groovyc cache key to notice edited sources. (Earlier
# history: v0.298 made the bundle installer make-free; v0.300 aligned the
# release asset on x86_64.)
#
# v0.320 RETIRES THE KNOWN-BROKEN-PIN CAVEAT THAT STOOD HERE. For a week this
# note had to say the pinned tag (v0.319) was broken two ways and that the
# recorded sweep had been run on aeb main instead. Both are now resolved and the
# disclosure is gone because it is no longer true, not because it was tidied
# away:
#
#   - v0.319 CONTAINED aeb 9faf844, which dropped the `mkdir -p` from the dep
#     staging loop across 7 SDKs, so any stage() into a not-yet-existing
#     directory silently copied nothing. Fixed in 5fde2d5 — IN v0.320.
#   - v0.319 LACKED 6af17aa, the dotnet closure-local rename, without which
#     ae >= 0.675 emitted invalid C and died at orchestrator link. v0.320 goes
#     one better: the underlying Aether bug is fixed (0.698), so v0.320 REVERTS
#     the rename entirely rather than carrying a workaround. See the AE_FETCH
#     note above for why that raises this repo's floor to 0.698.
#
# So the sweep recorded below was run on the ACTUAL PINNED TAG for the first
# time since v0.315 — no "swept on main, not the pin" asterisk.
#
# Released aeb bundles now report their version. Enforce the release floor;
# an unversioned development build cannot establish that it meets the pin.
AEB_REF="${AEB_REF:-v0.353}"

HERE="$(cd "$(dirname "$0")" && pwd)"
PREFIX="${PREFIX:-$HOME/.local}"; export PREFIX
MIN_AE="${MIN_AE:-$AE_PIN}"
AETHER_GET_URL="https://raw.githubusercontent.com/aether-lang-dev/aether/$AE_FETCH/get.sh"
AEB_INSTALL_URL="https://raw.githubusercontent.com/aether-lang-dev/aeb/$AEB_REF/install.sh"

say() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
version_ge() { [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n1)" = "$2" ]; }
aeb_version() { aeb --version 2>/dev/null | sed -nE 's/^aeb v?([0-9]+\.[0-9]+(\.[0-9]+)?)([[:space:]].*)?$/\1/p'; }
ae_version() { ae --version 2>/dev/null | head -n1 | sed -E 's/^ae ([0-9]+\.[0-9]+\.[0-9]+).*/\1/'; }

# fetch_run URL : download an installer to a temp file and run it under sh,
# inheriting the (exported) env the caller set. Avoids `curl | sh` masking a
# fetch failure.
fetch_run() {
    command -v curl >/dev/null 2>&1 || die "curl is required to install the Aether toolchain (or install ae/aeb yourself and re-run)."
    local tmp rc; tmp="$(mktemp)"
    if curl -fsSL "$1" -o "$tmp"; then sh "$tmp"; rc=$?; else rc=$?; fi
    rm -f "$tmp"; return $rc
}

export PATH="$PREFIX/bin:$PATH"   # so freshly-installed ae/aeb are found below

# ---- 0. Preflight: a C compiler + make ----
# Aether compiles to C and hands off to a C compiler; the source-tarball
# installers for ae/aeb (get.sh / install.sh) also need make + cc. Check up
# front so a missing compiler fails clearly HERE, not cryptically later inside
# `ae build` (a --emit=lib link error) or the toolchain installer.
command -v cc >/dev/null 2>&1 || command -v gcc >/dev/null 2>&1 || command -v clang >/dev/null 2>&1 \
    || die "a C compiler (cc/gcc/clang) is required — Aether compiles to C. Install e.g. build-essential (Debian/Ubuntu) or the Xcode Command Line Tools (macOS)."
command -v make >/dev/null 2>&1 \
    || die "GNU make is required to build the Aether toolchain from source. Install e.g. build-essential / make."

# ---- 1. Aether toolchain (ae) ----
if command -v ae >/dev/null 2>&1 && have="$(ae_version || true)" && [ -n "$have" ] && version_ge "$have" "$MIN_AE"; then
    say "ae $have already on PATH (>= $MIN_AE) — skipping"
else
    say "installing ae via get.sh (AETHER_REF=${AETHER_REF:-$AE_FETCH}, PREFIX=$PREFIX)"
    AETHER_REF="${AETHER_REF:-$AE_FETCH}" fetch_run "$AETHER_GET_URL" || die "ae install failed (get.sh)."
    command -v ae >/dev/null 2>&1 || die "ae installed but not on PATH — ensure $PREFIX/bin is on PATH."
    say "ae $(ae_version) ready"
fi

# ---- 2. Build runner (aeb) ----
aeb_have="$(aeb_version || true)"
if [ -n "$aeb_have" ] && version_ge "$aeb_have" "${AEB_REF#v}"; then
    say "aeb $aeb_have already on PATH (>= $AEB_REF) — skipping"
else
    say "installing aeb via install.sh (AEB_REF=${AEB_REF:-latest}, PREFIX=$PREFIX)"
    AEB_REF="${AEB_REF:-}" AETHER="$(command -v ae)" fetch_run "$AEB_INSTALL_URL" || die "aeb install failed (install.sh)."
    command -v aeb >/dev/null 2>&1 || die "aeb installed but not on PATH — ensure $PREFIX/bin is on PATH."
fi
case "$AEB_REF" in
    v[0-9]*.[0-9]*)
        aeb_have="$(aeb_version || true)"
        [ -n "$aeb_have" ] && version_ge "$aeb_have" "${AEB_REF#v}" \
            || die "installed aeb does not meet $AEB_REF" ;;
esac
say "using aeb: $(command -v aeb)"

# ---- 3. Build the project ----
cd "$HERE"
case ":$PATH:" in *":$PREFIX/bin:"*) : ;; *) say "tip: add '$PREFIX/bin' to your shell PATH permanently";; esac

# With explicit args, honor them verbatim. Otherwise, DON'T `aeb --scan` the
# whole tree — that builds all 30 bindings and is guaranteed to fail on any box
# lacking a toolchain (every box). Instead, sniff which language toolchains are
# present and build only those leaves. `core` (libservirtium_vcr) always
# builds: it needs only `ae` + a C compiler, which we just ensured.
#
# Table rows: "<command-to-probe> <leaf-to-build>". If the command is on PATH,
# the leaf is added; otherwise it's skipped (and reported). The gating command
# is the binding's compiler/runtime, matched to each leaf's language module.
if [ "$#" -gt 0 ]; then
    targets="$*"
else
    targets="core/.build.ae core/.cli.ae"  # always — libservirtium_vcr + CLI need only ae + cc
    skipped=""
    while read -r cmd leaf; do
        [ -n "$cmd" ] || continue
        if command -v "$cmd" >/dev/null 2>&1; then
            targets="$targets $leaf"
        else
            skipped="$skipped ${leaf%%/*}(no $cmd)"
        fi
    done <<'TOOLCHAINS'
go       go/.tests.ae
cargo    rust/.tests.ae
python3  python/.tests.ae
ruby     ruby/.tests.ae
node     javascript/.tests.ae
dotnet   dotnet/Servirtium.Vcr.Tests/.tests.ae
javac    java/.build.ae
kotlinc  kotlin/.build.ae
scala    scala/.build.ae
clojure  clojure/.build.ae
groovy   groovy/.build.ae
erl      erlang/.build.ae
elixir   elixir/.tests.ae
gleam    gleam/.tests.ae
ghc      haskell/.tests.ae
lua5.4   lua/.tests.ae
nim      nim/.tests.ae
zig      zig/.tests.ae
php      php/.tests.ae
dart     dart/.tests.ae
pharo    pharo/.tests.ae
lfec     lfe/.tests.ae
dotnet   fsharp/.tests.ae
cc       c/.tests.ae
c++      cpp/.tests.ae
crystal  crystal/.tests.ae
julia    julia/.tests.ae
janet    janet/.tests.ae
swift    swift/.tests.ae
dmd      d/.tests.ae
TOOLCHAINS
    [ -n "$skipped" ] && say "skipping (toolchain absent):$skipped"
fi

# Build all targets in one aeb invocation: current aeb builds every positional
# target as one DAG (independent nodes run concurrently) and exits non-zero if
# any leaf fails — verified on aeb v0.219-4-ge76afd1. (Older aeb built only the
# first target and could exit 0 on a failed leaf; if you see only one thing
# build, `make install` a current aeb.)
# shellcheck disable=SC2086  # word-splitting the sniffed target list is intentional
say "aeb $targets"
if ! AETHER="${AETHER:-$(command -v ae)}" aeb $targets; then
    cat >&2 <<EOF

aeb reported a failure above. Common causes:
  - A '--emit=lib ... recompile with -fPIC' link error means a stale pre-0.182
    ae. Reinstall the pinned one:  AETHER_REF=$AE_FETCH $0
  - A binding's toolchain is present but too old / mismatched (e.g. a JDK newer
    than kotlinc/groovyc support), or a test runner is missing (pytest, rspec).
    Build a known-good subset:  $0 core/.build.ae
EOF
    exit 1
fi
say "done."
