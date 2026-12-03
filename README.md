# Servirtium VCR — monorepo

Record/replay for HTTP service tests in the [Servirtium](https://servirtium.dev)
markdown tape format, across many languages — **one libservirtium_vcr, many thin
bindings, one build**.

Release binaries are built and published by [GitHub Actions](.github/workflows/release.yml)
when a `v*` tag is pushed. The next release includes Linux glibc and musl,
macOS, and Windows on x86_64/arm64, plus FreeBSD x86_64. Prepare
`SERVIRTIUM_VCR_VERSION` before tagging; see the [release instructions](release/README.md).

libservirtium_vcr is a single pure-Aether module in [`core/`](core/)
(`core/vcr.ae` plus the `core/embed.ae` C-ABI), built once here as a native
shared library (`libservirtium_vcr.so`) on top of Aether's standard library
(its HTTP server, regex, zlib, crypto, …). Each language binding is a thin FFI
wrapper over that one libservirtium_vcr, so they cannot drift from each other —
Servirtium compatibility across languages is a build-time guarantee, not a
test target.

Structured credential redaction is available across the bindings: see
[redaction helpers](docs/redaction-helpers.md) for API names, scope and playback behaviour.

Replay mismatches have a shared [diagnostic side channel](docs/replay-diagnostics.md),
with consuming/observer reads, caller-supplied test coordinates and retained diffs.

## Layout (Selenium-style, flat per language)

```
servirtium-vcr/
  core/        # builds libservirtium_vcr.so once (ae build --emit=lib); every binding deps it
  go/            # cgo                         python/    # ctypes
  dart/          # dart:ffi (also Flutter)     dotnet/    # P/Invoke
  java/          # FFM / Panama (JDK 25)       rust/      # libloading
  ruby/          # Fiddle                      javascript/# koffi (Node)
  haskell/       # foreign import ccall        elixir/    # shares the Erlang NIF
  php/           # ext-ffi                     pharo/     # UnifiedFFI (Smalltalk)
  nim/           # importc (linked)            zig/       # extern C (linked)
  lua/           # C extension (Lua 5.4)       erlang/    # C NIF (canonical, shared)
  gleam/         # shares the Erlang NIF (BEAM) lfe/       # shares the Erlang NIF (BEAM)
  c/             # the C ABI directly          cpp/       # header-only RAII over c/
  crystal/       # @[Link] + lib (linked)      d/         # extern(C) (linked)
  julia/         # ccall                       swift/     # C interop via a module map
  janet/         # built-in FFI (ffi/native)
  kotlin/ scala/ clojure/ groovy/  # JVM family — thin layers over the Java jar (no 2nd FFI)
  fsharp/        # CLR family — thin layer over the .NET assembly (no 2nd FFI)
  core_tests/    # Aether-level libservirtium_vcr tests (pure-Aether, no binding)
  integration/   # browser · subversion · climate · todobackend cross-binding tests
  sdk_harnesses/ # a vendor SDK's own test suite with Servirtium in the middle (Azure SDK for .NET, Blobs)
  pre-recorded/  # re-usable tapes of real services (recorded, or converted from collections)
  <lang>/docs/   # per-binding usage docs
```

All **25** native-FFI bindings — plus the JVM family (Kotlin/Scala/Clojure/
Groovy, over the Java jar) and F# (over the .NET assembly) — are wired and pass
through one `aeb` run: the `core/` node builds `libservirtium_vcr.so` once, then
each binding's `.tests.ae` links (go/elixir/haskell/c/cpp/crystal/d/nim/zig/
swift) or loads (the rest, via `SERVIRTIUM_VCR_LIB`) that single artifact.
**Thirty languages** in all, because a runtime family only has to be
bridged once: one Erlang NIF carries Erlang/Elixir/Gleam/LFE, one Java jar
carries Java/Kotlin/Scala/Clojure/Groovy, and one .NET assembly carries C#/F#.

## Bindings

Each binding has its own README (quick-start + docs index) and a `docs/`
folder (`usage`, `features`, `architecture`, `building`).

