# Logitech capability discovery for 1.5

2026-12-26 · awaiting_verification · local 1.5.0 (68)

The diagnostic tool is read-only. Run `apps/rebind/tools/logitech-probe.sh` with the device awake. It compiles the vendored Swift transport and the app's nonexclusive IOKit reader into a temporary command. It requests model, kind and feature metadata. It does not enable receiver notifications, divert controls, set hardware options, record input or edit Rebind settings. A timeout is inconclusive. An explicit zero feature index means absent on that connection.

The app reads 0x2150 on mice and 0x8060 on mice and keyboards during discovery with a shared 350 ms response budget per device. Copy Report includes only confirmed snapshots, grouped by device kind without identifiers. Optional failures do not schedule more settings writes. The existing battery timer and Quartz event path are unchanged.

## Measurements

On macOS 27.2.1 arm64, both LIGHTSPEED devices advertised 0x8060 intervals of 1, 2, 4 and 8 ms, and two 0x1B04 controls. This is a firmware capability list. It does not establish measured event frequency or safe remapping. Neither device advertised extended rate 0x8061.

| Device | Observed capabilities |
| --- | --- |
| G603 via C539 | Adjustable DPI 0x2201 reported 237 values from 200 to 12000. No extended DPI, thumb wheel or SmartShift. No divertible gesture control at 0x00C3. |
| G915 TKL via C545 | No Fn inversion at 0x40A0, 0x40A2 or 0x40A3. The keyboard did not answer one pass and answered on retry. |

