"""HandsOn Physics classroom server: double-click to run tracking on this computer.

The free hosted server shares a tenth of a CPU, so it keeps up with only about 5 to
12 frames a second and loses fast motion. A school laptop runs the same tracking at
the full 30. This starts it, gives it a secure internet address through a free
Cloudflare quick tunnel (the web app is an https page, so it can only reach wss://
addresses), then opens a page with the link and QR code students use. Their
devices only need the link: nothing to type in Settings.

The packaged download (built by .github/workflows/classroom-server.yml) bundles
Python, OpenCV and cloudflared, so the teacher installs nothing. From a checkout:

    python classroom_server.py

Closing the window stops the server.
"""

from __future__ import annotations

import html
import io
import os
import re
import shutil
import socket
import subprocess
import sys
import threading
import time
import urllib.request
import webbrowser
from urllib.parse import quote

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

import uvicorn  # noqa: E402
from fastapi.responses import HTMLResponse  # noqa: E402

# Students reach this server through a public tunnel, so the camera debug view
# (backend/app.py) is always off here, whatever the environment says.
os.environ.pop("HANDSON_DEBUG_VIEW", None)
from app import app  # noqa: E402

APP_URL = os.environ.get("HANDSON_APP_URL", "https://handson-physics.github.io/")
TUNNEL_URL = re.compile(r"https://[a-z0-9-]+\.trycloudflare\.com")
CLOUDFLARED_PATHS = (
    r"C:\Program Files (x86)\cloudflared\cloudflared.exe",
    r"C:\Program Files\cloudflared\cloudflared.exe",
    "/opt/homebrew/bin/cloudflared",
    "/usr/local/bin/cloudflared",
)


class Status:
    """What the start page shows. Written by the tunnel thread, read by the page."""

    def __init__(self) -> None:
        self.state = "starting"  # starting, ready, failed
        self.message = "Starting the tracking server..."
        self.server_url: str | None = None  # wss://.../ws/frames
        self.student_link: str | None = None


status = Status()


def bundled(name: str) -> str | None:
    """A file shipped inside the packaged app (PyInstaller unpacks to _MEIPASS)."""
    base = getattr(sys, "_MEIPASS", None)
    if base is None:
        return None
    path = os.path.join(base, name)
    return path if os.path.isfile(path) else None


def find_cloudflared() -> str | None:
    exe = "cloudflared.exe" if os.name == "nt" else "cloudflared"
    found = bundled(exe) or shutil.which("cloudflared")
    if found:
        return found
    return next((p for p in CLOUDFLARED_PATHS if os.path.isfile(p)), None)


def free_port(preferred: int = 8000) -> int:
    for port in (preferred, 0):
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
            try:
                s.bind(("127.0.0.1", port))
                return s.getsockname()[1]
            except OSError:
                continue
    raise RuntimeError("no free port")


def student_link(server_url: str) -> str:
    return f"{APP_URL}?server={quote(server_url, safe='')}"


def wait_until_reachable(https_url: str, timeout: float = 90.0) -> bool:
    """A new quick tunnel takes a few seconds to answer. Check through it, so the
    link is only shown once it works."""
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            with urllib.request.urlopen(f"{https_url}/health", timeout=5) as reply:
                if reply.status == 200:
                    return True
        except Exception:  # DNS not there yet, 502 while the tunnel connects
            pass
        time.sleep(2)
    return False


TUNNEL_ATTEMPTS = 6
TUNNEL_RETRY_S = (5, 10, 20, 30, 45)


class Tunnel:
    """A Cloudflare quick tunnel to the server. Cloudflare sometimes refuses a new quick
    tunnel for a while (too many from one network at once), so it is retried with
    growing pauses instead of leaving the teacher with an error."""

    def __init__(self, cloudflared: str, port: int) -> None:
        self.cloudflared, self.port = cloudflared, port
        self.process: subprocess.Popen | None = None
        self.stopped = False
        threading.Thread(target=self._run, daemon=True).start()

    def stop(self) -> None:
        self.stopped = True
        if self.process is not None:
            self.process.terminate()

    def _run(self) -> None:
        for attempt in range(TUNNEL_ATTEMPTS):
            if self.stopped:
                return
            if attempt:
                pause = TUNNEL_RETRY_S[min(attempt - 1, len(TUNNEL_RETRY_S) - 1)]
                status.message = f"Cloudflare is busy, trying again in {pause} seconds..."
                time.sleep(pause)
            status.message = "Getting a secure internet address..."
            if self._attempt() or self.stopped:
                return
        status.state = "failed"
        status.message = ("The secure address could not be set up. Check this computer "
                          "is online, then close this window and start again.")

    def _attempt(self) -> bool:
        """Runs cloudflared until it exits. True once it gave an address (it then runs
        for the rest of class)."""
        flags = subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0
        self.process = subprocess.Popen(
            [self.cloudflared, "tunnel", "--no-autoupdate", "--url", f"http://127.0.0.1:{self.port}"],
            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, errors="replace",
            creationflags=flags,
        )
        shown = False
        recent: list[str] = []
        # Keep reading after the address: cloudflared logs for as long as it runs,
        # and a full pipe would stall it.
        for line in self.process.stderr:
            recent = (recent + [line.rstrip()])[-5:]
            match = TUNNEL_URL.search(line)
            if match and not shown:
                shown = True
                threading.Thread(target=announce, args=(match.group(0),), daemon=True).start()
        self.process.wait()
        if not shown and not self.stopped:
            print("cloudflared stopped without an address:")
            for line in recent:
                print("   ", line)
        return shown