| Language | FFI | Binding |
|---|---|---|
| Go | cgo | [go/README.md](go/README.md) |
| Python | ctypes | [python/README.md](python/README.md) |
| Java | FFM / Panama (JDK 22+) | [java/README.md](java/README.md) |
| .NET | P/Invoke | [dotnet/README.md](dotnet/README.md) |
| Rust | libloading | [rust/README.md](rust/README.md) |
| Ruby | Fiddle | [ruby/README.md](ruby/README.md) |
| JavaScript / TS | koffi (Node) | [javascript/README.md](javascript/README.md) |
| Dart | dart:ffi (also Flutter) | [dart/README.md](dart/README.md) |
| PHP | ext-ffi | [php/README.md](php/README.md) |
| Haskell | foreign import ccall | [haskell/README.md](haskell/README.md) |
| Elixir | shares the Erlang NIF (BEAM) | [elixir/README.md](elixir/README.md) |
| Pharo | UnifiedFFI (Smalltalk) | [pharo/README.md](pharo/README.md) |
| Nim | importc (linked) | [nim/README.md](nim/README.md) |
| Zig | extern C (linked) | [zig/README.md](zig/README.md) |
| Lua | C extension (Lua 5.4) | [lua/README.md](lua/README.md) |
| Erlang | C NIF (canonical — shared across the BEAM family) | [erlang/README.md](erlang/README.md) |
| Gleam | shares the Erlang NIF (BEAM) | [gleam/README.md](gleam/README.md) |
| LFE | shares the Erlang NIF (BEAM) | [lfe/README.md](lfe/README.md) |
| C | the C ABI directly (header + link) | [c/README.md](c/README.md) |
| C++ | header-only RAII wrapper over the C client | [cpp/README.md](cpp/README.md) |
| Crystal | `@[Link]` + `lib` (linked) | [crystal/README.md](crystal/README.md) |
| D | `extern(C)` (linked) | [d/README.md](d/README.md) |
| Julia | `ccall` | [julia/README.md](julia/README.md) |
| Janet | built-in FFI (`ffi/native`; pure Janet, no C extension) | [janet/README.md](janet/README.md) |
| Swift | C interop via a module map | [swift/README.md](swift/README.md) |

**JVM family.** Kotlin, Scala, Clojure and Groovy reach libservirtium_vcr through the
**Java binding's jar** via seamless JVM interop — there is *no second native
FFI*. Each is a thin idiomatic layer over the same API, with its own
record→replay test:

| Language | Idiomatic layer | Binding |
|---|---|---|
| Kotlin | trailing-lambda DSL | [kotlin/README.md](kotlin/README.md) |
| Scala | `playback(tape)(cfg)` helpers | [scala/README.md](scala/README.md) |
| Clojure | fns + `with-open` | [clojure/README.md](clojure/README.md) |
| Groovy | `Closure` DSL | [groovy/README.md](groovy/README.md) |

