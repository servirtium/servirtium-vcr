# Servirtium 2.0.0-alpha.22

HAR import for a browser's capture, and Aether 0.958.0. Built with Aether
0.958.0 (alpha.21 was built with 0.945.0; the re-pins between were
tracking-only, and alpha.21's release libraries are unchanged in behaviour
by them).

## HAR import: one origin per tape

A browser's saved HAR holds more than one service's traffic: the page's
API, its CDN, analytics, `data:` URLs, aborted fetches and websockets.
alpha.21 turned all of it into one tape, and paths from different hosts
collided.

- **An origin to import.** `har_import` takes one:
  - the C ABI (`aether_vcr_embed_har_import`) and the CLI
    (`servirtium import <in.har> <out.md> [--origin O]`);
  - the C, C++, Crystal, D, Janet, Julia and Swift bindings, where it is
    optional if the language allows that.

  The origin is normalised: its case, a default port, a trailing path. `""`
  takes the capture's only origin. A capture of several origins with none
  named is refused, and the refusal lists each origin with its entry count.
  **This changes the ABI call's signature**, so a binding built against
  alpha.21's header must be rebuilt.
- **Skipped, and counted in the summary:**
  - entries from other origins;
  - websockets;
  - URLs that are not http(s);
  - requests with no response (aborted, blocked or failed).
- **Forms, bodies and redirects:**
  - A form saved only as `postData.params` is rebuilt, form-encoded.
  - A multipart form saved without its text, or a response saved without
    its body, is imported with a warning.
  - A same-origin `Location` is made relative, so a client following the
    redirect comes back to the playback server.

Tested on a hand-written browser-shaped capture and a real Firefox export
(`core_tests/test_vcr_har_import_browser.ae`) and in the CLI tests.

## Toolchain

- Aether 0.958.0 (`AE_PIN`, `AE_FETCH`, the release runner's `AETHER_REF`),
  and aeb v0.348.
- The names check skips any nested `target/` directory when a tree has no
  git checkout. This affects lab trees only, not the release.
