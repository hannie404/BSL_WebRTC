<div align="center">
  <img alt="Studio Five: a no-login, five-seat WebRTC mesh video call with WebSocket signaling in BSL v1.3.4" width="100%" src="assets/readme/hero.svg">
  <img alt="Signal line: one join handshake every 3 seconds" width="100%" src="assets/readme/pulse.svg">
</div>

<p align="center">
  <b>Studio Five</b> turns the two-person <a href="https://github.com/msuiit-ph/BSL_WebRTC">BSL_WebRTC</a> starter into a <b>five-seat, no-login mesh video call</b>.<br>
  The signaling server is written in the <a href="https://github.com/bonezegei/Bonezegei_Scripting_Language">Bonezegei Scripting Language</a> <b>v1.3.4</b>; audio and video go straight from browser to browser.
</p>

<p align="center">
  <a href="#-run-it">Run it</a> ·
  <a href="#-how-it-works">How it works</a> ·
  <a href="#-screenshots">Screenshots</a> ·
  <a href="#-terminal-output">Terminal output</a> ·
  <a href="#-team">Team</a> ·
  <a href="#-demo-video">Demo video</a>
</p>

---

## ▍ What changed from the starter

| | Starter (`msuiit-ph/BSL_WebRTC`) | Studio Five (this fork) |
|---|---|---|
| **Runtime** | BSL (any) | **BSL v1.3.4**, uses the new `try / catch` to drop malformed frames instead of crashing |
| **People per call** | 2 (`peer1`, `peer2`) | **5 seats**; a 6th person gets a clean `full` message |
| **Topology** | 1 peer connection | **Full mesh**: every pair links directly (5 people = 10 links) |
| **Signaling** | Blind forward to "the other peer" | **Addressed relay**: `{"to": id}` for one peer, `{"to": -1}` for everyone |
| **Room state** | none | `GET /room` returns live seat occupancy for the lobby |
| **Login** | none | none: pick a call sign, stored only in your browser |
| **UI** | Two `<video>` boxes and two buttons | Full redesign (below): lobby, responsive 1–5 grid, spotlight, lower-third labels, status readouts, signal log, light/dark |
| **TLS keys** | Committed to the repo | **Ignored** (`cert/`, `*.pem`, `*.key`), generated per machine with [`tools/make-cert.sh`](tools/make-cert.sh) |

## ▍ Run it

