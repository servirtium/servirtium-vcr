# Makes core_tests/tapes/firefox.har: a real browser's HAR, not a hand-written
# one, for test_vcr_har_import_browser.ae. Two origins (the app on
# 127.0.0.1:A, a "CDN" on localhost:B); the page fetches JSON, posts a
# urlencoded form and a JSON body, follows a same-origin redirect, aborts a
# slow fetch, and shows a data: image. /wait.gif holds the page's load event
# until the fetches are done, because Firefox's HAR auto-export writes the
# page's requests at its load event; /start waits 5 s first so the devtools
# (which only record once open) are open before the page loads.
#
# Made 2026-11-30 with Firefox 160.0.1 on CachyOS under Xvfb:
#   python3 har_firefox_server.py 18741 18742 &
#   xvfb-run -a firefox --no-remote --profile <dir>/prof --devtools http://127.0.0.1:18741/start
# (stop it once har/ has the export: the first file is the page's), with
# <dir>/prof/user.js:
#   user_pref("devtools.netmonitor.har.enableAutoExportToFile", true);
#   user_pref("devtools.netmonitor.har.defaultLogDir", "<dir>/har");
#   user_pref("devtools.netmonitor.har.defaultFileName", "capture-%H%M%S");
#   user_pref("devtools.netmonitor.har.includeResponseBodies", true);
#   user_pref("devtools.netmonitor.persistlog", true);
#   user_pref("browser.shell.checkDefaultBrowser", false);
#   user_pref("datareporting.policy.dataSubmissionEnabled", false);
#   user_pref("toolkit.telemetry.reportingpolicy.firstRun", false);
#   user_pref("devtools.toolbox.host", "bottom");
#   user_pref("devtools.toolbox.selectedTool", "netmonitor");
# MIT.
import http.server, json, sys, threading, time
A, B = int(sys.argv[1]), int(sys.argv[2])
PAGE = """<!doctype html><html><body><h1>har</h1>
<img src="data:image/gif;base64,R0lGODlhAQABAAAAACw="><img src="/wait.gif">
<script src="http://localhost:%d/lib.js"></script>
<script>
(async () => {
  const items = await (await fetch("/api/items?page=1")).json();
  await fetch("/api/login", {method: "POST", body: new URLSearchParams({user: "a b", pw: "x&y=z"})});
  await fetch("/api/notes", {method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify({text: "hi"})});
  await fetch("/api/old");
  const ac = new AbortController(); const p = fetch("/api/slow", {signal: ac.signal}).catch(() => {}); setTimeout(() => ac.abort(), 200); await p;
  document.title = "done " + items.length; setTimeout(() => { location.href = "/next"; }, 4000);
})();
</script></body></html>""" % B
class H(http.server.BaseHTTPRequestHandler):
    def send(self, code, ctype, body, extra=()):
        self.send_response(code); self.send_header("Content-Type", ctype); self.send_header("Content-Length", str(len(body)))
        for k, v in extra: self.send_header(k, v)
        self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        p = self.path
        if p == "/start": return self.send(200, "text/html", b"<meta http-equiv='refresh' content='5;url=/'>")
        if p == "/": return self.send(200, "text/html", PAGE.encode())
        if p == "/wait.gif": time.sleep(2.5); return self.send(200, "image/gif", b"GIF89a\x01\x00\x01\x00\x00\x00\x00;")
        if p == "/lib.js": return self.send(200, "text/javascript", b"window.lib=1;\n")
        if p.startswith("/api/items"): return self.send(200, "application/json", json.dumps(["a", "b"]).encode())
        if p == "/api/old": return self.send(302, "text/plain", b"", [("Location", "http://127.0.0.1:%d/api/items?page=1" % A)])
        if p == "/api/slow": time.sleep(3); return self.send(200, "text/plain", b"late")
        self.send(404, "text/plain", b"no")
    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0)); body = self.rfile.read(n)
        self.send(201, "application/json", json.dumps({"got": body.decode()}).encode())
    def handle_error(self, *a): pass
    def log_message(self, fmt, *a): open("req.log", "a").write((fmt % a) + "\n")
for port in (A, B):
    s = http.server.ThreadingHTTPServer(("127.0.0.1", port), H)
    threading.Thread(target=s.serve_forever, daemon=True).start()
time.sleep(3600)
