# GymMane on iPhone

This is an iOS port of [GymMane](https://github.com/InlitX/GymMane) by InlitX, based on version 2.9.0.
Same licence (GPL-3.0, see `LICENSE` and `ADDITIONAL_TERMS.md`). It is not an official release.

There are two ways to run it. Both use the same screens and the same training logic.

## 1. Home screen app: no cable, no Apple developer account

1. On the iPhone, open the app's address in **Safari**.
2. Wait a few seconds, then tap **Share** > **Add to Home Screen** > **Add**.
3. Open GymMane from the new icon, and always use that icon. Safari and the icon keep separate data.

After the first start it works without internet. Your data stays on the phone, so export a backup
from time to time (Profile > Settings > backup). Deleting the icon deletes the data.

What a home screen app can't do on iOS: widgets, Dynamic Island, Apple Health, heart rate straps,
and alerts while the phone is locked. The screen stays on during a workout so the rest timer can ring.

## 2. Native app: needs a cable once

The native build adds the widgets, the live workout on the lock screen and in the Dynamic Island,
Apple Health, heart rate straps and rest alerts with the phone locked.

1. In this repository, open **Actions** > **Build iOS app** > latest run, and download **GymMane-ipa**.
2. On Windows, install iTunes, iCloud and Sideloadly.
3. Connect the iPhone by cable once, open `GymMane.ipa` in Sideloadly and sign in there with your Apple ID.
4. On the iPhone: Settings > General > VPN & Device Management > trust your Apple ID,
   then Settings > Privacy & Security > Developer Mode > on.

With a free Apple ID the app has to be refreshed every 7 days; that can run over Wi-Fi.
To move your data over, export a backup in the home screen app and import it in the native one.

NFC tags: in the Shortcuts app, make an automation for your tag that opens `gymmane://nfc/today`.

## Not available on iOS

Writing NFC tags (needs a paid Apple account), sending straight to Instagram Stories (the normal
share sheet works), Android quick settings tiles, the Wear OS watch app and LibrePods.

## Building

- Home screen app: `node scripts/build_web.mjs /`, then `node scripts/serve_web.mjs 8123`.
- Native app: only on a Mac, or with the workflow above. Flutter 3.41.9.