Build 63 also queried the first two control descriptors on each receiver. Both returned 0x00D1 and 0x00D2 with flags 0x60. [Solaar control IDs](https://github.com/pwr-Solaar/Solaar/blob/master/lib/logitech_receiver/special_keys.py) identify these as host channel selectors. This does not identify a usable physical button. No diversion or key capture was attempted.

## Standard polling rate

[OpenLogi](https://github.com/AprilNEA/OpenLogi/blob/master/crates/openlogi-hidpp/src/feature/report_rate.rs) uses function 2 with the interval in milliseconds. Solaar notes a potential conflict with onboard profiles. Keep profile mode untouched, including on G915 TKL. Recheck the live device name, feature index, mask and write permission before sending the command. Read back the interval even after a missing acknowledgement. Never replay a rate on discovery, wake or reconnect.

## Protocol decisions

- Retain the local MIT LinearMouse-derived HIDPP transport, existing request matching, deadlines and app I/O ownership. IOKit exposes interfaces but a Quartz horizontal delta cannot identify a dedicated thumb wheel. No drop-in Swift Package Index replacement was identified. [niw/HIDPP](https://github.com/niw/HIDPP) is a separate transport. No new dependency or copied third-party code.
- [OpenLogi protocol features](https://github.com/AprilNEA/OpenLogi/tree/de4fc41326a13a1a03ae641763286ae140bd7602/crates/openlogi-hidpp/src/feature) and [wheel handling](https://github.com/AprilNEA/OpenLogi/blob/de4fc41326a13a1a03ae641763286ae140bd7602/crates/openlogi-device/src/thumbwheel.rs) (Apache-2.0) document signed delta, default orientation, inversion, native and diverted resolutions. [Solaar feature IDs](https://github.com/pwr-Solaar/Solaar/blob/e7304c4c451cc9bb4f206a914844525e67856a28/lib/logitech_receiver/hidpp20_constants.py) and [settings](https://github.com/pwr-Solaar/Solaar/blob/e7304c4c451cc9bb4f206a914844525e67856a28/lib/logitech_receiver/settings_templates.py) (GPL-2.0) corroborate independent direction and diversion settings.
- Native and diverted reporting are mutually exclusive. Never map generic horizontal scroll to a dedicated trigger. The tested decoder is not installed as an input handler. Validate both directions, mode restoration and unbound scrolling before adding per-app bindings. Preserve the existing manual profile and category-wide semantics.
- SmartShift Enhanced force needs the torque capability bit, distinct from release speed. DPI presets must use advertised steps. Temporary precision would require restoring the previous setting on release and cancellation. Treat extended DPI, report rate, Fn variants and extra buttons as separate protocols. A feature ID alone never authorizes a write.

## Verification and next step

The HIDPP suite passed 33 XCTest and 12 Swift Testing tests, including synthetic direct and receiver routing, sign, inversion, zero rotation, wrong feature, truncated reports and rate bounds. The app passed 1,022 Swift Testing tests in 152 suites, formatting and strict lint. The separate UI XCTest suites were not run for this change. Local 1.4.3 (62) passed app and DMG code-signature checks, image verification and SHA-256 validation. No installation or publication.

Next, run the probe with an MX thumb wheel over Bluetooth and a receiver, plus a direct wired HID++ device where supported. Verify states and physical direction before authorizing diversion. Bluetooth, direct USB, MX wheel events and live companion conflicts remain open. No dedicated thumb-wheel trigger is enabled.

Build 63 passed 33 HIDPP XCTest and 14 HIDPP Swift Testing tests plus 1,024 app Swift Testing tests in 153 suites. Cases include lost acknowledgements, unchanged intervals, revoked permission, changed model and unsupported transports. App format, strict lint, local packaging, signature validation for app and DMG, image verification and SHA-256 passed. No UI XCTest, real rate write, install or publication.

## Devices and hardware check, build 64

Inspected the live Rebind Sketch screens 36, 66, 67 and 69. Reused the Devices card rows and existing selector. No Sketch edits. DPI shortcuts filter 400, 800, 1200, 1600, 2400 and 3200 by the reported list. G915 TKL presets change the shared color only.

A temporary client used the same HIDPP module and endpoint implementation as the app. G603 (host mode) reported 1 ms, then 2 ms twice, then 1 ms after restoration. G915 TKL (onboard mode) kept 1 ms on both reads after the 2 ms request. A separate inventory pass confirmed 1 ms on both. No profile mode changes. The observed mode difference does not prove causation. G915 TKL is display-only in Devices. The test read firmware settings, without measuring event cadence or driving the installed UI.

On 2026-12-26, a Devices routing test failed when two identical requests arrived before SwiftUI observed the cleared destination. An immediate repeat reproduced it with a two-second deadline. ContentView now observes a revision for each request. The regression test waits for consumption and immediately repeats the request. The app passed 1,025 Swift Testing tests in 153 suites and the device layout XCTest. HIDPP passed 33 XCTest and 14 Swift Testing tests. Other UI XCTest suites were excluded.

The final device layout fixture covered ten states, six languages, two appearances and two window sizes. Reusing the window across appearances removed the excess window warning. The immediate route regression passed again with an AppKit nested layout warning. Check for this warning during installed menu use. Format, strict lint, local 1.5.0 (66) packaging, app and image signature checks, image verification and SHA-256 passed. No installation, notarization or publication.

## Lighting and quick actions, build 65

The December 26 scope keeps keyboard rates in diagnostics only. The driver also rejects keyboard rate requests. Keep G603 rate selection and the DPI slider with supported shortcuts. Broader scrolling and gesture work moves to later versions.

- [OpenLogi](https://github.com/AprilNEA/OpenLogi/blob/master/README.md) combines a menu bar with device controls and color choices. [SignalRGB](https://docs.signalrgb.com/guides/device-configuration/about-brightness/) distinguishes device brightness from layout brightness. Rebind keeps named actions in the existing catalog and stores colors and brightness together, independently of idle and low-charge policies.
- [Solaar zone discovery](https://github.com/pwr-Solaar/Solaar/blob/master/lib/logitech_receiver/hidpp20.py) provides the location and capability interpretation. The G915 TKL C545 returned location 2 (logo) at index 0 and location 1 (primary) at index 1. The RGB capability mask was 0x0004, with no readable-effect bit. Do not treat an acknowledgement or a saved setting as live RGB. No physical color changes were made because the original effects could not be established. The existing HIDPP transport handles this subset without a second driver.
- Schema 54 loads schema 53 with no independent logo, saved slots or automatic dimming. An independent logo requires a primary color. Only a recognized two-zone pair enables separate colors. Tests exercise reversed zone order, ambiguous descriptors, command colors, red override, charging recovery, invalid slots, migration and revoked writes.
- Three slots and reapply share the category-wide Rebind control path. The most recent request is consumed by the main actor and dropped on cancellation. Device I/O remains on serial receiver queues. A battery refresh skips pending manual lighting writes. Presets survive edits to the current lighting settings. See [usage](../USAGE.md#logitech-controls-in-15).

### Candidate verification

On 2026-12-26, the full build 65 app run passed 1,033 Swift Testing tests in 153 suites plus 28 XCTest cases. Two physical Tab tests skipped because their windows lacked focus. The HIDPP package passed 33 XCTest and 14 Swift Testing tests. App format, strict lint and Git whitespace checks passed. The full run logged an AppKit window-count warning during General Settings fixtures, a nested layout warning during repeated navigation, and QoS warnings in the existing held-output ordering test. These are test observations. Installed behavior has not been established. Local 1.5.0 (65) passed app and DMG signature verification, image verification and SHA-256 checks. No installation, notarization or publication.

### Menu polish, build 66

Sketch screens 51–53 show one Pause row between Profile and Settings. The submenu now groups 5, 15, 30 and 60 minutes above a separator and an indefinite pause below it. A single Resume command replaces it while paused. The actions request an explicit state so an expired timer cannot turn a stale Resume click into a new pause. The native menu test checks Russian labels and exercises timed pause, early resume and manual pause using an isolated store. No Sketch edits.

The route test now starts with setup completed so the welcome sheet cannot overlap the navigation under test. The General Settings fixture reuses a window per state, and the held-output test gives the press and release threads matching priority. Build 66 passed 1,034 Swift Testing tests, 47 HIDPP tests, format, strict lint and four focused XCTest cases. Two more Tab tests skipped without focus. The three build 65 warnings did not recur in this focused run. The other UI XCTest suites were last run on build 65. Local 1.5.0 (66) passed app and DMG signature, disk image and SHA-256 verification. No installation, notarization or publication.

### Idle recovery, build 68

The idle transition used to discard the last confirmed output. When battery policies were enabled and no sample was available on wake, this left the keyboard on its firmware colors. Keep the confirmed output and request one restore on activity. The simulated two-zone test checks both colors and avoids a second write on the next refresh. The brightness control distinguishes a battery limit from ordinary hardware brightness. Lighting actions now describe presets and reapplication in all six languages.

See the [combined build checks](RADIAL-001.md#build-68-review) for app and HIDPP test results.

On 2026-12-27 the tester confirmed lighting, idle and wake in normal use. This does not isolate delayed battery reports, system sleep or a receiver power cycle. See [1.5.0 release checks](REL-150.md).

Next, verify separate zone colors on a known baseline, charging, G HUB transitions, reconnection, G603 DPI, menu and bindings, VoiceOver and update preservation. Do not infer physical RGB correctness from simulated responses.
