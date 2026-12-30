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

Either way you need a Mac with Xcode 16 or later. Open
`FlightScopeBaseball.xcodeproj`, select the FlightScopeBaseball target, and under
Signing & Capabilities choose your Apple ID as the team and change the bundle
identifier to something unique.

**If the iPhone can be plugged into the Mac (free).** Connect it, pick it at the
top of the Xcode window and press Run. With a free Apple ID the app has to be
reinstalled every 7 days.

**If the Mac is somewhere else (TestFlight).** This needs a paid Apple Developer
membership.

1. In [App Store Connect](https://appstoreconnect.apple.com), create a new iOS
   app using the bundle identifier you chose.
2. In Xcode, pick "Any iOS Device" as the destination, then Product > Archive.
3. In the window that opens, choose Distribute App > TestFlight Internal Only.
4. In App Store Connect, open the app's TestFlight tab and add yourself as an
   internal tester.
5. On the iPhone, install Apple's TestFlight app and open the invitation.

A TestFlight build works for 90 days; upload a new one to continue.

## For developers

`swift test` checks everything except the screens, on a Mac or Linux. The Mevo+
conversation lives in `FlightScopeBaseball/Mevo` and has no networking in it;
`Connection/MevoConnection.swift` joins it to the network. Protocol knowledge
comes from [ironsight](https://github.com/divotmaker/ironsight); see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
