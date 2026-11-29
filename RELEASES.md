# Releases

| Tag | Date | Contents |
|---|---|---|
| `v0.1.0-lab` | 2026-11-21 | First lab build: debug APK (3 ABIs, installable), unsigned release APK, FA user manual |
| `v0.1.1` | 2026-11-21 | Native login (`YmaxAuthActivity`, operator1..6 auto-provision), release signing configured (v1+v2+v3), first signed release APK |
| `v0.1.2` | 2026-11-22 | UI fixes from PO feedback: single labeled call button, Persian labels under all actions, labeled hold/transfer/mute, "turn off" action in call notification, numeric-keypad provisioning |
| `v0.1.3` | 2026-11-22 | In-app dialpad (`YmaxDialpad`), extension directory (`YmaxExtensionDirectory`), "Ymax" branding, labeled recording/menu |
| `v0.1.4` | 2026-11-28 | `ymax://` deep link, IPv6 `ua_init` EINVAL fix (`net_af=ipv4` + link-local filter), dial-box readOnly/IME fix, upstream sync |
| `v0.1.5` | 2026-11-29 | CI release engineering only — no app-behavior changes: `versionName`/`versionCode` injected from the git tag (identifiable builds), new **blocking** `verify` job (versionName vs tag, signature, deep-link scheme), emulator smoke gated behind verify |

Release page: https://github.com/mohammadfj/Ymax/releases

Notes:
- From `v0.1.5`, every tagged build carries `versionName = tag` and a monotonic `versionCode` (10000 + CI run number), so the installed version is identifiable in Settings → Apps.
- The `verify` job is a blocking release gate; the emulator `smoke` job stays informational (GitHub runners have no KVM; boot is flaky) until a KVM-capable runner is available.
- APK artifacts are also produced on every CI run (Actions → Android APK → artifact `ymax-android-apks`).
- QC gate: no release ships without `docs/QC-CHECKLIST.md` fully ticked.
