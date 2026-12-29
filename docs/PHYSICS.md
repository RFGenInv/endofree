# The batted-ball model

Carry distance in this app is **computed, not read off the device**. A golf
launch monitor's distance figures model a golf ball — 45.9 g, 42.7 mm, dimpled,
spinning at 2–10k rpm. A baseball is 145 g and 74 mm with raised seams. Feeding
baseball launch conditions into a golf carry model gives numbers that are wrong
by a wide and non-constant margin, so the app integrates its own trajectory.

## The model

Fourth-order Runge–Kutta, 1 ms fixed step, in field coordinates
(`x` toward right field, `y` toward center, `z` up), from a contact height of
3 ft. Forces:

**Gravity** — 9.80665 m/s².

**Drag** — `F_d = ½ρAC_d·v²`, opposing velocity.

`C_d` is velocity-dependent. A baseball passes through its drag crisis in the
*middle* of the batted-ball speed range, so a single coefficient cannot fit both
ends: one tuned to a 105 mph homer over-flies an 80 mph flare by 40+ ft. The app
uses a sigmoid,

```
C_d(v) = 0.30 + (0.52 − 0.30) / (1 + exp((v − 34.8) / 3.0))     v in m/s
```

approaching 0.52 pre-crisis and 0.30 post-crisis.

**Magnus lift** — `F_m = ½ρAC_l·v²·(ω̂ × v̂)`, with the lift coefficient fit to
the spin factor `S = rω/v` using Nathan's piecewise form:

```
C_l = 1.6·S              S ≤ 0.1
C_l = 0.09 + 0.6·S       S > 0.1
```

The spin axis is built in field coordinates: backspin about the horizontal axis
perpendicular to the ball's heading (so it lifts), sidespin about `−ẑ` (so
positive sidespin curves toward right field). Spin decays with a 30 s time
constant — small over a 5 s flight, but free to include.

**Air density** — from the barometric formula at your elevation, with a
Tetens vapour-pressure correction. Dry and moist partial pressures are summed
separately because they have different specific gas constants. Humid air is
*less* dense than dry air; water vapour is lighter than the nitrogen it
displaces.

Ball constants: 0.145 kg, 0.0369 m radius (9.125 in circumference).

## Calibration

`C_d` low/high, the transition speed and its width were fit by coordinate
descent against seven approximate carry distances, **under physical bounds** —
post-crisis `C_d` constrained to 0.30–0.36, pre-crisis to 0.45–0.58, transition
to 28–40 m/s, width ≥ 3 m/s.

An unconstrained fit reaches 6.1 ft RMS, but does it with `C_d_low = 0.20` and a
1.15 m/s transition — a switch rather than a drag crisis, and unphysical for a
baseball. Since the benchmark distances themselves carry roughly ±15 ft of
uncertainty, that fit is fitting noise and would extrapolate badly outside the
benchmark range. The bounded fit is shipped instead.

**These reference distances are not measurements.** They are round-number
estimates of typical carry, written down from general knowledge rather than
taken from a dataset. The fit makes the model sensible, not verified; replacing
them with real tracked distances would be the best improvement to make here.

| Launch conditions | Model | Estimate | Diff |
|---|---:|---:|---:|
| 103 mph, 27°, 2400 rpm | 397.0 ft | 400 ft | −3.0 |
| 95 mph, 25°, 2200 rpm | 348.4 ft | 345 ft | +3.4 |
| 110 mph, 28°, 2500 rpm | 434.2 ft | 445 ft | −10.8 |
| 90 mph, 20°, 2000 rpm | 303.1 ft | 285 ft | +18.1 |
| 100 mph, 30°, 2400 rpm | 379.4 ft | 390 ft | −10.6 |
| 115 mph, 30°, 2600 rpm | 456.0 ft | 470 ft | −14.0 |
| 80 mph, 25°, 1800 rpm | 260.3 ft | 235 ft | +25.3 |

**RMS difference 14.2 ft** from those estimates. That is agreement with rough
numbers, not a measured accuracy, so treat distances as ballpark figures and
use them mainly to compare your own swings.

## Independent sanity checks

These were not fit against, so agreement is evidence the model behaves:

- **Optimal launch angle** peaks at 25–30° at 100 mph, matching the real-world
  optimum. A model with bad lift or drag puts the peak in the wrong place.
- **Denver**, 5280 ft at 85 °F, adds **+35 ft** to a 380 ft ball (air density
  79.7% of standard) — the right order of magnitude for the well-known Coors
  effect.
- **Cold air**, 40 °F at sea level, costs **−10 ft**.
- **Sign conventions**: spray −30° lands 188 ft to the left, +30° lands 188 ft
  to the right; +800 rpm sidespin pushes the ball 36 ft toward right field, −800
  rpm the mirror image.
- **Edge cases** terminate cleanly: zero exit velocity gives zero carry, a −20°
  chopper travels 7.6 ft, and a 89° pop-up reaches a 262 ft apex without the
  integrator diverging.

## Tuning it yourself

The constants live in `TrajectorySolver.Constants`. If you can measure real
carry distances — a marked field, a rangefinder — and the app is consistently
long or short, `dragLow` is the knob: raising it shortens everything, most
strongly at high speed.

Note that the app's **fence and home-run calls** use the distances you enter in
Setup → Ballpark, so getting those right matters at least as much as the
aerodynamics.
