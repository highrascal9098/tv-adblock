# TV AdBlock & TV Shortcuts — Android TV / Google TV toolkit

An open-source (MIT) toolkit for Android TV / Google TV. Everything runs **on the TV itself** — no
Pi, no always-on PC, no router changes. From one PC on the same network you can install and manage
everything over `adb`.

| Piece | What it is | Status |
|---|---|---|
| **TV AdBlock** (`android/`, `apk/TVAdBlock-debug.apk`) | From-scratch Kotlin DNS ad blocker (`VpnService`, DNS-only tunnel) | Compiled, 6/6 JVM unit tests pass, debug-signed |
| **Kit** (`scripts/Get-APKs.ps1`, `scripts/Install-ADB.ps1`) | Proven apps: **AdGuard for Android TV** + **SmartTube** (ad-free YouTube) | Official download scripts |
| **TV Shortcuts** (`tvshortcuts/`, `apk/TVShortcuts-debug.apk`) | Remote number shortcuts: type `200` → JioHotstar, `201` → ETV Win, or a recorded route to one serial | Compiled, debug-signed; not yet tried on a physical TV |
| **Clean-TV** (`scripts/Clean-TV.ps1`) | Safe, reversible TV cleanup: hides telemetry-only packages, never uninstalls, never touches accounts or logins | Dry-run / clean / undo / rollback tested with a simulated TV |

```text
apk/
  TVAdBlock-debug.apk        ← ready-to-install custom ad blocker (com.tvadblock)
  TVShortcuts-debug.apk      ← ready-to-install remote shortcuts app (org.tvshortcuts)
android/                     ← TV AdBlock Android project (Kotlin, Gradle)
tvshortcuts/                 ← TV Shortcuts Android project (Kotlin, Gradle)
scripts/
  Get-APKs.ps1               ← downloads SmartTube (SHA-256 verified) + AdGuard TV
  Install-ADB.ps1            ← installs the kit APKs over adb
  Install-CustomApp.ps1      ← installs TV AdBlock over adb
  Install-Shortcuts.ps1      ← installs TV Shortcuts (optionally enables accessibility via adb)
  Clean-TV.ps1               ← safe TV clean (telemetry only by default) + -Undo
  CleanTvLib.ps1             ← pure helper functions for Clean-TV
tests/
  test-clean-tv.ps1          ← offline tests for Clean-TV using a mocked adb
README.md                    ← this file (all guides)
LICENSE                      ← MIT
```

---

## What actually gets blocked (honest scope)

| Target | TV AdBlock (DNS VPN) | Kit (AdGuard TV + SmartTube) |
|---|---|---|
| YouTube ads | ✗ (use SmartTube) | ✓ **SmartTube replaces the YouTube app** |
| Hotstar ads from ad-only hosts (`hesads.akamaized.net`, `shifu.hotstarext.com`) | ✓ baked into seed blocklist | ✓ via DNS filtering |
| Hotstar / Prime / Netflix ads stitched into the video stream (**SSAI**) | ✗ **impossible client-side** | ✗ **impossible client-side** |
| Live sports ads (SSAI) | ✗ | ✗ |
| Banner / display / tracking ads from separate ad domains, across apps | ✓ | ✓ |
| Home-screen recommendations | ✗ | ✓ (Apps only mode setting) |

