# Rebind: roadmap

Updated 2026-12-26. [STATE](STATE.md) indexes current work; [SPEC](SPEC.md) owns behavior and [CAPABILITIES](CAPABILITIES.md) owns evidence. Builds and general confirmations do not establish every hardware/platform case.

## Current release scope

The planned app functionality and English soft-design source are implemented: keyboard/mouse remapping, shared actions, profiles, per-app rules, settings, device/scrolling support and six languages. Both trackpad categories have 12 presets; Magic Mouse has eleven Experimental tap/click/vertical-scroll presets, including side taps, two/three-finger clicks and two/three-finger scrolling ([INPUT-018](tasks/INPUT-018-magic-mouse-three-finger-scroll.md)). The tester confirmed ordinary operation of all eleven presets on 2026-11-10, including both three-finger scroll directions; retain only the named settings/safety/accessibility/platform gates. The earlier overall manual pass is preserved; later October 20 testing identified five wheel/window regressions ([FIX-001](tasks/FIX-001-wheel-and-window-regressions.md)), with all bounded fixes now accepted by the tester, including improved foreground opening after the build-7 Monny comparison. Do not repeat accepted basic gesture tests as wholly unverified.

The pre-release [copy audit](tasks/REL-004-release-copy-and-documentation-audit.md) found no critical missing input feature. Three-step first run and Sparkle updates are implemented ([REL-005](tasks/REL-005-onboarding-and-updates.md)); current source/package and dated tester acceptance are in [STATE](STATE.md). Starter setups are implemented from the approved design ([SETUP-001](tasks/SETUP-001-starter-setups.md), build 50); signed packaging passes with the explicit plain-layout option; finish installed/device/accessibility checks. Single-step window layout undo is included in 1.4.3. Keep the current pool and verified engine stable; fix reproduced defects.

Outside current scope: Caps Lock, Fn/Globe and left/right modifier distinction; modifier-only triggers; ordinary primary/secondary mouse buttons as triggers (except attributed Magic Mouse two/three-finger clicks); physical-device rules, automatic profiles and touch swipes/pinch/rotation. Pointer speed/acceleration remain macOS settings; supported Logitech sensor DPI is a separate hardware feature. [INPUT-015](tasks/INPUT-015-touch-release-scope.md) owns the settled finite touch decision.

## Next

Verify the combined [1.5 actions and rule editor](tasks/RADIAL-001.md) on installed builds. Check menu invocation and cancellation, foreground transitions, manual profile feedback, accessibility and upgrades from 1.4.3 and the build 66 checkpoint.

Finish installed checks for [1.5.0 Logitech controls, lighting and quick actions](tasks/LOGI-001.md). The user moved per-app scrolling, new gestures and broader device support to later work. Verify MX thumb-wheel reporting over supported transports before adding independent per-app directions or wheel diversion.

The [device recovery follow-up](tasks/DEVICE-001.md) checks connected G915 behavior and extends experimental support to compatible HID++ 0x8071 keyboards/mice. Build 30 corrects build-28 visible idle-off by explicitly driving power from native idle/activity events. Automatic off and key-press wake are tester-confirmed; finish reconnect/power-cycle/G HUB acceptance; Never remains withheld. Broader brands need a suitable backend; the [reuse audit](research/rgb-lighting.md) records current candidates and limits.

1. **Finish accessibility review:** [FIX-002](tasks/FIX-002-window-action-compatibility.md) window actions in Finder/Chrome/ChatGPT and the build-10 first run are user-confirmed. FIX-001’s wheel/window/card regressions are tester-accepted and closed. Preserve accepted keyboard/sleep/pause/permission-loss and update behavior; VoiceOver and accessibility preferences remain separately qualified. Both bounded regressions are done; do not reopen them from stale build-7/8 handoffs. The installed build-11 accessibility/copy pass is preserved in the release queue; detailed unreported controls/preferences remain qualified.
2. **Preserve update acceptance:** user confirms the update works and configuration/access remain usable; exact installed hash/build is unspecified. Keep the same Apple Development identity for further testing; no Developer ID migration is planned now. Another-Mac/current-signature installation remains unverified.
3. **Resolve support claims:** test macOS 15 (VM for UI/actions, a real Mac for touch input, [PLAT-001](tasks/PLAT-001-macos-15-support.md)) and macOS 26 on an available Mac; keep Intel unverified unless actually tested. Retain task-specific hardware/safety limits and report real-grant normal-profile CPU/latency only when measured. The old isolated paused/no-grant CPU result (~1.5%) is not active-rule performance.
4. **Verify the published update:** test Sparkle from 1.4.2 (59) to 1.4.3 (61) with rules and Accessibility preserved; 1.2.0 → 1.3.0 passed on 2026-10-29. The website download URL always serves the latest release. Use [RELEASING](RELEASING.md) for future publication; no release or deployment is automatic.

## Released follow-ups with open checks

The 2026-10-24 scope shipped in 1.1.0: [PERF-001](tasks/PERF-001-background-wakeups.md) background wakeups, [ACTION-001](tasks/ACTION-001-standard-actions.md) standard actions, [LIGHT-001](tasks/LIGHT-001-keyboard-lighting.md) experimental 0x8071 lighting and [FIX-004](tasks/FIX-004-shortcuts-held-release.md) responsive held release. Their remaining installed/hardware checks stay in those tasks; other REVIEW-003 simplifications remain separate bounded work. No new release scope is chosen yet.

## Release gates

- [ ] SPEC §15 walkthroughs on an identified artifact/environment; outstanding task matrices closed or explicitly limited. Preserve the reported successful general pass.
- [ ] Safety: release/suppression ownership, Secure Input, permission loss, sleep/lock recovery, emergency pause; measured callback/action latency. Detailed open cases stay in owning tasks.
- [ ] Accessibility: normal-build keyboard/focus, VoiceOver, Increase Contrast, Reduce Motion/Transparency; all six languages at minimum width. Automated layouts/editor routes pass; speech/preferences/fluent proofreading remain separate.
- [ ] Search active/inactive appearance and Dock/Menu Bar/tint acceptance of the current artwork, including battery-menu keyboard/VoiceOver ([UI-024](tasks/UI-024-keyboard-navigation.md), [BRAND-001](tasks/BRAND-001-icon-runtime.md)).
- [ ] Platforms: macOS 15 and 26 execution; Intel only if claimed.
- [ ] Distribution: distinct stable-signer update preserves rules/access; final source/tag/version/artifact aligned; signed, non-notarized DMG and SHA-256 published and downloaded successfully; first Sparkle update between two published builds passed 1.2.0 → 1.3.0 with rules and Accessibility kept; six-locale website visual/download review and deployment. Keep license/notices and private security-report route usable.

Evidence: [release queue](verification/release-candidate.md), [tasks](tasks/README.md), [research](research/README.md) and [history](history/README.md). No new feature is required merely because another remapper offers it.

Current signing and recovery instructions: [SIGNING](SIGNING.md). Apple Development is the current local test route; no notarized/customer-distribution acceptance follows from local packaging.
