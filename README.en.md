<p align="center">
  <img src="docs/images/app-icon.png" width="120" alt="3106">
</p>

<h1 align="center">3106</h1>

<p align="center">
  A no-jailbreak iOS container manager: app data, patches, cleaning, wallpapers, and dialer themes.
</p>

<p align="center">
  <a href="README.md">简体中文</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="docs/PATCH_GUIDE.md">Patch guide</a>
</p>

## Project

| Item | Value |
| --- | --- |
| Version | **3.2.22** (stable, build 50) |
| Current release | **v3.2.22** (build 50, 2026-12-23: fixes unlock never succeeding. 3.2.21 ended an exhausted socket quota with `FAILURE(-93)`, but `FAILURE` is a `longjmp` that aborts the whole chain - the log shows only `round 1` and the other nine rounds are wasted. It now uses `break` to end just the round and the next round allocates a fresh 2GB. SHA256 per `dist/SHA256SUMS.txt`) |
 Previous release | **v3.2.21** (build 49, 2026-12-22: fixes a reboot during unlock. The 3.2.20 log shows eight pages freed and then the first "waiting for zone trimming" line followed by a panic; `sleep(20)` was the only place the exploit yielded the CPU while the kernel reclaimed those pages, and in that window they belong to nobody. The wait is removed: an exhausted socket quota fails at once with `-93` and a new round starts, and `mach_vm_deallocate` is checked. SHA256 per `dist/SHA256SUMS.txt`) |
| Supported systems | iOS 17.0–18.7.1 · 26.0–26.6.1 · 26.7–26.7.2 · 27.0–27.2 · 27.3 beta 1 (build-gated, `24C5037i`) |
| Access backend | kernel / `bad_query` / `worse_query` (selected automatically by OS version) |
| UI languages | Simplified Chinese · English · Vietnamese · Korean |
| Signing | iOS 26.7+ / 27.x requires an App Group entitlement |
| Bundle ID | `com.qingtang.3106` |
| Repository | <https://github.com/QuinnTangO/3106> · updates/downloads <https://gitee.com/tangzhanyuan/3106> |

## Features

| Module | Description |
| --- | --- |
| MobileGestalt cards page | Erosion-style staged toggles with one Apply button, Apple Intelligence 4-element checkup (config vs. on-device), factory restore, 31 presets (display/device/iPad/intelligence/advanced), lock states and factory-baseline protection |
| CacheExtra field editor | 8 types (incl. Array/Dictionary XML fragments), search/add/edit/remove, plist import/export, type-faithful |
| Splash ad blocker | Per-app curated paths + shallow SDK scan; clears and locks ad folders with `0555` + `.erosion_adlock` `0444`, writes minimal valid empty config files and locks them `0444`; whitelist, custom paths, locate highlight, lock-all/unlock-all |
| Region & Siri AI | Region triplet + regulatory model (verified machine table), native Siri AI / experimental mode, anti-bounce protection |
| Arbitrary file replace | Pick app → browse container directories → pick file → optional backup → replace; persistent log, one-tap restore, saved presets; protected-path rails |
| Notification sounds | Per-app sound-path table (manual entry), custom audio replacement (aiff/aif/caf/m4a/wav ≤20MB); automatic backup + one-tap restore from the replace log; `.data` picker fallback so side-loaded builds can still select audio |
| Supervised Mode | ConfigurationProfiles `IsSupervised` toggle (MDM warning + risk confirmation) |
| App save backups | Documents + Library/Preferences as `.3106save`; restore re-matches the container by bundle ID after reinstall |
| Backup tab (top level) | Auto-backup explainer, snapshot overview, full backup `.3106fullbackup` (manifest + one-tap restore), save-archive preview, activity timeline |
| Cleaner | Defense in depth (16-path blacklist + dev/ino identity re-check + three-stage gate), budgeted measurement + incremental cache, per-app progress, cumulative stats |
| File browser | Container navigation, size column + sorting, index age label, AppCard rows, Hex/Plist/SQLite tools |
| Enumeration speedups | LaunchServices DB direct read (incl. iOS 26.5 layouts), parallel MCM activation, dynamic pathleak ceiling, scan diagnostics |
| Wallpapers & dialer | `.tendies` PosterBoard wallpapers (moved into the feature hub), dialer key themes (per-file backup/restore) |
| Sources | AltGallery as the sole default source (AltStore-format adapter, 61 apps); IPAs hand off to the share sheet for the user's signing tool |
| Update check | Automatic at launch + 5-minute foreground throttle + manual in Settings; the prompt offers Cancel / Update and Cancel does not suppress the next prompt |
| Risk system | Structured three-part risk copy per write feature + full-screen red confirmation (1.2s hold) + version-limited red banner |
| Languages | Simplified Chinese · English · Vietnamese · Korean |

