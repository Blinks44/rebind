# Device recovery and scrolling

2026-12-25 · Rebind 1.4.2 (60) · awaiting_verification

A G915 TKL showed a cycling effect despite a saved static color. Opening Rebind restored the color. The original device event sequence is unknown. A simulated power transition reproduced a missed color write. Rebind now invalidates cached color on a managed wake and reapplies it through the existing guarded lighting path. Battery refresh still leaves idle lights off.

A receiver link-up can trigger one delayed retry for its own unanswered or incompletely read slot. Discovery already reads batteries, so overlapping battery refresh skips that session. Closing the HID++ endpoint clears its pending lighting state and cards even if other interfaces survive. Reusing a slot for another model or category drops the stale battery reading. Repeated Magic Mouse scroll begins require fresh contact data. Owned trailing events and momentum retain their existing handling.

## Verification

The new wake and stale-contact tests failed before the respective fixes. The final focused run passed 53 tests in eight suites. The broader Swift Testing run passed 1,016 tests in 152 suites. The full run started before the battery and endpoint cleanup changes passed 1,015 Swift tests and 28 UI tests. Two Tab navigation tests skipped because they require an active test window. The local HIDPP package passed 33 XCTest and eight Swift Testing tests.

Formatting and strict lint passed. Finder timed out during DMG styling. Packaging with REBIND_DMG_SKIP_FINDER_LAYOUT=1 passed app and image signature checks, image verification and checksum validation. The local package is signed and unnotarized. No installation or publication.

## Hardware checks

1. Keep the window closed. Confirm static color on keys and logo after idle, keyboard power cycling and Mac sleep. Check that G HUB blocks writes.
2. Reconnect a receiver mouse and verify saved settings and charge. Check a replacement in the same slot and an interrupted lighting change.
3. Check two- and three-finger Magic Mouse scrolling, momentum and ordinary scrolling after contact loss.

## References

[Solaar reconnection handling](https://github.com/pwr-Solaar/Solaar/blob/master/lib/logitech_receiver/device.py), [OpenRGB profile restoration](https://gitlab.com/CalcProgrammer1/OpenRGB/-/merge_requests/2268) and [LinearMouse scrolling](https://linearmouse.app/en/) informed the review. No protocol or dependency was added.
