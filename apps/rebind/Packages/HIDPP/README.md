# HIDPP

HIDPP contains the platform-independent Logitech HID++ protocol support used by LinearMouse. It provides report transport, receiver-slot routing, feature discovery, Adjustable DPI, and Hi-Res Wheel commands.

Platform-specific device wrappers conform to `HIDPPDeviceIO`; the module does not depend on LinearMouse or PointerKit.

## Vendored copy in Rebind

Copied on 2026-10-15 from [linearmouse/linearmouse](https://github.com/linearmouse/linearmouse) `Modules/HIDPP` at commit `843d9a070cc64d56b07fc7f16d03b0f34ff33412` under its MIT license (`LICENSE`). Rebind changes:

- Thumb-wheel discovery (0x2150) and standard report interval reads and writes with readback (0x8060), with [protocol decisions and hardware coverage](../../../../docs/tasks/LOGI-001.md).
- `HIDPPFeatureID` gains `smartShift` (0x2110) and `smartShiftEnhanced` (0x2111).
- `HIDPPTransport` treats a HID++ 1.0 error reply (sub-ID 0x8F) as a failure, so a request to an empty receiver slot ends at once instead of timing out.
- New `Features/SmartShift.swift`, `Features/DeviceName.swift`, `Features/Battery.swift` (0x1000/0x1004), `Features/ReprogControls.swift` (0x1B04 diversion and its notifications) and `Features/OnboardProfiles.swift` (0x8100 host mode), with tests.

- New `Features/BrightnessControl.swift` (0x8040) and `Features/RGBEffects.swift` (0x8071), added 2026-10-27: read capabilities, brightness, complete static-zone inventory, volatile effects, software ownership and native power mode/policy. Encoding tests use protocol facts; no Solaar/OpenRGB source is copied. App-side model admission, measured brightness levels, ownership lifecycle and battery policy remain outside this platform-independent package.
- Experimental RGB continuation adds advertised separate illumination, per-zone Disabled effects and monochrome/incomplete-inventory rejection. Brightness is optional for the color engine; no per-key, EEPROM or older 0x8070 write path is introduced.