## Recent updates

| Version | Main changes |
| --- | --- |
| **3.2.22** | Fixes unlock never succeeding. 3.2.21 replaced `sleep(20)` with `FAILURE(-93)`, but `FAILURE` is a `longjmp` - it aborts the whole chain, so the log shows only `round 1` and the other nine rounds' 2GB and socket quota are wasted. It now uses `break` to end just the round, and the next round allocates a fresh 2GB. 3.2.21's "no waiting window, no reboot" goal is unchanged |
| **3.2.21** | Fixes a reboot during unlock. The 3.2.20 log shows eight pages freed and then the first "waiting for zone trimming" line followed by a panic: `sleep(20)` was the only place the exploit yielded the CPU while the kernel reclaimed the pages it had just freed, and in that window those pages belong to nobody, so any lingering reference faults on recycled memory. The whole wait is gone now - an exhausted socket quota fails at once with `-93` and the caller opens a new round (fresh 2GB, different physical layout). `mach_vm_deallocate` is also checked now; a page that will not deallocate is skipped and not counted as freed |
| **3.2.20** | Fixes `pe_v2` waiting for a zone trim it can never get. `maxSocketsCount` is a per-round socket quota, but zone trimming is a reaction to pages returning to the free list: when a round finds only duplicate or already-resprayed wired pages, nothing is freed and the trim cannot arrive. The old code slept 20 seconds six times anyway (two minutes of heat) and then reported `-92`. A round that freed no pages now fails immediately with `-93` so the caller can try again with a fresh wired-page quota; a spray that cannot create a single socket fails the same way (previously the quota branch never ran and the scan walked the remaining 130k pages doing nothing). 3.2.13's release-2GB-on-failure and 3.2.16's skip-a-failed-page are unchanged |
| **3.2.19** | Fixes 3.2.18 still rebooting. 3.2.18 persisted a failure streak but cleared it whenever the chain *returned*, and a reported `-93` is exactly a failed attempt: the device log shows the tap after `-93` is what panicked the kernel. The streak is now cleared by success only, any recorded failure stops auto-run, and tapped retries count too (a confirmation is asked after 3). The log is written line by line to Files › 3106 › 3106-latest.log; the previous session is kept as `3106-previous.log` and replayed at launch |
| **3.2.17** | Fixes the reboot after a failed retry. Once the kernel PCB is corrupted the socket's `icmp6filter` pointer has been rewritten to a bogus address and that write is irreversible, yet a failed `getsockopt` check fell through to `sockets_release()`, which closed it — the kernel then dereferenced the planted pointer in `in6_pcbdetach` and panicked. The port is now marked poisoned as soon as the corruption lands and is never closed again, only leaked |
| **3.2.16** | Raises the single-run success rate of the A18 / A18 Pro kernel chain. Previously any page whose OOB read exhausted its retries called `FAILURE(-90)` and threw away the whole run: only 6 of 131072 pages were examined before aborting, so success usually required a reboot to reshuffle the race window. A failed page now just skips ahead, and a failed takeover no longer resets `seekingOffset` to 0 and re-scans the same pages. The 3.2.15 `surface_munlock` fix and the 3.2.14 write verification are unchanged |
| **3.2.15** | Fixes `pe_v2` never being able to take over the target physical page. After a wired page was found, only `mach_vm_deallocate()` ran: without `surface_munlock()` first the IOSurface kept the page pinned, so it never returned to the kernel free list and the socket spray could never land on it (which is why `pcbStartOffset` never appeared in the log). The IOSurface is now released before deallocating. The OOB read budget is restored from an effective 100 attempts to 600, and the race waits now bail out instead of hanging |
| **3.2.14** | Fixes the kernel panic that rebooted the device and left it stuck on the spinner after retrying. `physical_oob_write_mo()` never checked whether the race was won: it blind-wrote 20 4KB payloads per call, so a cycle that lost the race still pushed data at the wrong physical page and corrupted kernel objects such as `inpcb`. It now writes once and the caller verifies the `icmp6filt` field by reading it back before retrying; a failed verify-read aborts with `-91` instead of writing again. The outer retry limit stays at 5 so failing runs cannot loop back into the write path |
| **3.2.13** | Fixes the always-failing retry after a kernel-chain failure on A18 / A18 Pro. `pe_v2` aborts via `FAILURE()` → `longjmp`, which skipped the tail cleanup, so 131072 mlocked wired pages (2GB) and their IOSurfaces, plus every round's search mapping / `memory_object` / sockets, stayed alive in the process. Retrying then could not reallocate 2GB and `IOSurfaceCreate(PurpleGfxMem)` returned `NULL`, aborting with `-1` (`Failed to create surface`) — a different failure from the original `-90`. New `pe_v2_cleanup()` runs from both the `setjmp` failure path and the race-thread failure path, releasing wired pages (`surface_munlock` for the IOSurfaces), the search mapping, `memory_object` and buffers; the success path reuses it. In-app retry now works without killing the process |
| **3.2.12** | Ad-lock page rebuilt to match the reference layout; 26 apps / 65 paths + SDK scan, anti-recreate lock, whitelist, custom paths, batch restore; UIKit document picker for self-signed builds; cleaner skips locked directories; iPhone 15+/modern iPad battery-preset guard; Wi-Fi username compatibility; project address shows GitHub while updates/downloads stay on Gitee |
| **3.2.11** | Update check fully moved to Gitee (static `update.json` + Releases API, tolerating responses without `html_url`), Settings repository link and all four localizations switched to Gitee, read-only IOSurface UAF availability probe |
| **3.2.10** | Update-check 403 fixes: static `update.json` probe, direct IPA link, API 403 fallback |
| **3.2.8** | Sandbox access-cache self-heal (unidentified containers / cleaner seeing only itself), Settings → Reset Access Cache, sysconfig-first region read with both keys shown, CacheData slot status and writes, Media & Health and experimental toggles, fake-supervision audit, AssetTagInformation, Cancel / Update prompt, A10 constant fix |
| **3.2.7** | Onboarding redone (single page, follows the system language, no replay on overwrite installs), Korean as a fifth language, SQLite restore neutralizes `-wal`/`-shm`, plist dates no longer round silently and oversized files are refused, A10 + iOS 17 kernel chain refused, jailbreak detection, dual `regionInfo` keys fixed, region list 1→15, Wi-Fi HTTP transfer, chmod permission editor, explicit Unlock screen |
| **3.2.6** | iOS 27 write-failure fix: file edits / copy-paste / replace used to fail with swallowed errors and no attribution — grant chain hardened at four single points (non-fatal lstat, 5-candidate flags with versioned preference + full-walk self-heal, token write probe, real activation probe), failure codes surfaced (browser banner + settings sandbox diagnostics view + one-tap export), permission-denied writes automatically retry once after dropping the token cache and re-granting, LS store 27.3 layout candidates added |
| **3.2.5 rebuild** | Same-version rebuild: notification sound replacement added; field-plist import is now a patch-style merge (device keys preserved, GestaltX #138/#131/#132 semantics), backup metadata validation (#134), `.3106cfg` import errors surfaced + App Group inbox fallback (#133), explicit edits win over presets (#137), disabled toggles no longer delete keys, issue #3 static regression guard; SHA256 per `dist/SHA256SUMS.txt` |
| **3.2.4** | Feature completion: dual-app folder migration (merge/replace/exchange, checkpoint resume, config packages) + GestaltX appearance suite (lock screen text, launch artwork, island layout, Siri preservation) + update-check hardening |
| **3.2.5** | Fixes: `.tendies` import overload-resolution defect (issue #3, the true root cause of all descriptors being skipped), cleaner `/var` symlink rejections (all 56 apps failed), log build stamps, CI artifact sentinel |
| **3.2.3** | Stable: fixed every on-device `.tendies` import failing with noDescriptors (issue #2: path containment no longer depends on symlink resolution; any /var vs /private/var spelling mix is accepted) |
| **3.2.2** | Stable: fixed Gestalt cards dark mode (card backgrounds are dynamic; no more white-on-white in dark theme) |
| **3.2.1** | Stable: checkup row states (unmodified=neutral / written&match=green / mismatch=warning, all-red-X on iOS 26), saved replace presets with one-tap reuse, backend reachability fix (kernel backend reaches system groups), File Replace banner removed, Settings update check |
| **3.2.0** | Stable: full parity (see the feature table above and CHANGELOG); WQ Files 0.9.1 iOS 26.5 layout sync; iOS 27.3 beta 1 promoted to stable; AltGallery source; Erosion-CN v0.8.5 factory-baseline protection; credits expanded to 9 entries |
| **3.1.13** | Feature hub + fixed five tabs; LaunchServices fast catalog; backup center and verified writes; scan progress/stop; safe MobileGestalt subset, keypad themes; SQLite/hex/plist tools |

## 3.2 details

### MobileGestalt cards page (Erosion-CN interaction model)

- Staged toggles written together by the top-right **Apply** button; each row shows its staged state; unapplied changes can be discarded as a group.
- Apple Intelligence activation 4-element checkup: sales region / US regulatory model / China-model gates / on-device AI admission, each row comparing config vs. on-device truth; row states are unmodified = neutral, written & matching = green check, mismatch = orange warning, and all-red-X on iOS 26.0–26.6.1.
- Status card: device-verification entry, dual factory backup note, and a one-tap factory restore (with confirmation).
- 31 presets across display / device / iPad / intelligence / advanced; lock states (natively enabled = pale-green locked against accidental disable; factory-baseline protection = orange lock).
- CacheExtra field editor: 8 types, plist import/export, type fidelity (`CFBooleanGetTypeID` / `CFNumberIsFloatType`).

### Arbitrary file replace (new module)

- Pick an app → navigate its container directory by directory → pick a file → optionally back up the original → replace. Works on both iOS 26 and 27 backends.
- The replace log persists across relaunches; one-tap restore of the backup, with the live file renamed aside first.
- Saved presets: store an app + path combo and re-anchor the whole flow with one tap; deletes are always backed up.
- Protected-path rails: the Gestalt cache, configuration profiles, keychain files and system prefixes are refused with localized reasons.

### Backup center (top-level tab)

- Five tabs: Features / Files / Search / Cleaner / **Backup**; wallpapers moved into the feature hub.
- Full backup `.3106fullbackup`: Gestalt cache + configuration profiles + patch workspace + snapshot index, with a manifest and a fresh pre-restore backup per target.
- App save backups: Documents + Library/Preferences as `.3106save`, re-matched by bundle ID after reinstall.
- Activity timeline: backup / restore / clean / write events in one list.

### Region & Siri AI

- Region triplet (LL/A) + regulatory model auto-matched from the verified machine table; only existing keys are written (anti-bounce).
- Native Siri AI (no hardware spoofing) / experimental mode (spoof + `SiriMode=2`, iOS 27+, unknown machines refused).
- Factory-baseline protection: Audio Intelligence ships false; forcing it breaks photos' high-quality Clean Up (Erosion-CN v0.8.5, device-verified).

### System-level and cleaner

- Supervised Mode toggle; app save backups; system container shortcuts.
- Cleaner defense in depth: 16-path blacklist, (dev,ino) identity re-check, three-stage confirmation gate; budgeted measurement + incremental cache; per-app progress; cumulative stats.
- Enumeration speedups: parallel MCM activation, concurrent lsd probes, dynamic pathleak ceiling, scan diagnostics (watchdog).
- Sources: AltGallery as the sole default source (AltStore-format adapter); downloaded IPAs hand off to the share sheet.
- Update check: automatic at launch + 5-minute foreground throttle + manual; prompt offers Cancel / Update; risk system: structured copy + full-screen red confirmation + version-limited red banner.

## Install & signing

The IPA is unsigned and must be signed with your own tool (LCSign / Sideloadly / Impactor / Xcode).

**iOS 26.7+ / 27.x must keep the App Group entitlement** (Sideloadly drops it; use Impactor or Xcode).

Current build: `3106-3.2.19-unsigned.ipa` / build 47. On iOS 17/18 the chain runs automatically at launch only while no failure is on record; once one is recorded, start it from the Unlock banner (a confirmation is asked after 3 tapped attempts in a row). On A18 / A18 Pro devices (iPhone 16 and later) a failed chain can be retried in-app since 3.2.13 releases the 2GB wired allocation, so killing the process is no longer required. If the device reboots mid-chain, the session log is kept at Files › 3106 › 3106-previous.log. Overwrite installs no longer replay onboarding.

## Download & update check

The in-app update check uses **Gitee** (the old GitHub account is suspended; GitHub API, raw, and releases are all unavailable):

- Releases: <https://gitee.com/tangzhanyuan/3106/releases>
- Update manifest: <https://gitee.com/tangzhanyuan/3106/raw/3106/update.json>
- Current build: `3106-3.2.19-unsigned.ipa` / build 47, SHA256 per `dist/SHA256SUMS.txt`
- GitHub Releases is an IPA mirror only and is not used by the in-app updater.

## License

GPL-3.0-or-later. Based on 3105 (YangJiiii) and worse_query (forcequitOS) among other GPL projects; see NOTICE.md and the in-app acknowledgements (9 entries).