def start_tunnel(port: int) -> Tunnel | None:
    cloudflared = find_cloudflared()
    if cloudflared is None:
        status.state = "failed"
        status.message = ("cloudflared is missing. Download the packaged classroom server, "
                          "which includes it, or install cloudflared.")
        return None
    return Tunnel(cloudflared, port)


def announce(https_url: str) -> None:
    status.message = "Checking the address works (this can take a minute)..."
    wait_until_reachable(https_url)
    status.server_url = https_url.replace("https://", "wss://", 1) + "/ws/frames"
    status.student_link = student_link(status.server_url)
    status.state = "ready"
    status.message = "Ready"
    print()
    print("Ready. Students open this link (or scan the QR code on the start page):")
    print(f"    {status.student_link}")
    print()
    print("Keep this window open during class. Close it to stop the server.")


def qr_svg(text: str) -> str:
    try:
        import qrcode
        import qrcode.image.svg
    except ImportError:
        return ""
    image = qrcode.make(text, image_factory=qrcode.image.svg.SvgPathImage, box_size=12, border=2)
    out = io.BytesIO()
    image.save(out)
    return out.getvalue().decode()


@app.get("/classroom/status")
def classroom_status() -> dict:
    return {"state": status.state, "message": status.message, "server_url": status.server_url,
            "student_link": status.student_link, "qr": qr_svg(status.student_link) if status.student_link else ""}


@app.get("/classroom", response_class=HTMLResponse)
def classroom_page() -> str:
    return START_PAGE.replace("{{APP_URL}}", html.escape(APP_URL))


START_PAGE = """<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>HandsOn Physics classroom server</title>
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
 body{font-family:system-ui,-apple-system,Segoe UI,sans-serif;max-width:760px;margin:40px auto;padding:0 20px;color:#1d2433;line-height:1.5}
 h1{font-size:26px;margin:0 0 4px} .sub{color:#5b6475;margin:0 0 28px}
 .card{border:1px solid #dde2ea;border-radius:14px;padding:24px;margin-bottom:20px}
 .state{font-size:18px;font-weight:600} .dot{display:inline-block;width:10px;height:10px;border-radius:50%;background:#e0a100;margin-right:8px}
 .ready .dot{background:#1f9d55} .failed .dot{background:#d33}
 .row{display:flex;gap:24px;align-items:center;flex-wrap:wrap}
 .qr svg{width:220px;height:220px}
 a.button{display:inline-block;background:#2457d6;color:#fff;text-decoration:none;padding:12px 20px;border-radius:10px;font-weight:600}
 input{width:100%;font:14px ui-monospace,monospace;padding:8px;border:1px solid #dde2ea;border-radius:8px;box-sizing:border-box}
 button{font:inherit;padding:8px 14px;border-radius:8px;border:1px solid #c5ccd8;background:#fff;cursor:pointer;margin-top:8px}
 ul{padding-left:20px} .hidden{display:none}
</style></head><body>
<h1>HandsOn Physics classroom server</h1>
<p class="sub">Tracking runs on this computer, so fast motion is followed at the full frame rate.</p>
<div class="card" id="card"><div class="state"><span class="dot"></span><span id="message">Starting...</span></div>
 <div id="ready" class="hidden">
  <div class="row" style="margin-top:18px">
   <div class="qr" id="qr"></div>
   <div style="flex:1;min-width:260px">
    <p><b>Students:</b> scan the code, or open this link on each Chromebook or phone.</p>
    <input id="link" readonly onclick="this.select()">
    <button onclick="copyLink()" id="copy">Copy link</button>
    <p style="margin-top:18px"><a class="button" id="open" target="_blank" rel="noopener">Open HandsOn Physics here</a></p>
   </div>
  </div>
 </div>
</div>
<div class="card"><b>During class</b>
<ul><li>Keep this computer on, awake and online, and keep the server window open. Closing it stops the server.</li>
<li>The link changes each time the server starts, so share the new one each class.</li>
<li>If a student sees "Can't reach", check this page still says Ready.</li></ul></div>
<script>
async function poll(){
 try{const s=await (await fetch('/classroom/status')).json();
  document.getElementById('message').textContent=s.state==='ready'?'Ready. Share the link below.':s.message;
  document.getElementById('card').className='card '+s.state;
  if(s.state==='ready'){document.getElementById('ready').classList.remove('hidden');
   document.getElementById('link').value=s.student_link;document.getElementById('open').href=s.student_link;
   document.getElementById('qr').innerHTML=s.qr;return;}
  if(s.state==='failed')return;
 }catch(e){document.getElementById('message').textContent='The server window was closed. Start it again to continue.';return;}
 setTimeout(poll,1000);}
function copyLink(){const i=document.getElementById('link');i.select();navigator.clipboard&&navigator.clipboard.writeText(i.value);
 document.getElementById('copy').textContent='Copied';}
poll();
</script></body></html>
"""


def main() -> int:
    port = free_port(int(os.environ.get("HANDSON_PORT", "8000")))
    print("HandsOn Physics classroom server")
    print("Keep this window open during class. Close it to stop the server.")
    config = uvicorn.Config(app, host="127.0.0.1", port=port, workers=1, ws_max_size=1048576,
                            log_level="warning")
    server = uvicorn.Server(config)
    tunnel = start_tunnel(port)
    page = f"http://127.0.0.1:{port}/classroom"

    def open_page() -> None:
        while not server.started:
            time.sleep(0.1)
        print(f"Start page: {page}")
        if not os.environ.get("HANDSON_NO_BROWSER"):
            webbrowser.open(page)

    threading.Thread(target=open_page, daemon=True).start()
    try:
        server.run()
    finally:
        if tunnel is not None:
            tunnel.stop()
    return 0


if __name__ == "__main__":
    sys.exit(main())