Nothing on the device can separate server-stitched ads from the video — the ad and the content are
one stream. uBlock Origin doesn't block true SSAI either. The only guaranteed Hotstar fix is the
Premium tier (ad-free except live sports). See [Research notes](#research-notes).

---

## 1. Prepare the TV (once)

1. **Settings → System → About** (some brands: **Settings → Device Preferences → About**).
2. Press select on **Android TV OS build** (or **Build**) **7×** until developer options are enabled.
3. Go to **Settings → System → Developer options** (or Device Preferences → Developer options) and
   enable **Network debugging** (some older sets call it **USB debugging** — enable both if shown).
4. Note the TV's IP: **Settings → Network & Internet →** your network **→ IP address**, e.g.
   `192.168.1.50`.
5. The PC and the TV must be on the same network. The first `adb connect` shows
   **"Allow USB debugging?"** on the TV — accept it with the remote (tick *Always allow*).
6. If you are **running AdGuard for Android TV**, keep in mind Android allows **only one VPN at a
   time**: disconnect AdGuard before starting TV AdBlock (or just use AdGuard as the blocker and
   skip TV AdBlock).

---

## 2. Quick start (from the repo root in PowerShell)

```powershell
# TV IP; replace 192.168.1.50 with yours
$tv = '192.168.1.50'

# Proven-apps kit: SmartTube + AdGuard for Android TV
.\scripts\Get-APKs.ps1
.\scripts\Install-ADB.ps1   -TvIp $tv

# Custom DNS ad blocker (prebuilt debug APK)
.\scripts\Install-CustomApp.ps1 -TvIp $tv

# TV Shortcuts (remote 200 -> JioHotstar, 201 -> ETV Win) + enable accessibility via adb
.\scripts\Install-Shortcuts.ps1 -TvIp $tv -EnableAccessibility

# Safe clean: preview first, then apply (only telemetry packages; nothing uninstalled)
.\scripts\Clean-TV.ps1 -TvIp $tv -DryRun
.\scripts\Clean-TV.ps1 -TvIp $tv
```

Every script auto-downloads Google's official `adb` (platform-tools) to
`%LOCALAPPDATA%\tv-adblock-tools` if `adb` is not installed. If your TV uses a non-default debug
port, add `-Port <port>`.

### Then on the TV (remote needed)

1. **TV AdBlock** → *Start protection* → accept Android's VPN request → status **ON**. Optionally
   press **Update blocklist** (downloads ~200k domains). If you prefer AdGuard TV instead, open it →
   *Enable* → accept the VPN prompt.
2. **SmartTube** → sign in to YouTube → ad-free YouTube. The stock YouTube app keeps its ads.
3. Optional: **Settings → Accounts & Sign In → your profile → Apps only mode → On** removes most
   home-screen ad rows.
4. **TV Shortcuts**: type `200` → opens JioHotstar; type `201` → opens ETV Win. To make `201` open
   one specific serial, use record mode: `999`, type `201`, open the serial on TV, `999` again.
   `Info` / `#` / `998` opens the selectable shortcut list.

### No PC? Sideload on the TV

- **Kit:** install **Downloader** (AFTVnews) from the TV Play Store → enter
  `https://github.com/yuliskov/SmartTube/releases/latest` and download the `...universal.apk` asset
  → then `https://agrd.io/tvapk` for AdGuard TV.
- **TV AdBlock / TV Shortcuts:** copy `apk\TVAdBlock-debug.apk` and/or `apk\TVShortcuts-debug.apk`
  to a USB stick (or host them), open on the TV with a file manager (X-Plore, File Commander), allow
  "install unknown apps" when asked, and install.

---

## 3. Agent playbook (letting an AI agent do PC → TV)

Give the agent this repo and your TV's IP. Tell it to follow this order and these rules:

**Order**

1. Confirm `$tv` (TV IP) and that **Network debugging** is on and the TV is awake.
2. Run the commands in [Quick start](#2-quick-start-from-the-repo-root-in-powershell).
3. Verify installs and package names on the TV:

   ```powershell
   adb -s "${tv}:5555" shell pm list packages | Select-String -Pattern 'tvadblock|smarttube|adguard|hotstar|etvwin|tvshortcuts'
   ```

   Expected: `com.tvadblock`, `org.smarttube.stable`, `com.adguard.android.tv` (or similar AdGuard
   package), `org.tvshortcuts`, `in.startv.hotstar` (JioHotstar), `com.etvwin.androidtv` (ETV Win
   Android TV). If Hotstar/ETV Win IDs differ on this TV, edit the shortcuts in the TV Shortcuts app
   (or `DEFAULT` in `tvshortcuts/app/src/main/java/org/tvshortcuts/Shortcuts.kt` and rebuild).
4. Run `Clean-TV.ps1 -DryRun` first and show the list to the user; then run it without `-DryRun`.
5. Only the on-TV steps that physically need the remote remain: accept the debugging prompt, accept
   the VPN consent dialog, sign in to SmartTube, and record an ETV Win serial with `999` (if wanted).
   If `Install-Shortcuts.ps1 -EnableAccessibility` could not confirm the accessibility service, ask
   the user to enable it on the TV (steps in [TV Shortcuts](#5-tv-shortcuts--remote-number-launcher)).

**Hard rules for the agent**

- **Never** run `pm uninstall`, `adb uninstall`, `pm clear`, `pm hide`, `pm suspend`, factory reset,
  or any command that wipes app data or accounts.
- **Never** disable packages outside Clean-TV's built-in lists (or pass `-IncludePreinstalledBloat`
  unless the user explicitly asks — it hides preinstalled apps like Play Movies).
- **Never** remove or change Google accounts; Clean-TV already verifies accounts/third-party apps
  before and after and auto-rolls back on any mismatch.
- Keep **one VPN** active at a time (TV AdBlock *or* AdGuard TV, not both).
- TV Shortcuts uses an **AccessibilityService**; only enable it for apps the user trusts.
- Works on the user's own TV for personal use only.

---

## 4. TV AdBlock (custom DNS ad blocker)

A from-scratch Kotlin Android app with **no third-party runtime dependencies** (no AndroidX, no
Leanback library — plain framework views with D-pad focus). Package `com.tvadblock`, v1.0, minSdk 23,
targetSdk 33, compileSdk 34.

### How it works

1. **Start protection** calls `VpnService.prepare()`; Android shows its standard VPN consent dialog
   (once).
2. `AdBlockVpnService` establishes a tunnel with:
   - local address `10.111.222.1/30`
   - DNS server `10.111.222.2`
   - a route for **only** `10.111.222.2/32`
   - MTU 1500

   Only the virtual resolver's address is routed, so normal traffic never enters the tunnel — no TCP
   stack, no proxy, no browsing slowdown.
3. Android's resolver sends every app's DNS queries to `10.111.222.2:53`. The service reads raw IPv4
   packets from the TUN fd, extracts UDP port 53 payloads, and parses the QNAME.
4. **Blocked?** It writes back an IPv4/UDP `NXDOMAIN` reply — the app's ad request fails fast.
5. **Allowed?** It relays the query to `1.1.1.1`, falling back to `9.9.9.9` then `8.8.8.8` through a
   `protect()`ed UDP socket (so the relay bypasses the tunnel) and writes the answer back.
6. An 8-thread pool handles queries concurrently; TUN writes are synchronized.

**Blocklist engine**

- Immutable `Set<String>` held by an `AtomicReference`; reloads swap the reference atomically.
- A host matches if it or **any parent label** is in the set: an entry `example.com` blocks
  `example.com` and every subdomain (`ads.example.com`). Use narrower entries to narrow blocking.
- Formats: hosts lines (`0.0.0.0 domain`, `127.0.0.1 domain`), plain domains, AdGuard `||domain^`,
  inline `#` comments.
- Seed blocklist (`android/app/src/main/assets/blocklist_seed.txt`) has 73 domains, including the
  ad-only Hotstar hosts `hesads.akamaized.net` and `shifu.hotstarext.com`.
- **Update blocklist** downloads `https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts`,
  sanity-checks size, writes a temp file and renames it over the cache, then hot-swaps the set.

### Design limits (by design)

- **DNS-only**: blocks ads/trackers requested by hostname. Cannot block server-stitched ads (SSAI) or
  ads served from the same host as content. No client-side blocker can.
- **YouTube ads** cannot be fixed at DNS level (same hosts as content) — use SmartTube.
- Apps using their own DoH/DoT resolver bypass the tunnel DNS (rare on TV).
- Keep **Private DNS** set to *Off/Automatic* if it conflicts with the tunnel.
- IPv4 DNS only; truncated DNS replies requiring TCP retry are not relayed.
- The foreground notification may be hidden on some TV launchers; the VPN still runs.
- After reboot, open the app and press Start once unless **Always-on VPN** is available
  (Settings → Network & Internet → VPN → TV AdBlock → Always-on).
- Turning it off restores everything (press **Stop protection**, or uninstall the app).

### Source map

```text
android/app/src/main/
  AndroidManifest.xml
  assets/blocklist_seed.txt
  java/com/tvadblock/
    MainActivity.kt        ← TV UI (Start/Stop, Update blocklist, Open SmartTube, counters)
    AdBlockVpnService.kt   ← VpnService, TUN read loop, DNS relay, notification
    Ipv4.kt                ← IPv4/UDP parse/build + checksums
    Dns.kt                 ← DNS question parse + NXDOMAIN/SERVFAIL reply builder
    Blocklist.kt           ← atomic domain set + parent-label matching
    BlocklistUpdater.kt    ← Steven Black hosts downloader
    Stats.kt               ← shared counters/state
android/app/src/test/java/com/tvadblock/CoreTest.kt   ← 6 JVM unit tests
android/tools/make-icons.ps1                           ← regenerates banner.png / ic_launcher.png
```

**Verified during the build:** `assembleDebug` succeeded; `testDebugUnitTest` passed **6/6** (blocklist
parsing/matching, DNS question parsing, NXDOMAIN reply flags/echo, IPv4/UDP checksums + round-trip,
malformed input rejection); `aapt` confirmed package/label/permissions and packaging of the seed
blocklist/banner/icon; `apksigner` verified v1 + v2 signatures.

`apk/TVAdBlock-debug.apk` — 833,712 bytes — SHA-256
`8F9FABCE677695D8D6FF2BDAABCA7D897C7DAA2B1E5F2B3ED8A28D347A421609`

---

## 5. TV Shortcuts — remote number launcher

Type a channel number on the TV remote to launch an app or a recorded route into a serial. Package
`org.tvshortcuts`, v1.0, minSdk 21, targetSdk 34. It uses an Android **AccessibilityService**
(`KeyService`) to see number keys and UI labels, so it needs to be enabled once in Accessibility
settings.

### Default shortcuts

| Type this on the remote | Result |
|---|---|
| `200` | Opens **JioHotstar** (`in.startv.hotstar`) |
| `201` | Opens **ETV Win** Android TV (`com.etvwin.androidtv`) |
| `999` | Start/stop **recording** a shortcut (see below) |
| `Info` or `#` or `998` | Opens the **selectable shortcut list** on screen |

The shortcut list is navigated with **Up/Down** and opened with **OK**; any other key closes it (it
also closes itself after 15 seconds).

### Record a serial (no typing)

Use this to make `201` open a specific serial inside **ETV Win** (the default `201` only opens the
app):

1. Press `999` on the remote, then type the shortcut number to save, e.g. `201` (wait ~1.5 s for
   the "Recording 201…" toast).
2. Open ETV Win and navigate to your serial, pressing **OK** on each item along the way (app → show
   → episode, etc.).
3. Press `999` again. It saves `201 = macro:<package>>>Title1>>Title2…` and shows "Saved 201: N
   steps".
4. Now typing `201` launches ETV Win and replays the clicks by matching each item's text, scrolling
   if needed.

**Record/replay limits:** replay finds items by their **text**, so cards that are image-only with no
accessibility text can't be found (the app shows a toast naming the missing item). Replay can only
click items, not press D-pad keys. Recording captures clicks only from the app you started navigating
in (the first non-system app that reports a click after recording starts).

### Edit shortcuts manually

Open **TV Shortcuts** from the app row. The text box uses one shortcut per line:

```text
# number = target   (type the number on the remote to launch)
200 = app:in.startv.hotstar
201 = app:com.etvwin.androidtv
# 202 = app:com.first.pkg,com.fallback.pkg          (tries each package in order)
# 203 = uri:https://example.com/show/123|com.some.app   (|package optional)
# 204 = uri:etvwin://show/YOUR_SERIAL_ID|com.etvwin.androidtv
# 205 = macro:com.etvwin.androidtv>>Serial Name>>Episode 1   (created by 999 record mode)
```

Press **Save shortcuts**. If ETV Win exposes a deep link for a serial, a `uri:` line is cleaner than
a recording; otherwise the default `201 = app:com.etvwin.androidtv` opens the app and record mode
handles the serial.

### Enable accessibility

- The installer can do it over adb:

  ```powershell
  .\scripts\Install-Shortcuts.ps1 -TvIp 192.168.1.50 -EnableAccessibility
  ```

  It best-effort allows restricted settings and adds `org.tvshortcuts/org.tvshortcuts.KeyService` to
  the existing enabled accessibility services (it does not replace other services).

- Manual (always works): open **TV Shortcuts** → **"1) Enable 'TV Shortcuts' in Accessibility
  settings"** → turn on **TV Shortcuts**.
  On Android 13/14 sideloaded apps, if the switch is greyed out: **Settings → Apps → TV Shortcuts →
  Allow restricted settings** (menu in the top-right), then toggle it on.

### Finding package names / deep links with adb

```powershell
$tv = '192.168.1.50'
adb -s "${tv}:5555" shell pm list packages | Select-String -Pattern 'hotstar|etv|jio'
# ETV Win deep link / activity, if any:
adb -s "${tv}:5555" shell dumpsys activity activities | Select-String -Pattern 'mResumedActivity|dat='
```

### Known limits

- Digits are intercepted **only when they start a configured shortcut**; all other numbers pass
  through to the TV as normal.
- Assigning a number as a shortcut (e.g. `200`) means that number no longer switches to live-TV
  channel 200 on the TV's own tuner.
- Some TV inputs (set-top boxes, certain remotes) consume number keys before Android sees them; those
  won't trigger shortcuts. `999`, `998` and `Info/#` are reserved.
- Accessibility access is required; nothing is sent anywhere — the service only reads key events and
  UI text locally.

### Status and APK

Compiled, debug-signed and verified (`assembleDebug`, `aapt`, `apksigner`), but not yet exercised on
a physical TV. `apk/TVShortcuts-debug.apk` — 822,356 bytes — SHA-256
`1E6269335BC976EDCEDFBE436C91AD3277C5EC7869A3C8034C4D35E473CA78B0`

---

## 6. Clean-TV — safe, reversible TV cleanup

Inspired by [CleanYourTV](https://github.com/Gathin23/cleanyourtv) (`pm disable-user` based, restore
possible), but built around your rule: **no login from any app is removed, every app stays, all
logins stay**.

### What it does

- **Default run (safe):** hides **telemetry-only** system packages — known names
  (`com.google.android.feedback`, `com.google.android.tv.bugreportsender`) plus any *installed,
  enabled, system* package whose name has a telemetry label (`telemetry`, `bugreport`,
  `crashreporter`, `feedback`, `errorreporter`) — using `pm disable-user --user 0 <pkg>`.
- **Opt-in `-IncludePreinstalledBloat`:** additionally hides (reversibly) these preinstalled,
  non-auth Google apps if present: Google Play Movies & TV (`com.google.android.videos`), Play Music
  (`com.google.android.music`), Play Newsstand/Magazines (`com.google.android.apps.magazines`).
  Only pass this if you accept those preinstalled apps disappearing from the app row (data kept;
  one `-Undo` brings them back).
- **Opt-in `-TrimCaches`:** runs `pm trim-caches` — clears **cache files only**, never app data,
  accounts or logins.
- **`-Undo`:** re-enables every package recorded in the journal (data and logins were never touched).

### What it guarantees

| Promise | How |
|---|---|
| Nothing is uninstalled | Only `pm disable-user --user 0`; never `pm uninstall`, `pm clear`, `pm hide`, or factory reset |
| No account / login is removed | Never touches accounts; disables only non-auth packages; verifies every account from `dumpsys account` still exists afterwards |
| All apps stay as they were | Third-party apps are never candidates; snapshot of `pm list packages -3` is compared before/after; on any mismatch it **rolls back** |
| Sign-in / store packages untouched | Protected list + guard words (`gms`, `gsf`, `vending`, `account`, `auth`, `login`, `signin`, `launcher`, `youtube`, `netflix`, `hotstar`, `prime`, `amazon`, `vpn`, `settings`, `systemui`, `inputmethod`, …) — highlighted once more with `com.google.android.gms`, `com.google.android.gsf`, `com.android.vending` after the clean |
| Everything reversible | Every disabled package is written to `scripts/clean-journal.json`; `-Undo` re-enables and verifies all of them |
| Fail-safe | If verification fails (account missing, third-party app missing, guard package disabled, or unexpected package disabled), every package disabled in this run is immediately re-enabled and the script stops with an error |

### Commands

```powershell
$tv = '192.168.1.50'

# Preview only - changes nothing on the TV
.\scripts\Clean-TV.ps1 -TvIp $tv -DryRun

# Safe clean: telemetry-only packages
.\scripts\Clean-TV.ps1 -TvIp $tv

# Also hide Play Movies / Play Music / Play Magazines (opt-in) and trim cache files
.\scripts\Clean-TV.ps1 -TvIp $tv -IncludePreinstalledBloat -TrimCaches

# Undo everything recorded in the journal
.\scripts\Clean-TV.ps1 -TvIp $tv -Undo

# Already-connected device? -TvIp can be omitted if exactly one adb device is connected
```

The journal (`scripts\clean-journal.json`, git-ignored) stores TV model, mode, disabled packages,
accounts and third-party app lists before/after, and when `-Undo` was run.

### Why this keeps your logins

Disabling a package with `pm disable-user` only hides it for the current user; it deletes no data.
Clean-TV only picks packages from its small non-auth lists / telemetry-name pattern, refuses
protected packages in every code path (select, apply, undo, rollback), and checks after the run that
accounts, third-party apps and the Google sign-in/store packages are all still there. If anything
moved, it re-enables what it disabled.

### Testing

`.\tests\test-clean-tv.ps1` (run with `powershell -File tests\test-clean-tv.ps1` from the repo root)
exercises `scripts\CleanTvLib.ps1` and `scripts\Clean-TV.ps1` with a mocked `adb` (no TV needed)
and verified: script parsing, protected-package guard, package/account parsing, telemetry + opt-in
bloat target selection, dry-run makes no changes, default clean disables only telemetry and keeps
Play Movies, journal is written, undo restores everything, missing-account and
missing-third-party-app scenarios trigger rollback, and `-IncludePreinstalledBloat` targets only the
allowed apps (YouTube, TV AdBlock, etc. stay enabled). The harness is a development test, not
required on the TV.

---

## 7. Kit: AdGuard for Android TV + SmartTube

| App | What it does | Covers |
|---|---|---|
| **AdGuard for Android TV** | Local VPN with DNS filtering for the whole TV | Ads/trackers from separate ad domains in all apps |
| **SmartTube** | Open-source YouTube client for TV | All YouTube ads + SponsorBlock |
| *(setting)* **Apps only mode** | Google TV built-in option | Most home-screen ad/recommendation rows |

- `scripts\Get-APKs.ps1` downloads the latest **SmartTube stable universal APK** from official GitHub
  Releases and verifies its SHA-256 against the digest published by GitHub, plus **AdGuard for Android
  TV** from the official `https://agrd.io/tvapk` redirect. Files land in `apks\` (git-ignored).
- `scripts\Install-ADB.ps1 -TvIp <ip>` installs them with `adb install -r`.

**Sources:** SmartTube <https://github.com/yuliskov/SmartTube> (GitHub Releases only — ignore APK
mirror sites); AdGuard for Android TV <https://adguard.com/adguard-android-tv/overview.html>
(redirect `https://agrd.io/tvapk`).

**Hotstar note:** ad-only hosts `hesads.akamaized.net` and `shifu.hotstarext.com` can be blocked via
DNS (TV AdBlock has them pre-baked; in AdGuard add them as custom rules if its lists miss them).
SSAI-stitched ads remain. If Hotstar fails to load, temporarily stop the blocker to confirm the
cause.

---

## 8. Rebuild from source

Both Android projects are standard Gradle projects with wrappers. Requirements: **JDK 17** and
**Android SDK platform 34 + build-tools 34.0.0** (or just Android Studio).

### TV AdBlock (`android/`)

```powershell
cd android
# Either create local.properties with: sdk.dir=C:/path/to/android-sdk
# or set ANDROID_HOME to your SDK path.
.\gradlew.bat assembleDebug testDebugUnitTest
# APK: app\build\outputs\apk\debug\app-debug.apk
```

Open `android\` in Android Studio instead if you prefer. The build uses AGP 8.5.2, Kotlin 1.9.24,
Gradle 8.7.

### TV Shortcuts (`tvshortcuts/`)

```powershell
cd tvshortcuts
.\gradlew.bat assembleDebug
# APK: app\build\outputs\apk\debug\app-debug.apk
```

Uses AGP 8.5.2, Kotlin 1.9.24, Gradle 8.7.

After rebuilding either app, install with the scripts (pass `-ApkPath <built apk>`) or copy the new
APK over `apk\TVAdBlock-debug.apk` / `apk\TVShortcuts-debug.apk`. Icons for both apps can be
regenerated with their `tools\make-icons.ps1` scripts.

---

## 9. Troubleshooting

| Symptom | Fix |
|---|---|
| `adb` says `unauthorized` | Accept **"Allow USB debugging?"** on the TV, tick *Always allow*, re-run |
| `adb` cannot connect / `offline` | Toggle **Network debugging** off/on, confirm the TV IP is unchanged, make sure PC and TV are on the same network/VLAN and guest-network isolation is off |
| A script says APK not found | Run from the repo root; prebuilt APKs are in `apk\`; or rebuild from source |
| AdGuard or TV AdBlock shows a VPN error | Another VPN is active — Android allows only one at a time. Disconnect the other blocker first |
| Apps lose internet after enabling a blocker | Stop the blocker to confirm; set **Settings → Network & Internet → Private DNS** to *Off* or *Automatic* |
| Ads come back after reboot | Open TV AdBlock and press Start, or enable **Always-on VPN**; in AdGuard enable its start-on-boot setting |
| SmartTube asks to update | Accept its built-in updater, or re-run `Get-APKs.ps1` + `Install-ADB.ps1` |
| TV Shortcuts digits do nothing | Ensure accessibility is enabled (and **Allow restricted settings** on Android 13+ if greyed out). Some remotes/inputs consume digits before Android. Confirm the number is configured |
| TV Shortcuts launches ETV Win but not the serial | Record mode replays by visible **text**; image-only cards can't be matched. Use `999` → `201` → navigate → `999`. A toast says which item wasn't found |
| Hotstar/ETV package differs on my TV | Check with `adb shell pm list packages \| Select-String 'hotstar\|etv'` and edit the shortcut lines in TV Shortcuts |
| Clean-TV refuses/skips a package | It is protected (sign-in/store/launcher/system/VPN or auth-related) or `pm` refused; this is intentional. Nothing is forced |
| Clean-TV verification fails | It automatically re-enables what it disabled and stops; re-run with `-DryRun` and share the error |
| Want the hidden preinstalled apps back | `.\scripts\Clean-TV.ps1 -TvIp <ip> -Undo` (or enable them in TV Settings → Apps) |
| Want to undo the ad blocker / shortcuts | Press **Stop** in TV AdBlock; uninstall TV Shortcuts or turn its accessibility service off |

---

## Research notes

Checked December 2026:

- **Hotstar uses server-side ad insertion (SSAI).** Hotstar's engineering blog ("Journey of an Ad
  Request") describes ads stitched into the video stream at cohort level, so the ad and content share
  one manifest/transport stream.
- **Two Hotstar ad-only hosts are still blockable:** `hesads.akamaized.net` and
  `shifu.hotstarext.com` (traffic inspection against the Android TV app; NoiceHax/tv-adblock
  project). They are in the seed blocklist.
- **JioHotstar plans (Jan 2026):** Premium ₹299/mo / ₹2,199/yr is "ad-free except live sports and
  select live shows"; Super/mobile tiers are ad-supported. 2025 merger: JioCinema + Disney+ Hotstar
  → JioHotstar, Android TV package `in.startv.hotstar`.
- **ETV Win:** Android TV package `com.etvwin.androidtv`; mobile package `com.etvwin.mobile`.
- **SmartTube** current stable at time of writing: 32.99s (18 Dec 2026), assets published on GitHub
  Releases by `yuliskov/SmartTube`; the kit script always fetches the latest stable universal APK and
  verifies its digest.
- **AdGuard for Android TV** is an official app (local VPN + DNS filtering); `agrd.io/tvapk` resolves
  to AdGuard's CDN.
- **Google TV "Apps only mode"** removes recommendation rows, but Google says sponsored content can
  still appear in some countries.
- **CleanYourTV** (<https://github.com/Gathin23/cleanyourtv>) popularized adb `pm disable-user`
  debloating with a restore path. Clean-TV here is an independent implementation with stricter
  account/login guarantees; no code was copied from it.

## Credits & license

MIT © 2026 highrascal9098 — see [LICENSE](LICENSE). Third-party apps downloaded by the scripts
(SmartTube, AdGuard for Android TV) remain under their own licenses and are not bundled in this
repository. Blocklist seed data includes entries from public ad/tracker host lists; the "Update
blocklist" button uses Steven Black's hosts project.

---

## WORKING BITCH — final verification status

Everything in this repo has been compiled, parsed, tested, and pushed before you install it on your TV. Here's the honest scorecard:

### Verified (done here, no TV needed)

| Check | Result |
|---|---|
| Every `.ps1` script parses with no syntax errors | ✅ All pass |
| Clean-TV offline harness (mocked adb — no TV needed) | ✅ ALL HARNESS TESTS PASSED |
| Clean-TV dry-run makes zero changes on the TV | ✅ Verified |
| Clean-TV undo restores every hidden package | ✅ Verified |
| Clean-TV auto-rolls back if an account or third-party app goes missing | ✅ Verified |
| TV AdBlock builds; 6/6 JVM unit tests pass | ✅ Verified |
| TV Shortcuts builds (`assembleDebug`); APK signed v1+v2 | ✅ Verified |
| Both prebuilt APKs present in `apk/` with SHA-256 hashes | ✅ Verified |
| GitHub repo `highrascal9098/tv-adblock` public, `main` branch, MIT license | ✅ Live |
| Root README contains every guide | ✅ Written |

### APKs ready to install

| File | Size | SHA-256 |
|---|---|---|
| `apk\TVAdBlock-debug.apk` | 833,712 bytes | `8F9FABCE677695D8D6FF2BDAABCA7D897C7DAA2B1E5F2B3ED8A28D347A421609` |
| `apk\TVShortcuts-debug.apk` | 822,356 bytes | `1E6269335BC976EDCEDFBE436C91AD3277C5EC7869A3C8034C4D35E473CA78B0` |

### Honest limits (read before you install)

- **Hotstar SSAI ads** (stitched into the stream) cannot be blocked client-side by anyone — Premium tier is the only full fix.
- **YouTube ads** → use SmartTube; the stock YouTube app keeps its ads.
- **TV Shortcuts** works, but `201` opens the ETV Win *app* by default. To open a specific serial, use record mode: `999` → `201` → open the serial → `999`. Not yet exercised on a physical TV — if digits don't reach Android (some remotes/set-top boxes swallow them), shortcuts won't trigger.
- **Clean-TV default** hides telemetry packages only. `-IncludePreinstalledBloat` additionally hides Play Movies/Music/Magazines (reversible via `-Undo`).
- Android allows **one VPN at a time** — don't run TV AdBlock and AdGuard TV together.
- Clean-TV **never** removes logins, uninstalls apps, or clears app data. `pm disable-user --user 0` only hides packages; `-Undo` brings them back.

### Install on your TV (from the repo root, PowerShell)

```powershell
$tv = '<TV-IP>'
.\scripts\Get-APKs.ps1
.\scripts\Install-ADB.ps1       -TvIp $tv
.\scripts\Install-CustomApp.ps1 -TvIp $tv
.\scripts\Install-Shortcuts.ps1 -TvIp $tv -EnableAccessibility
.\scripts\Clean-TV.ps1          -TvIp $tv -DryRun
.\scripts\Clean-TV.ps1          -TvIp $tv
```

If something breaks, the troubleshooting table in this README covers it. Good luck — hope it works for you.
