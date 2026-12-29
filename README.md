# Mevo+ for baseball

An iPhone and iPad app that connects to a FlightScope Mevo+ and shows baseball
hits off a tee: exit velocity in mph, launch angle, distance in feet, and a
baseball field showing where each ball went.

> **Not yet tried on a real Mevo+.** The connection has been tested against a
> simulated unit replaying recorded FlightScope messages. The first session with
> your own unit is the real test.

## Connecting

1. Turn on the Mevo+ and fully close the FS Golf app.
2. In the iPhone's Settings, join the Wi-Fi network starting with `FS M2`. The
   password is the serial number on the unit. Stay connected if it warns there
   is no internet.
3. In this app, open the **Mevo+** tab, check the three setup values, and tap
   **Connect**. Allow Local Network access when asked.
4. Wait for "Ready. Hit away!", which can take up to a minute.

If it doesn't connect, open **Connection log** in the same tab and share it. It
contains no serial numbers or passwords.

## What is measured and what is worked out

| Shown | Where it comes from |
|---|---|
| Exit velocity, launch angle, direction | Measured by the Mevo+ |
| Distance and landing spot | Calculated for a baseball; a rough estimate |
| Bat speed | Measured, but by a radar built to see golf clubs |

When you hit into a net, the field shows where the ball *would* have landed.
See [docs/PHYSICS.md](docs/PHYSICS.md) for how distance is calculated.

## Installing

You need a Mac with Xcode 16 or later. Open `FlightScopeBaseball.xcodeproj`,
choose your Apple ID under Signing & Capabilities, change the bundle identifier
to something unique, plug in your iPhone (iOS 17 or later) and press Run. With a
free Apple ID the app has to be reinstalled every 7 days.

## For developers

`swift test` checks everything except the screens, on a Mac or Linux. The Mevo+
conversation lives in `FlightScopeBaseball/Mevo` and has no networking in it;
`Connection/MevoConnection.swift` joins it to the network. Protocol knowledge
comes from [ironsight](https://github.com/divotmaker/ironsight); see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
