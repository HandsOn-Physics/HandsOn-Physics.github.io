# HandsOn Physics app (Flutter, for the browser)

HandsOn Physics runs in a web browser: on a laptop, a Chromebook or a
phone. The camera watches an experiment, frames stream to the backend over
a WebSocket, and the app draws the physics it gets back (velocity,
acceleration, forces) over the live picture, with charts and energy bars
underneath.

The message format between app and backend is in
[`../docs/protocol.md`](../docs/protocol.md). Change it there first, then in
`lib/models/`.

## Open it

**[handson-physics.github.io](https://handson-physics.github.io/)**
runs the latest `main`, nothing to install. Open the link and allow camera
access. It is rebuilt each time `main` changes
(`../.github/workflows/deploy-web.yml`).

## In a classroom

- **Browsers.** Current Chrome, Edge, Firefox and Safari, on Chromebooks,
  Windows and Mac laptops, Android phones and iPhones. The camera only
  works on https pages, which GitHub Pages is.
- **Which camera.** Phones start with the back camera. Settings > Camera
  lists every camera (a USB webcam, a phone's front camera) and remembers
  the choice on that device.
- **Links for students.** On the home screen, **Copy a link for students**
  under an experiment copies a link like
  `https://handson-physics.github.io/#/experiments/pendulum` that opens it directly.
  Learn pages have their own links too, such as `#/learn/free-fall`.
- **Install it.** Chrome and Edge offer Install app in the address bar, so
  it opens in its own window on a Chromebook. On a phone, Add to Home
  Screen does the same.
- **No internet beyond the page.** The build bundles its rendering engine
  (`--no-web-resources-cdn`), so a school network only needs to allow
  github.io and the backend.

## Adding an experiment

Each experiment lives in one file in `lib/experiments/`, listed in
`lib/experiments/catalog.dart`. See
[`../docs/adding-an-experiment.md`](../docs/adding-an-experiment.md).

## Run it

To work on the app, you need Flutter 3.47 or newer on the stable channel (`flutter --version`;
update with `flutter upgrade`). Then, from `mobile/`:

```bash
flutter pub get
```

### In Chrome (any laptop, no phone needed)

```bash
flutter run -d chrome
```

It streams the laptop's webcam to the hosted backend (see
[Against the backend](#against-the-backend)). To see a phone-sized window, open Chrome DevTools and turn on the device
toolbar (iPhone 12/13/14 is 390 x 844).

### On a phone

A phone browser needs an https page before it allows the camera, so test
on a phone through the published link, or build and serve the app over a
tunnel. To see a phone-sized window on a laptop, use Chrome's device
toolbar as above.

### Against the backend

The backend is hosted on Render (`../render.yaml`), and the app streams to
it by default. Opening Settings tests the connection straight away. Nothing
to run on a laptop.

- If nobody has used it for 15 minutes the server is asleep, and the first
  connection takes up to a minute. The app waits and says so.
- Laptops without a webcam have no camera. The app
  then streams a test video instead: a red ball swinging on a string, which
  the backend tracks like a real one.

To deploy it the first time (one teammate, once): sign in to
[render.com](https://render.com) with GitHub, choose New > Blueprint, and
pick this repo. If the URL Render gives is not
`handson-physics-backend.onrender.com`, update `defaultBackendUrl` in
`lib/core/config/app_config.dart`.

#### Faster: a laptop backend

The hosted server is free, so it is slow: a frame takes 100 to 300 ms to
come back and the app gets 4 to 9 frames a second, which loses a ball
thrown at any real speed. A laptop answers in 20 to 40 ms at the full 30
frames a second.

1. On the laptop, after the backend's setup (`../backend/README.md`),
   install cloudflared once (`winget install Cloudflare.cloudflared`), then
   run this from `backend/`:

   ```bash
   python serve_lan.py --tunnel
   ```

   It prints two kinds of address:

   - `wss://name.trycloudflare.com/ws/frames` goes through a free
     Cloudflare tunnel. Use it in the web app, which as an https page can
     only open `wss://` connections. It works from any network, adds about
     15 ms, and changes every time the command starts.
   - `ws://192.168.1.20:8000/ws/frames` goes straight over the Wi-Fi. A
     browser on the same laptop (`http://localhost`) can use it; an https
     page can't. Without `--tunnel`, this is the only one.

2. In the app's Settings, enter the address and press **Test connection**.
   The name or IP on its own is enough: `name.trycloudflare.com` or
   `192.168.1.20`. A new tunnel address can take a minute to start
   working. **Use the hosted backend** switches back.

If the test fails:

- With the tunnel, check the laptop's terminal: the server and the tunnel
  stop when it closes, and the next start prints a new address.
- Open `http://192.168.1.20:8000/health` (with the laptop's address) in the
  phone's browser. If that fails too, the phone can't reach the laptop.
- On Windows, allow Python through the firewall on private networks, and
  set the Wi-Fi to Private (Settings > Network & internet).
- Venue Wi-Fi often keeps devices apart. Use the tunnel, or turn on Mobile
  Hotspot on the Windows laptop, join it from the phone, and use
  `192.168.137.1`.

Chrome on the laptop itself can use `ws://localhost:8000/ws/frames`.

Wherever it can, the camera runs at 60 frames a second, so a moving ball
smears less. In a dim room the picture gets darker or grainier; more light
fixes that.

To set the address at build time instead:

```bash
flutter run --dart-define=BACKEND_URL=ws://192.168.1.20:8000/ws/frames
```

The backend's own README (`../backend/README.md`) says how to start it. To
work on the app without it, `tool/mock_server.py` speaks the same protocol on
the same port and path and sends back a made-up trajectory. Point Settings at
`ws://localhost:8000/ws/frames`:

```bash
pip install websockets
python tool/mock_server.py
```

## Check your work

```bash
dart format lib test
```

```bash
flutter analyze
```

```bash
flutter test
```

The live test streams a drawn red ball to a running backend, and checks that
it finds the ball and measures its speed. It is skipped unless you give it an
address:

```bash
LIVE_BACKEND_URL=ws://localhost:8000/ws/frames flutter test test/integration
```

Against the mock server, add `LIVE_BACKEND_MOCK=1`. The mock ignores the
image, so only the connection checks run.

## Debug log

The app keeps a hidden log of what it does, so you can see what happened
when an experiment goes wrong. To get it, press the copy button in the
experiment screen's top bar, or "Copy log" on a backend error banner, or
"Copy debug log" in Settings. Then paste it into chat or an issue. Settings
also shows how many entries there are, and "Clear" empties it.

Each line has the time, the seconds since the experiment started, a level
(`D` detail, `I` info, `W` warning, `E` error), the method and `file:line`
that logged it, then the message:

```text
14:02:07.415 +3.204s I SessionController._sendConfig (state/session_controller.dart:512) Config (session start): {"type":"config",...}
```

A web release build minifies method names, so there the caller shows as
`?`. Debug builds show it in full.

The copy starts with the app and protocol versions, the platform, and the
current backend, mode, mass and calibration. Each experiment starts with a
`======== Session N ========` line. It logs the camera and connection
opening and closing, every config sent, every frame sent and every reply
(with round trip and backend time), backend errors with where they
happened, tracking found and lost, setup and settings changes, screens
opened, uncaught errors and anything printed. It keeps the last 20,000
lines, about eleven minutes of an experiment. In `flutter run` the same
lines are printed as they happen.

## How the code is laid out

Each layer only uses the layers below it in this list, so you can read the
app from the bottom up.

| Folder | What lives there |
|---|---|
| `lib/models/` | Plain Dart types that mirror `docs/protocol.md`: `PhysicsState`, `SessionConfig`, `Calibration`, `Vec2`. No Flutter. |
| `lib/services/camera/` | `FrameSource`: start the camera, grab a JPEG frame, show a preview. The browser camera (`web_frame_source.dart`), an opened video file, and a drawn test video (`test_video_`) for devices with no camera. |
| `lib/services/network/` | `PhysicsSocket`: the WebSocket client, with reconnect and flow control. |
| `lib/state/` | Riverpod controllers: experiment settings, calibration, the running session, and the rolling telemetry buffer for charts. |
| `lib/experiments/` | One file per experiment: its home screen copy, lesson, preview simulation, symbol and theory check, listed in `catalog.dart`. Screens ask the catalog instead of switching on the mode. |
| `lib/features/` | One folder per screen: `home`, `calibration`, `experiment`, `settings`. Screen-only widgets sit in each `widgets/`. The moving diagrams on the home screen (`PreviewPhysics`) only illustrate each experiment; every measurement comes from the backend. |
| `lib/core/` | App-wide pieces: config constants, routes, theme tokens, icons. |
| `test/` | Mirrors `lib/`. `test/widgets/app_flow_test.dart` clicks through the whole flow at phone and laptop sizes, with a fake camera. |

### What happens when you press Start

1. `SessionController.start()` opens the camera, builds a `SessionConfig`
   from the settings and calibration, and opens a `PhysicsSocket`.
2. It sends the newest camera frame up to 30 times a second (the camera
   itself runs at 60). It keeps enough frames waiting for an answer to cover
   one round trip (2 at first, at most 32). The backend works on the newest
   frame only, so the picture never lags behind.
3. Each `state` message from the backend lands in `SessionState.latest` and
   in the `TelemetryBuffer`.
4. `ExperimentStage` maps the backend's frame pixels to screen pixels
   (`CoordinateMapper`), eases the arrows towards the new values
   (`OverlayFrame`), and paints them (`VectorOverlayPainter`).

## Design rules

- Colour means a physical quantity, and only that: velocity green,
  acceleration red, forces blue and yellow. Everything else is neutral.
  The colours live in `lib/core/theme/tokens.dart`; never hard-code one.
- One type family (Archivo). Physics symbols are italic, like a textbook.
- Panels use a 14 px radius, buttons and chips are full pills.
- Copy is sentence case, says what happens ("Start experiment", not
  "Submit"), and avoids em dashes.
- Every animation checks `MediaQuery.disableAnimations`.