> **Requires** the Bonezegei Scripting Language **v1.3.4** ([Microsoft Store](https://apps.microsoft.com/store/detail/XP9LZSQ13RSLNN) · [Linux .deb](https://github.com/bonezegei/Bonezegei_Scripting_Language/tree/main/Release/Latest)) and OpenSSL (bundled with Git for Windows).

```bash
# 1 · check the runtime
bonezegei --version               # → Bonezegei Script Interpreter v1.3.4

# 2 · make a local certificate (cert/ is git-ignored)
bash tools/make-cert.sh                 # localhost only
bash tools/make-cert.sh 192.168.1.20    # + your LAN IP, so phones/laptops on Wi-Fi can join

# 3 · install the http package, then start the server
bzg install
bzg run

# 4 · open it
https://localhost            # on this computer
https://<your-LAN-IP>        # everyone else on the same network
```

The certificate is self-signed, so each browser shows a warning once: choose **Advanced → Proceed**. Camera and mic only work over HTTPS, which is why the server runs on `https://` (port 443). Virtual backgrounds download the segmentation engine (about 10 MB) the first time you pick one, so that step needs internet; the call itself works on a LAN without it.

<details>
<summary><b>Testing with your group on other devices</b></summary>

- **Same Wi-Fi:** run `bash tools/make-cert.sh <LAN-IP>` (find it with `ipconfig` / `ip addr`), restart `bzg run`, then share `https://<LAN-IP>`. Allow port 443 through the firewall if Windows asks.
- **Different networks:** use a GitHub Codespace or any cloud VM, forward port **443** as public, and share that URL. Peers behind strict NATs may also need a TURN server; add it to `ICE_SERVERS` in `public/index.html`.
- **Solo testing:** open the link in two browser tabs, or on your laptop + phone. Mute one tab's mic first so the two don't feed back through your speakers.
</details>

## ▍ How it works

<div align="center">
  <img alt="Architecture: the BSL server relays signaling over WebSocket to five browsers, which stream media to each other over ten peer-to-peer links" width="100%" src="assets/readme/mesh.svg">
</div>

### `app.bzg`: the BSL signaling server

The server keeps one array, `seats = [-1, -1, -1, -1, -1]`, and never touches media.

| Event | What the server does |
|---|---|
| `onConnect(id, "/signal")` | Puts the client in the first free seat and sends it `welcome` with the **roster** of who is already there. Everyone else gets `peer-joined`. No seat left → `{"type":"full"}`. |
| `onData(message, id)` | Reads only the `to` field (`parseJSON(message).to` inside `try / catch`), then forwards the **untouched** message wrapped as `{"from": id, "msg": …}`. SDP is never re-serialised. |
| `onDisconnect(id)` | Frees the seat and tells the rest `peer-left`. |
| `GET /room` | `{"peers":2,"max":5,"seats":[1,1,0,0,0]}`: powers the lobby's live seat counter and the "house full" stamp. |

<details>
<summary><b>Wire protocol</b></summary>

```jsonc
// server → client
{"type":"welcome","id":7,"seat":2,"max":5,"peers":[{"id":3,"seat":1}]}
{"type":"peer-joined","id":9,"seat":3}
{"type":"peer-left","id":9,"seat":3}
{"type":"full","max":5}
{"from":3,"msg":{ /* whatever client 3 sent */ }}

// client → server
{"to":3,  "kind":"offer",  "description":{…}}   // one peer
{"to":3,  "kind":"answer", "description":{…}}
{"to":3,  "kind":"ice",    "candidate":{…}}
{"to":-1, "kind":"hello",  "name":"Annie","mic":true,"cam":true}   // everyone
{"to":-1, "kind":"state",  "mic":false,"cam":true,"share":false}
{"to":-2}                                        // "resend my welcome" (lost-frame recovery)
```

> BSL note: on a `parseJSON` result, `.type` returns the value's *type* (`object`), not a field called `type`. That's why clients address messages with `to` and label them with `kind`.
</details>

### `public/index.html`: the mesh client

- **Who offers?** Only the newcomer. On `welcome` it opens one `RTCPeerConnection` per person already seated and sends each an offer; existing peers only answer. With one offerer per pair there's never a glare (both sides offering at once).
- **Tracks without renegotiation.** Each connection gets fixed audio and video transceivers. Muting, turning the camera off, or switching to a screen share are all `sender.replaceTrack()`, so the 10 links never renegotiate.
- **Camera off means really off.** Turning the camera off stops the device (the camera light goes out), and the peers see your initials instead of a frozen frame.
- **Virtual backgrounds, on your device.** The raw camera feeds MediaPipe's selfie segmenter (`@mediapipe/tasks-vision`, loaded from jsDelivr the first time; GPU with a CPU fallback). Each frame is composited on a canvas as background, then you, cut out with a softened mask. The canvas becomes the video track you send, at 960×540 / 30 fps. A Web Worker drives the frame clock, so the effect keeps running when the tab is in the background. Only the finished video leaves the browser.
- **Resilience.** Early ICE candidates are queued until the remote description lands; a `failed` link retries with an ICE restart (up to 3×); if a `welcome` is ever lost, the client asks for it again.

## ▍ The redesign

The UI is built around one idea: **the call is a five-camera broadcast control room.**

| Element | In the app |
|---|---|
| **Seat rail** | Five channel chips (`CAM 1`–`CAM 5`) with a tally light: green linked, amber patching, red speaking. |
| **Readout strip** | Timecode since you joined · seats `n/5` · your mesh links `connected/total` · WebSocket state · route. |
| **Multiviewer grid** | Lays itself out for 1–5 people (1, 2-up, 3-up, 2×2, 3+2), with a portrait layout on phones. A Standby colour-bars card holds the invite link while you're alone. |
| **Lower thirds** | Skewed name plates with a live mic meter and a muted icon; your own plate is red. |
| **Tile readouts** | Resolution · fps · round-trip time per peer, read from `getStats()` every 2 s. |
| **Spotlight** | One program monitor plus a preview strip. It follows the active speaker, or pin anyone (double-click a tile). |
| **Green room (lobby)** | Live preview (colour bars when there's no signal), camera / mic / speaker pickers right under it, mic level meter, a pre-flight checklist (camera · mic · background), live seat count, "House full" stamp, one-click invite link. |
| **Settings → Video** | Choose the camera, send quality (360p / 720p / 1080p) and whether your own preview is mirrored. Switching cameras mid-call swaps the track for everyone without dropping the call. |
| **Settings → Audio** | Choose the microphone and speaker, watch a live input meter (it works even while muted), **record 5 s and hear yourself played back**, play a test chime on the chosen speaker, and toggle echo cancellation, noise suppression and automatic gain. |
| **Settings → Background** | **Blur** (light / strong), **solid colours**, **pictures** (six original scenes drawn in code, plus *upload your own*), and **animated** backgrounds (Aurora, Neon grid, Bokeh, Colour bars, Lava lamp). |
| **Signal log** | A drawer showing every WebSocket message in and out, from `welcome` through `connected`. IP addresses are masked so screen recordings stay safe. |
| **Control desk** | Mic `M`, Camera `V`, Share screen `S`, Effects `B`, Spotlight `L`, Log `G`, Settings `,`, Leave. |
| **Theme** | Dark and light, following your system setting, with a manual toggle. Respects reduced-motion. |

## ▍ Screenshots

<table>
  <tr>
    <td colspan="2"><img alt="Five people in the call" src="docs/screenshots/call-five.png"><br><sub><b>Five seats, ten links.</b> Every tile shows its own resolution, fps and round trip; the speaking seat's tally turns red.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img alt="Lobby" src="docs/screenshots/lobby.png"><br><sub><b>Green room.</b> Preview with an animated background, device pickers, pre-flight check, live seat count.</sub></td>
    <td width="50%"><img alt="Room full" src="docs/screenshots/house-full.png"><br><sub><b>House full.</b> The 6th person is stopped in the lobby.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img alt="Background settings" src="docs/screenshots/settings-background.png"><br><sub><b>Settings → Background.</b> Blur, solids, pictures, animated, or upload your own.</sub></td>
    <td width="50%"><img alt="Audio settings" src="docs/screenshots/settings-audio.png"><br><sub><b>Settings → Audio.</b> Mic and speaker pickers, live meter, record-and-play-back test.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img alt="Spotlight layout" src="docs/screenshots/spotlight.png"><br><sub><b>Spotlight.</b> Follows the active speaker; pin with a double-click.</sub></td>
    <td width="50%"><img alt="Signal log in light theme" src="docs/screenshots/signal-log.png"><br><sub><b>Signal log.</b> The WebSocket handshake, live (light theme).</sub></td>
  </tr>
  <tr>
    <td width="50%"><img alt="Light theme call" src="docs/screenshots/call-light.png"><br><sub><b>Light theme.</b></sub></td>
    <td width="50%" align="center"><img alt="Phone layout during a call" src="docs/screenshots/mobile-call.png" width="46%"> <img alt="Phone lobby" src="docs/screenshots/mobile-lobby.png" width="46%"><br><sub><b>Phone layout.</b></sub></td>
  </tr>
</table>

<sub>Screenshots use Chrome's built-in test camera (the green pattern). The demo video shows the real group call.</sub>

## ▍ Terminal output

```text
> bonezegei --version
Bonezegei Script Interpreter v1.3.4
Author: Jofel A. Batutay (Bonezegei)
Build Version: v1.3.4a (New Repo)
Platform: Windows
```

```text
> bzg install
Reading dependencies from package.json...
 Installed  'http' for arch=x86
```

```text
> bzg run
Running 1 script(s) concurrently...
[bzg run] Starting 'start': bonezegei app.bzg
Studio Five signaling on https://localhost (max 5 seats, WebSocket path /signal)
[signal 1/5] client 0 took seat 1
[signal 2/5] client 1 took seat 2
[signal 3/5] client 2 took seat 3
[signal 4/5] client 3 took seat 4
[signal 5/5] client 4 took seat 5
[signal 5/5] client 5 turned away: room full
[signal 4/5] client 4 left seat 5
[signal 3/5] client 0 left seat 1
```

## ▍ Verified

| Check | Result |
|---|---|
| 5 browsers join one after another | every participant reaches **4/4 links** (10 links total), repeated over 10 rounds |
| 6th browser | stopped in the lobby: "Every seat is taken (5 of 5)" |
| Mic / camera off | the other 4 see the muted icon and the initials card within about 1 s |
| Someone leaves | their seat frees up, the rest re-layout to 4, and the next joiner reuses the seat |
| Malformed frame | dropped by `try / catch`; the server keeps running |
| 6 KB SDP through the relay | arrives byte-for-byte |

## ▍ Files

```text
app.bzg                BSL v1.3.4 signaling server (seats, relay, /room)
public/index.html      the whole client: UI, WebRTC mesh, signaling
tools/make-cert.sh     self-signed cert for localhost + optional LAN IPs
assets/readme/         the SVG cards in this README
docs/screenshots/      UI captures
.gitignore             cert/, *.pem, *.key, lib/
```

## ▍ Team

| Member | GitHub | Contributions |
|---|---|---|
| Annie Neshreen | [@hannie404](https://github.com/hannie404) | Five-seat mesh signaling in `app.bzg` and the WebRTC mesh client, control-room redesign, mic meters, screen sharing, tile stats, signal log, device pickers, video settings, stalled-link recovery, TLS setup |
| Theo Mata | [@theomata](https://github.com/theomata) | Backend: `GET /room` seat occupancy and lost-welcome recovery; spotlight layout with pinning and active speaker |
| Jian Leigh L. Brigondo | [@jianleighqq](https://github.com/jianleighqq) | Audio settings (mic/speaker choice, mic and speaker tests, processing toggles) and virtual backgrounds |
| A-Tasneem-M | [@A-Tasneem-M](https://github.com/A-Tasneem-M) | Light/dark theme toggle; documentation: README, SVG cards, screenshots |

## ▍ Demo video

**▶ [Watch the live test](#)**: all group members on the call at the same time. _(Link added after recording.)_

---

<div align="center">
  <a href="https://github.com/bonezegei/Bonezegei_Scripting_Language"><img alt="Built on the Bonezegei Scripting Language v1.3.4 by Jofel A. Batutay; forked from msuiit-ph/BSL_WebRTC; star the BSL repository" width="100%" src="assets/readme/credits.svg"></a>
</div>
