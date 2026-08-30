# FlightScope Mevo+ → Baseball

An iPhone/iPad app that reads a FlightScope Mevo+ over Bluetooth and presents
the data as **baseball** numbers instead of golf numbers: exit velocity, launch
angle, and a spray chart showing where every ball actually landed.

---

## Read this first: the Bluetooth situation

**FlightScope does not publish a public SDK or Bluetooth specification for the
Mevo+.** There is no documented third-party API for pulling live shot data off
the unit. That is a fact about the product, not a gap in this app, and it means
no one can hand you an app that is *guaranteed* to talk to your Mevo+ on first
launch without either FlightScope partner access or capturing the protocol from
a real device.

So the app is built in two halves:

| Half | Status |
|---|---|
| Everything downstream of a decoded shot — exit velocity, spray chart, ball flight physics, sessions, stats, CSV export | **Done and working.** Usable today via demo mode or manual entry. |
| The BLE frame format itself | **A configurable adapter plus a capture tool.** You point it at your unit, record real frames, and map the fields in-app — no rebuild. |

The **Capture Lab** and **Frame Decoder** screens exist precisely to close that
gap, and they are the first thing to use once you have the unit in front of you.

---

## Getting connected

1. **Quit the official FlightScope app.** A Bluetooth peripheral only talks to
   one host at a time; if FS Golf holds the connection, nothing else can see it.
2. **Device tab → Scan.** Likely units are flagged and sorted by signal
   strength. Connect.
3. The app subscribes to **every notifying characteristic** it finds. That is
   deliberate — it is how you discover which one carries shot data.
4. **Capture Lab → make sure Recording is on, then hit a few balls.**
5. Look for a frame that **only appears when you make contact.** Heartbeat and
   status traffic streams constantly; shot frames are rare. The
   "Filter by characteristic" list makes this obvious — the shot characteristic
   is usually the one with a handful of frames, not thousands.
6. **Tap that frame to expand it.** The Byte Inspector reads every offset as
   `uint16` and `float32`, both endiannesses. Scan the columns for a number that
   matches the exit velocity you actually hit — a 92 mph ball shows up as `92.0`,
   or as `920` at scale `0.1`, or `41.1` if the unit sends m/s.
7. **Frame Decoder → enter the offset, type and scale.** Then hit **Dry Run**,
   which replays your captured frames through the decoder so you can confirm the
   numbers before swinging again.
8. Once ball speed decodes, swings start recording automatically.

If the payload turns out to be JSON or `key=value` text — check the green ASCII
line under each frame — switch the decoder to that mode and map keys by name
instead. Key matching ignores case and punctuation.

**Export capture** writes the whole session's raw frames to JSON, which is the
thing to share if you want help decoding it.

---

## Reading baseball off a golf device

| Mevo+ reports | App shows | Confidence |
|---|---|---|
| Ball speed | **Exit velocity** | Direct — the radar tracks the ball either way |
| Vertical launch | **Launch angle** | Direct |
| Horizontal launch | **Spray angle** | Good, *after* aim calibration |
| Spin rate / axis | Backspin / sidespin | Only when the metallic sticker is on the ball |
| Club head speed | **Bat speed** | Indicative — the unit is looking for a club head |

Two things need your attention:

- **Aim calibration.** The Mevo+ measures direction relative to its own aim
  line, not to center field. If balls you hit up the middle plot as pulled, open
  **Setup → Aim Calibration** and dial the offset until they sit straight. Every
  stored swing re-plots as you move the slider.
- **Bat speed.** The app computes smash factor (exit velocity ÷ bat speed) and
  flags readings outside a plausible 0.9–1.6 range as unverified rather than
  presenting them as fact.

---

## The distance model

Carry is **computed here, not taken from the device** — a golf launch monitor
models a golf ball, which is a different mass, size and drag profile entirely.

The app integrates a real baseball trajectory (RK4, 1 ms steps) with:

- quadratic drag, using a velocity-dependent coefficient that captures the
  drag crisis, so slower balls are not over-flown;
- Magnus lift from backspin and sidespin, with the lift coefficient fit to the
  spin factor `S = rω/v`;
- spin decay over the flight;
- **real air density** from your elevation, temperature and humidity.

The aerodynamic constants are fit against published Statcast carry distances —
see `docs/PHYSICS.md` for the benchmark table and the residuals. Expect good
relative accuracy; the model is calibrated, not exact.

Setting elevation to Denver and the temperature to 85°F adds roughly 35 ft to a
400 ft ball, which is about the right magnitude.

---

## What's in the app

- **Live** — huge exit-velocity readout, launch angle, distance, spray, barrel
  and home-run flags, plus running session stats.
- **Spray** — full-history spray chart on a to-scale ballpark, filterable by
  exit velocity, batted-ball type, and session scope. Tap any ball for detail.
- **Sessions** — history, per-session summaries, exit velocity vs launch angle
  scatter with the barrel zone shaded, per-swing list, CSV export.
- **Device** — connect, per-characteristic subscription control, Capture Lab,
  Frame Decoder, and demo mode.
- **Setup** — handedness, aim calibration, ballpark dimensions (Little League
  through MLB, or custom), and conditions.

Stats follow Statcast conventions where they exist: hard-hit rate at 95+ mph,
the barrel definition, and average of the top 50% of exit velocities, which is a
more stable read on power than either the mean or a single best ball.

---

## Demo mode

**Device → Demo data** generates realistic swings — exit velocity drawn from a
normal distribution, launch angle correlated with contact quality, spray skewed
to the pull side. Every screen is fully usable with no hardware present, and
anything generated is tagged `simulated` so it can never be confused with a real
reading.

---

## Building

Open `FlightScopeBaseball.xcodeproj` in **Xcode 16 or later** and run.

- iOS / iPadOS 17.0+, SwiftUI, no third-party dependencies.
- The project uses file-system-synchronized groups, so new files are picked up
  automatically.
- Bluetooth requires a **real device** — the Simulator has no BLE radio. Demo
  mode works fine in the Simulator.
- Set your signing team in the target's Signing & Capabilities tab.

## Privacy

Everything stays on the device. Sessions are a JSON file in the app's own
container; nothing is uploaded anywhere.
