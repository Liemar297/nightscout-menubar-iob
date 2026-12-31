# Nightscout menu bar with IOB

A tiny macOS menu bar app for **everyone using Nightscout**. It shows your current glucose, trend arrow and **IOB** next to the clock, e.g. `128 →  1.2 U`.

**[⬇ Download the app (zip)](https://github.com/Liemar297/nightscout-menubar-iob/releases/latest/download/Blutzucker-MenuBar-IOB.zip)** – no GitHub account needed.

## What it does
- Glucose, trend arrow and IOB in the menu bar; updates every minute and right after the Mac wakes up.
- Turns orange when the last reading is older than 15 minutes.
- Click it for the time of the reading, IOB, COB, refresh, settings and quit.
- mg/dl or mmol/l; IOB in the menu bar can be switched off.
- English, or German on a Mac set to German.
- Your Nightscout URL and token are stored only in the macOS keychain. The app talks only to your own Nightscout site.

## What you need
- macOS 13 (Ventura) or newer, Apple Silicon or Intel.
- A Nightscout site with your glucose data. The sensor doesn't matter (Dexcom, Libre, …) – the app only reads Nightscout.
- IOB/COB appear if your system uploads them to the device status: iAPS, Trio, AndroidAPS (`openaps.iob.iob`, `openaps.suggested.COB`) or Loop (`loop.iob.iob`, `loop.cob.cob`). Without a loop system you simply see glucose and trend.
- Your Nightscout URL and, if your site is protected, a token with read access.

### Read-only token
1. Nightscout menu > **Admin Tools**.
2. **Subjects** > **Add new Subject**, name e.g. `menubar`, role `readable`, save.
3. Copy the access token shown next to it (`menubar-…`). It can only read.

## Install
1. Download the zip, double-click it, move **Blutzucker** into Applications.
2. Open it. macOS says it can't check the app, because it is not notarised by Apple. Click **Done**.
3. **System Settings > Privacy & Security**, scroll down, click **Open Anyway** next to "Blutzucker", confirm. Only once.
4. Enter your Nightscout URL and token in the settings window, choose the unit, save.
5. The app adds itself as a login item. Switch that off in its menu ("Open at login") if you like.

## Build it yourself
Needs the Xcode command line tools (`xcode-select --install`).
```sh
./build.sh
```
This compiles `Blutzucker.swift` for Apple Silicon and Intel, signs it ad hoc and creates `Blutzucker.app` and `Blutzucker.zip`.

## Thanks
A big thank you to the iAPS developers and the whole open-source diabetes community – this little app only exists because of your work.

## Please note
A free hobby project, **not a medical device**. Don't make treatment decisions based on it – always check your phone / iAPS. No warranty, no support (see LICENSE).