(For an independent, Kotlin-native option maintained outside this repo, see
[http4k-testing/servirtium](https://github.com/http4k/http4k/tree/master/http4k-testing/servirtium).)

**CLR family.** F# reaches libservirtium_vcr through the **.NET binding's assembly**
via ordinary .NET interop — again *no second native FFI*:

| Language | Idiomatic layer | Binding |
|---|---|---|
| F# | loan-pattern combinators + members as functions | [fsharp/README.md](fsharp/README.md) |

**BEAM family.** Erlang owns the one canonical NIF; Elixir, Gleam and **LFE**
load that same compiled module over the BEAM — no second NIF, no copied C
source.

## Features

One libservirtium_vcr; the core features below reach every binding. A few newer
ABI calls are wrapped by some bindings only (see
[Partial wrappers](#partial-wrappers)).

- **Two modes** — *playback* (replay a committed tape, no network) and
  *record* (forward to the live upstream, return the real response, write the
  tape when the test calls `commit()`; `discard()` drops it, and closing a
  record VCR with neither writes nothing and raises).
- **Canonical Servirtium markdown** — interoperable with other Servirtium
  implementations; fenced or 4-space-indented code blocks; optional emphasized
  HTTP verbs; optional `pretty_xml` and `pretty_json` indentation of recorded request and response bodies, with matching playback settings ([XML](docs/pretty-xml.md), [JSON](docs/pretty-json.md)); gzip + chunked transfer decoded to the stored payload.
  Opt-in *stable order* for a service that answers in a different order
  each run: JSON object keys sorted, chosen JSON arrays sorted by a member,
  response headers sorted by name, a set-valued header's items (`Allow`)
  sorted (AGENTS.md, "Stable order"), so a re-record is byte-identical
  without leaving content out. Sorted JSON is only written pretty-printed:
  a JSON sort rule needs `pretty_json` on, or the tape is refused.
  Bodies are byte-exact, CRs included (CouchDB's CRLF-separated rows, a
  multipart request); a tape converted wholesale to CRLF line endings (an
  autocrlf checkout) still parses. Keep tapes out of git's line-ending
  conversion (`*.md -text` in `.gitattributes` for the tape directory).
- **Matching & diagnostics** — strict method+path matching (paths and
  queries compared after RFC 3986 normalization, so `{{uuid-2}}` on the tape
  matches a client's `%7B%7Buuid-2%7D%7D`; an escaped `/`, `&` or other
  delimiter still differs), opt-in header/body matching, an optional strict-header mode, and a per-request
  outcome + mismatch diagnostic (last kind / error / index). Several opt-in
  matchers refine it: a *semantic JSON body* matcher (key order & whitespace
  ignored, non-JSON falls back to byte-exact); *ByHeader* — match on a specific
  named request header, ignoring the rest of the block; and *MatchMultiple* —
  reusable, order-independent replay (an interaction can match repeatedly and
  out of sequence), for polling / retries / non-deterministic request order.
  A *playback range* replays only a slice of a tape (below).
- **Redaction** — scrub a value out of a field before it lands on the tape
  (`redact`), and restore it on playback so a committed tape still matches
  (`unredact`).
- **Volatile values** — rules with named placeholders
  (`request body: <a:MessageID>urn:uuid:{{messageId}}</a:MessageID>`) turn
  values that change every run (generated ids, timestamps, `Date`, the
  endpoint a test started on) into tokens, `{{messageId-1}}`: recording
  writes them, playback matches any live value there and echoes it back
  where the same token appears, and drift detection ignores them while
  every real change still shows. Rules travel in the tape's own
  `## Volatile values` block or a vendor's profile file, and work the same
  in every binding ([docs/volatile-values.md](docs/volatile-values.md)).
  `redactWholeTape` (regex → one constant) remains for values nobody
  correlates.
- **Header removal · notes · untaped paths** — drop incidental headers, attach
  Servirtium notes, and 404 incidental requests (e.g. `/favicon.ico`) without
  consuming the playback cursor.
- **Licence notice** — `add_license_notice(text)` writes plain text at the
  top of every tape, under `## LICENSE NOTICE`, before `## Interaction 0`: the recorded service's
  licence terms (a vendor's no-reverse-engineering clause, say), so whoever
  reads or replays the tape sees them. Line breaks are the developer's own;
  playback ignores the text.
- **Static-content mounts** — serve a path prefix from disk same-origin, so a
  browser suite runs against the VCR (no CORS noise on the tape).
- **One server per port** — N independent VCR servers in one process,
  each with its own tape, cursor, and diagnostics.
- **Drift detection** — *fail-if-changed* / *flush-or-check*: a re-record
  writes the tape but flags any diff, so CI catches upstream drift.
- **Standalone `servirtium` CLI** — a self-contained binary (no `.so`, no
  bindings) for working with tapes from the shell:
  - `servirtium serve <tape.md>[,more.md...] [port]` replays a tape — or a
    comma-separated list of tapes, concatenated — as a live stub server. Zero
    code: curl it, point a frontend dev server at it, demo against it. Serving
    is repeatable and order-independent by default (a union store across the
    tapes; `--ordered` restores strict one-shot tape order — the concatenation
    played as one script).
  - `servirtium check [--canonical] <tape.md> ...` lints tapes — parse-clean
    (exit 0/1, pre-commit friendly), and `--canonical` additionally requires
    libservirtium_vcr emitter's compact byte-form (what the goldens are).
  - `servirtium import <in.har> <out.md> [--origin O]` / `export <in.md> <out.har>` — the
    **HAR bridge**: convert between the HTTP Archive format (Chrome DevTools /
    Fiddler / Charles / Postman exports) and Servirtium tapes. Capture real
    traffic in a browser or proxy, convert the `.har` once, and replay it as a
    tape under any binding. A tape is one origin's: when a capture has several
    (a page's API, CDN, analytics) `--origin https://api.example.com` picks
    one, and the import says what it kept and what it skipped (other origins,
    websockets, `data:` URLs, aborted requests). (A CLI rather than a per-binding call: it's a
    convert-once-offline step, not a test-time operation — though
    `har_import`/`har_export` are also in the C ABI, and the C, C++, Crystal, D,
    Janet, Julia and Swift bindings wrap them.)
  - `servirtium convert bru <collection> <out-dir> [--env NAME]` — **convert a
    Bruno collection's saved examples into tapes, with no network.** Each
    request `.bru` that has examples becomes one tape (one interaction per
    example) under `<out-dir>`, at a space-free path (folder and request names
    lowercased, `-` for spaces: `Banners Categories/Add Category.bru` →
    `banners-categories/add-category.md`; a collision gets `-2`), and
    `<out-dir>/CONVERSION.md` lists what became what. Variables resolve from the
    request, its folders, the collection and `environments/NAME.bru`; one that
    does not stays as `{{name}}`. Every interaction carries a `## [Note]` naming
    its source and example and listing the headers the collection sends
    (credentials never written; request headers are not matched, as for HAR);
    where the example documents no response body the note's title says
    `response body not documented`, so an empty body is never mistaken for an
    empty response. `.bru` files are read by **Bruno's own parser**
    (`@usebruno/lang`, vendored in `core/bru/`, run in QuickJS embedded in the
    binary; see [core/bru/PROVENANCE.md](core/bru/PROVENANCE.md)); the rest is
    Aether (`core/bru_convert.ae`). Also in the C ABI
    (`aether_vcr_embed_convert_bru`) and the JavaScript binding (`convertBru`).
    [`pre-recorded/converted/from.bru/`](pre-recorded/README.md) holds a
    converted collection.
  - `servirtium import-bru <collection> <upstream> <out.md> [--var NAME] [--port N]`
    — **import a Bruno collection and hydrate it.** Where `convert bru` uses the
    examples a collection saved, this fires each request (folders included, in
    folder, `meta.seq`, then name order) through record mode against the real
    `<upstream>` and captures the live responses into a replayable tape — the
    "poke the service to fill the blanks" step. Same parser and request builder
    as `convert bru`. The collection's base-url variable (`{{baseUrl}}` by
    default; `--var` to change) is the local record proxy. Request headers are
    neither sent nor carried into the match (a collection's headers wouldn't
    match a test client's — matching is method + path + body, the same policy
    as HAR import). **It makes real calls to `<upstream>`** (side effects on
    POST/PUT/DELETE), so point it at a service you mean to hit. A Postman
    collection can be run the same way after exporting a session to HAR
    (`servirtium import`), or exported/converted to `.bru` first.

Named secrets can be selected by request context at tape emission and restored before playback starts. The same core implementation discovers query/form fields, headers, JSON, XML and YAML across all bindings. See [named secret callbacks](docs/secrets.md) for examples, language APIs and format limits.

### Partial wrappers

Most of the C ABI is wrapped by every binding. These calls are not (checked by
grepping each binding's source, 2026-11-24); the Kotlin, Scala and Groovy layers
call the Java API, and F# calls the .NET assembly, so they have what Java and
.NET have:

| ABI call | Wrapped by |
|---|---|
| `set_forward_host` (record: send the upstream the client's `Host`) | .NET (and F#) only |
| `convert_bru` | JavaScript only (also the CLI's `convert bru`) |
| `har_import` / `har_export` | C, C++, Crystal, D, Janet, Julia, Swift (also the CLI) |
| `open_playback_url` (replay a tape fetched over HTTP) | C, C++, Crystal, D, Janet, Julia, Swift (the others declare it at most) |
| `stop_and_flush_or_check` (the `.actual` drift variant) | C, C++, Crystal, D, Janet, Swift; the rest have the overwrite and fail-if-changed variants only |
| `match_multiple` / `match_header` | every binding except Gleam, LFE and Clojure |

Shared test drivers and release verification are Aether too: `aeb core_tests/.fixtures.ae`
builds the HTTP fixtures under `target/test-tools/`, and `aeb release/.tests.ae`
checks the release verifier’s success and failure paths. Binding test leaves build
the fixtures automatically.

### Replaying part of a tape

`set_playback_range(h, from, to)` (core `set_playback_range_h`, C ABI
`aether_vcr_embed_set_playback_range`) replays only interactions `from` to
`to`, inclusive: the numbers of the tape's `## Interaction N` headings
(`to` < 0 runs to the last one). Call it after open and before start. The
numbers shift if the tape is re-recorded, so a test that uses one moves
with its tape.

The case it is for: a Selenium suite records the whole journey once (log
in, add to cart, card page, pay with the wrong CVC). Another test wants only
"purchase rejected with wrong CVC": it sets the session cookie itself, opens
the card page directly and replays interactions 4 to 6. Two things make that
work without the earlier steps:

- **The cookie.** With the credential preset (`redact_credentials`) on the
  playback handle, `Cookie` matches on presence, so the cookie the test set
  passes though the tape says `sid=COOKIE_1`.
- **Values from skipped interactions.** A cart id the service minted in
  interaction 2 is on the tape as `{{uuid-1}}`; the test never received it,
  so it sends `{{uuid-1}}` literally (`/checkout/{{uuid-1}}/card`).

Interactions outside the range are never served. A request that would have
matched one fails as an unexpected request and says so ("interaction 2 is
outside the playback range 4–6"); one after `to` is "past the end of the
playback range". MatchMultiple searches only the range, `reset_cursor` goes
back to `from`, and `assert_all_consumed` counts only the range. Playback
only: a record (or check) handle refuses it, since a recording always
captures the whole conversation.

## Compared with other mocking / virtualization tools

There's a rich ecosystem here, and these are all good tools — the choice mostly
comes down to **where the canned responses come from** and **what they're stored
as**. Servirtium's particular angle is *recorded real conversations* kept as
*human-readable, git-diffable Markdown* that lives next to your tests, so the
recording is itself a reviewable artifact (it renders on GitHub; a vendor's new
header shows up as a red/green line in a PR), and the same tape replays under any
Servirtium binding. A friendly map of the neighbourhood:

- **[Prism](https://github.com/stoplightio/prism)** — spec-first: mocks and
  validates from an OpenAPI/AsyncAPI description. Lovely when the contract is the
  source of truth and you want responses *synthesised from the spec*. Servirtium
  instead replays what a real backend actually sent — capturing wire quirks a
  spec may not mention — and needs no spec to get started.
- **[Mockoon](https://mockoon.com/)** — fast, friendly hand-authoring of mock
  APIs in a desktop app / CLI. Great when you want to *design* responses by hand.
  Servirtium's responses are *recorded* rather than designed, and the tape is a
  diffable file reviewed in a PR rather than GUI-managed config.
- **[Postman](https://www.postman.com/)** — its Mock Servers host cloud mocks
  generated from a collection's saved example responses. Ideal if your team
  already lives in Postman. Servirtium is local and file-based — the
  conversation is recorded from a real backend and committed to your repo, with
  no SaaS endpoint in the loop. (A Postman session exported to HAR imports via
  `servirtium import`.)
- **[Bruno](https://www.usebruno.com/)** — an offline, git-friendly API client
  that stores each request as a plain-text `.bru` file in your repo — much the
  same "collection lives in version control" instinct Servirtium has for tapes.
  But a Bruno collection holds request *definitions*, not responses: it's for
  *driving* an API by hand. Servirtium meets it directly —
  `servirtium import-bru <collection> <upstream> <out.md>` (above) fires a
  collection's requests through record mode against the real upstream and
  captures the live responses into a replayable tape, and
  `servirtium convert bru` turns the examples a collection saved into tapes
  with no service at all. So Bruno is a first-class
  *source* for Servirtium, not a competitor: author requests in Bruno, hydrate
  them into a deterministic tape once, replay offline under any binding.
- **[Microcks](https://microcks.io/)** — a centralized, Kubernetes-native
  platform that turns API artifacts (OpenAPI, Postman, gRPC, AsyncAPI, SoapUI)
  into shared mocks and contract tests across protocols and teams. Servirtium
  sits at the opposite end of the size scale: a tiny in-process library,
  file-based tapes, no service to deploy, focused on HTTP.
- **[Hoverfly](https://hoverfly.io/)** — the closest in spirit, and also true
  service virtualization: it captures and replays real HTTP traffic. The main
  differences are storage and deployment — Hoverfly is a standalone proxy with
  JSON simulations, whereas Servirtium embeds *in the test process* per language
  and stores the conversation as review-friendly Markdown, portable across every
  binding.
- **[Mountebank](https://www.mbtest.org/)** — standalone, multi-protocol service
  virtualization (http/https/tcp/smtp) configured as JSON "imposters" over a REST
  API, with a proxy/record mode much like Hoverfly's. Servirtium covers only
  HTTP, but runs in-process per language and keeps the recording as readable
  Markdown rather than JSON imposters managed through a running server.

None of this is a knock on those projects — each is strong at its own sweet spot
(spec-driven mocking, hand-built mocks, collection-based cloud mocks, a shared
mocking platform, proxy/record-based virtualization). Reach for Servirtium when
you want **the recording itself to be a small, readable, version-controlled
artifact** that tests in any language can replay.

## Getting a package for your language

Nothing here is published to a registry — but you don't have to build from
source by hand either. One script, one language name, and you get the artifact
your tooling expects with libservirtium_vcr already inside it:

```sh
curl -fsSL https://raw.githubusercontent.com/servirtium/servirtium-vcr/main/get-package.sh | sh -s -- ruby
# -> out/ruby/servirtium.gem   +   "gem install /…/out/ruby/servirtium.gem"
```

From a checkout, or if you already have `aeb`:

```sh
./get-package.sh ruby       # build it, copy it to ./out, print how to install it
./get-package.sh            # list the 30 languages
aeb ruby/.package.ae        # the underlying target — one per language
aeb .packages.ae            # every language's package, one command (~50s)
```

**Packaging runs no tests.** It compiles what must be compiled, bundles the
`libservirtium_vcr.so` where that language's loader or linker finds it, and stops — so
the wheel builds on a box with no `pytest`, the gem with no `rspec`. Testing is
the separate `<lang>/.tests.ae` set; "can a stranger install this?" is the
separate `<lang>/.example.ae` set.

You get a real archive (wheel, gem, npm tgz, nupkg feed, jar in `~/.m2`, or a
relocatable `tar.gz` prefix with a pkg-config file for C/C++), a source package
with the `.so` staged inside (Rust, Go, Nim, Zig, Haskell, Crystal, Julia,
Janet, Swift, D, PHP, Dart, Pharo), or one relocatable `servirtium_nif` OTP app for
all four BEAM languages. Full table, consumption commands and the rules for
adding a new one: **[docs/packaging.md](docs/packaging.md)**.

## Build (aeb)

> Running a binding's tests needs that language's **test runner** as well as its
> compiler. Three (Python, Ruby, Haskell) need a one-time, root-free setup that
> isn't obvious on a PEP-668 distro with a dynamic-only GHC —
> **[docs/dev-setup.md](docs/dev-setup.md)**. Packaging needs none of it.


The whole repo is built with **[aeb](https://github.com/aether-lang-dev/aeb)**,
the polyglot Aether build runner — the natural fit for a libservirtium_vcr,
many-language monorepo. You point `aeb` at the node you want (a dot-prefixed
`.ae` script, e.g. `java/.tests.ae`); it follows that node's `dep(...)` edges
and builds just its transitive dependencies, in order. Because every binding
deps the `core/` node, asking for any one binding first builds the native lib
once, then links or loads that single artifact — nothing else gets built. Bare
`aeb` (no target) builds the whole repo: it collects every `.ae` node in the
tree and builds the full graph in dependency order.

### Installing the toolchain (`ae` + `aeb`)

**Prerequisites first.** Two separate needs, don't conflate them:

- **Installing `ae` + `aeb`** needs only `curl` — as of aeb v0.312 the toolchain
  installs binary-first with no compiler and no `make` (verified on a clean
  `debian:13-slim`).
- **Building this repo's libservirtium_vcr** (`core/` → `libservirtium_vcr.so`) is what needs
  a **C compiler and a few `-dev` libraries**: libservirtium_vcr links OpenSSL, zlib,
  PCRE2, brotli and zstd, so without their headers the build stops at
  `ld: cannot find -lssl …`. Plus `git` to clone. Install once — this exact set is
  verified on a clean `debian:13` to build libservirtium_vcr and pass `aeb go/.tests.ae`:

```sh
# Debian/Ubuntu
sudo apt-get update && sudo apt-get install -y \
    curl git build-essential \
    libssl-dev zlib1g-dev libpcre2-dev libbrotli-dev libzstd-dev
# Fedora/RHEL:  sudo dnf install -y gcc make curl git \
#                   openssl-devel zlib-devel pcre2-devel libzstd-devel brotli-devel
# macOS:        xcode-select --install   # (Homebrew: openssl pcre2 zstd brotli)
```

aeb needs the Aether toolchain (`ae`) — and `aeb`'s installer needs an `ae` to
target, so they install in that order. aeb's
[`get.sh`](https://github.com/aether-lang-dev/aeb/blob/main/get.sh) ensures both
from a bare clone: prebuilt-binary-first per platform, source fallback otherwise,
fetching the pinned Aether via Aether's own `get.sh`. The authoritative pins live
in [`bootstrap.sh`](bootstrap.sh): `AE_PIN` and `AE_FETCH` are now **one
number** — `0.958.0`, a published release (0.939.0 is the first with the pinned client connection pools record mode pairs client and upstream connections with) carrying `std.json`'s `pretty`
(used by the `pretty_json` recording option) and `std.xml`'s `pretty` (used by
`pretty_xml`) on top of in-memory TLS PEM and
the RSA/P-384/P-521/Ed25519 key support. (They used
to differ: a permissive floor at `0.413.0` plus a known-good release to fetch.
The floor advertised support for ~250 releases nothing ever tested, and a
mixed `ae`/`aetherc` pair is a genuinely nasty failure — so "supported" now
means "tested". The trade: a user with a good-but-different ae gets a fetch
they didn't strictly need.) The **aeb** pin is one number on the same policy:
`AEB_REF` == floor == `v0.350` (v0.349 and older cannot read sealed build files, `aeb(cap, os)`; v0.344 and older cannot run on 0.931.0; v0.344 had the Janet SDK the Janet binding's tests
use, and is the first aeb built with Aether 0.898.0, which FreeBSD needs),
used here with Aether 0.958.0. `bootstrap.sh` explicitly passes the selected
`ae` to aeb so its private orchestrator toolchain cannot select an older compiler. The
pair preserves distinct GNU/musl binary-package identities (the libc-aware
release floor is still Aether 0.838.0, which 0.860 satisfies). `bootstrap.sh` now checks the aeb release version as well as the
Aether floor. The commands below pin that
required pair; keep their numbers in step with `bootstrap.sh`.

**Recommended — `./bootstrap.sh`.** It installs a pinned `ae` (>= `AE_PIN`) THEN
a pinned `aeb` into `~/.local` (no sudo; `PREFIX=` to override), then builds. It
also preflights the C-compiler/make prerequisites and fails with a clear message
if they are missing — which the raw `get.sh` one-liner does not. Prefer it.

**Manual — one line.** If you'd rather drive the installer yourself (no repo
clone), pipe `get.sh` into `sh` with the pins after the pipe. It installs a
pinned `ae` (>= `AE_PIN`) THEN a pinned `aeb`, binary-first, into `~/.local`:

```sh
curl -fsSL https://raw.githubusercontent.com/aether-lang-dev/aeb/v0.350/get.sh \
  | AE_PIN=0.958.0 AEB_REF=v0.350 sh
```

(Prefer this to `sh -c "$(curl …)"` — the piped form is what `get.sh`'s
executed-mode guard is built for. If you want a fetch error and install progress
on your own terminal rather than through the pipe, download first and run the
file: `curl … -o get.sh && AE_PIN=0.958.0 AEB_REF=v0.350 bash get.sh` — same
result.)

### Optionally: `aeo` (only for the containerized integration tests)

The `integration/todobackend/` suite stands its service-under-test up in a
container. That standup is moving to **[aeo](https://github.com/aether-lang-dev/aeo)**,
the ecosystem's infrastructure orchestrator (health-gated bring-up, verified
teardown). You do **not** need `aeo` for libservirtium_vcr, the bindings, or `aeb
go/.tests.ae` — only for that container integration tier. Its `get.sh` installs
the same way, and ensures `ae` + `aeb` first (aeo shells them at runtime):

```sh
curl -fsSL https://raw.githubusercontent.com/aether-lang-dev/aeo/main/get.sh \
  | AE_PIN=0.958.0 AEB_REF=v0.350 AEO_REF=v0.2.3 sh
```

(Verified binary-first on a clean `debian:13-slim` — no compiler, no `make` —
on an earlier pin pair; not yet re-run on 0.838.0/v0.330.
Or from a clone for development: `git clone https://github.com/aether-lang-dev/aeo
&& cd aeo && make install`.)

Other ways — sourcing `get.sh` as a CI library, forcing a from-source build, or
installing from a clone — are in
[docs/alternate_aeb_and_ae_install.md](docs/alternate_aeb_and_ae_install.md).

### Building

```sh
./bootstrap.sh        # installs the toolchain if missing, then builds libservirtium_vcr + present bindings
# or, with ae (>= AE_PIN) and aeb (>= 0.308) already on PATH:
aeb                   # whole repo: every node, in dependency order
aeb core/.build.ae    # just libservirtium_vcr -> libservirtium_vcr.so (needs only ae + a C compiler)
aeb go/.tests.ae      # one binding (builds libservirtium_vcr it deps, then tests — needs Go)
```

See each binding's own `docs/`, and [`integration/`](integration/) for the
cross-binding browser/SVN/climate/TodoBackend tests.

## For consideration: connection deadlines and cancellation

Aether 0.936.0 added, in `std.tcp` and `std.cryptography.tls13_client`
(design: aether `docs/design/tcp-tls-deadlines-and-cancellation.md`):

- **One absolute deadline per connection** on the monotonic clock
  (`tcp.connect_until(host, port, due_ms, cancel)`, `tcp.set_deadline(sock,
  due_ms, cancel)`, `tls13_client.conn_set_deadline(conn, due_ms, cancel)`,
  and `due_ms:` / `cancel:` on the `tls13_client.connect*` calls). It covers
  the dial, the handshake and every read and write after; a peer that
  trickles a byte inside each per-call timeout no longer resets it.
- **A cancel handle** (`tcp.cancel_new`, `cancel`, `cancel_retain`,
  `cancel_free`) that another thread or actor trips to wake a blocked
  connection. The canceller never touches the descriptor, so the owner stays
  the only closer.
- Two exact errors, `tcp.DEADLINE_EXCEEDED` and `tcp.CANCELLED`, distinct
  from `"timeout"`, a peer's close and a TLS failure.

It does **not** reach `std.http.client` or the WebSocket calls: those still
have only their own per-request timeout. Nothing here is required; these are
places it could help, not work that is planned.

Where it might apply here:

- **Record mode's upstream call** (`core/vcr.ae`) is bounded by a fixed 30 s
  per-request HTTP timeout, and goes through `std.http.client`, which the new
  API does not reach. If the proxy ever dials upstream itself over
  `std.tcp`/`tls13_client` (as the raw `tcp.connect` interop paths under
  `integration/` do), one absolute deadline per interaction would stop a
  trickling upstream from holding a recording open, and would be a natural
  thing to expose as a setting beside the existing ones.
- **Stopping the VCR while an interaction is in flight.** If a stop
  ever has to wait for an in-flight upstream call or its timeout, a cancel
  handle owned by the VCR instance (not a global: one per
  running VCR) and tripped by `stop` would end that call at once with
  `tcp.CANCELLED`, which the recorder can tell apart from an upstream
  failure and so not write a half interaction to the tape.
- **Bindings**: nothing changes in the C ABI unless a deadline or stop
  becomes a setting; if it does, it goes to all bindings together, as usual.

## License

MIT — see [LICENSE](LICENSE).
