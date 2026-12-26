# Radial menu for Rebind 1.5

2026-12-27 · 1.5.0 (71) · awaiting_verification

Use the [Sketch source](../DESIGN.md) and [behavior](../SPEC.md#radial-menu). Build 66 contains the Logitech work only for this milestone.

## Interaction research

- [BetterTouchTool circular menu tutorial](https://community.folivora.ai/t/tutorial-circular-floating-menu-that-can-be-shown-by-long-right-click-or-gesture/39847) shows how releasing a trigger can run the hovered action. Use this for supported mouse buttons. Keep existing trigger restrictions.
- [Logitech Actions Ring](https://support.logi.com/hc/en-gb/articles/17859365804439-What-is-the-Actions-Ring-feature-in-Logi-Options) uses eight positions and app contexts. Keep stable slots and use Rebind’s existing app scope. Omit folders to keep each choice one movement away.
- [Kando](https://kando.menu/usage/) supports directional marking and point-and-click selection. Let a quick flick travel beyond the ring. Hover alone must never run an action.

## Evidence and next step

Saved and visually reviewed seven Light/Dark pairs and the guide on page 07 of Rebind.sketch. The saved archive passed its integrity check and contains all 15 frames. The examples illustrate window and browser commands. New menus start empty. No native interaction, accessibility or hardware claims follow from these frames.

## Native implementation

The SwiftUI editor and nonactivating AppKit panel share the ring. A mouse press and its release carry Quartz coordinates so a fast flick can finish before the first frame. The main thread handles screen placement and selection. A menu choice expires when focus changes. A radial button cannot share its trigger with movement or button-scroll rules.

Ordered actions reuse the serial worker and workspace handoff. Delays participate in the existing worker deadline so key releases stay responsive. [Karabiner delayed actions](https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to-delayed-action/) informed cancellation on new input. The first version copies steps between bindings in the active profile. It does not link edits between copies.

The binding options menu covers trigger search, group filters, bulk changes and session history. The row menu explains scope and overrides. The menu bar shows the selected name when multiple profiles exist. See [usage](../USAGE.md#actions-and-bindings-in-15).

## Build 67 verification on 2026-12-26

- Full development run during implementation passed 1,034 Swift Testing cases and 28 XCTest cases. Two physical Tab tests skipped because their test windows did not obtain key focus.
- After the final code changes, the targeted run passed 74 Swift Testing cases and five XCTest cases with the same two skips. Coverage includes geometry on a secondary display, rapid press/release, focus invalidation, keyboard and simulated trackpad invocation, recording suppression, sequence timing and cancellation, atomic batch edits, history, and schema 53/54 migration. The tests use fixtures without sending real remappings.
- The editor sizing test covered all six languages in Light and Dark. Russian Light snapshots of both editors were reviewed during development. Verified all 35 new strings have six translations.
- Formatting, strict lint and diff checks passed. The local release script signed the app and DMG and verified the image for 1.5.0 (67). SHA-256 starts with `ea5e05b74ffd`. No notarization, installation or publication.

## Build 68 review

Command-Tab and other system shortcuts dismiss the ring without selecting a command. Device checks include the mouse inventory. Esc also cancels a queued plan before its first step. A launch may cross into the target app’s rules only while the matching workspace request is claimed. Exclusions still apply. The sequence editor now shows the same storage and length guidance as Insert Text.

A plan also carries a revision between dequeue and startup. New input or a foreground change during that interval invalidates the plan. Backup tests compare the migrated configuration with the original rules and lighting, including a schema 54 logo and preset.

The full app run passed 1,049 Swift Testing tests and 29 XCTest cases. After the dequeue fix all 1,051 Swift Testing tests in 154 suites passed, plus three editor and navigation XCTest cases. Both runs skipped two physical Tab tests without key focus. The HIDPP package passed 33 XCTest and 14 Swift Testing tests. All 67 changed catalog entries since 1.4.3 have values in six languages, including the plural variants. Format, strict lint and whitespace checks passed.

AppKit reported 101 live windows during the full Magic Mouse layout run. The fixture now reuses one window per preset across locales and appearances. Both Magic Mouse layout tests passed without the warning on the isolated rerun.

The local app and Sparkle feed both report 1.5.0 (68). App and DMG signatures, image verification and SHA-256 passed (prefix `8e869edc7f5c`). No installation, notarization or publication.

## Build 69 hover and rendering

Reviewed the live Sketch invocation frames and editor context. The preview highlights the sector beneath the pointer without changing the saved selection. Pointer movement resumes tracking after keyboard navigation unless the selection is already confirmed. A button released during keyboard navigation no longer leaves a pending mouse choice. The panel reuses its hosting view, tracks during event tracking and leaves shadows to the circle and hint capsule. Center and sector symbols use the same sizing and weight.

The focused run passed 57 Swift Testing tests and two layout XCTest cases. Inspected native four- and eight-way renders on white. The bitmap test compares the right sector with and without selection. The fixture does not test the window server's composition over another app. Format, strict lint and diff checks passed.

Local 1.5.0 (69) passed app and DMG signature checks, image verification and SHA-256 (prefix `6787532e9bdb`). No installation, notarization or publication.

## Build 70 pointer tracking

The tester reported missing hover fill in the invoked panel on build 69. A native fixture reproduced a missed selection when drag events moved and the sampled pointer stayed centered. The panel now uses the held button’s drag coordinates, with the current Quartz position for other pointer movement. The release location still determines the final choice. No new event subscription.

On 2026-12-27 the focused run passed 57 Swift Testing tests and three XCTest cases. The new fixture checks synthetic center, right, left and center movement in one live panel, including the right sector’s rendered color and cancellation on release. Format, lint, diff, app and DMG signatures, image and SHA-256 verification passed for 1.5.0 (70), checksum prefix `9bef040e69a4`. No physical input verification, installation, notarization or publication.

## Build 71 menu bar icon

The two [Keycap templates](../DESIGN.md) use the approved 18 pt Sketch paths. The compiled AppKit images passed size, template rendering and alpha checks for the silhouette, arrows and pause bars. On 2026-12-27 the focused run passed 41 Swift Testing tests and three XCTest cases including the live panel drag fixture. Format, lint, diff, app and DMG signature checks, image verification and SHA-256 passed for 1.5.0 (71), checksum prefix `9c9cf7363c7b`. No installation, notarization or publication.

## Installed acceptance

On 2026-12-27 the tester confirmed that sectors highlight in the invoked menu. The exact build, trigger and display setup were not recorded. See [1.5.0 release checks](REL-150.md).

Compare the running and paused icons on light and dark menu bars.

Check the panel over a white document, especially the lower arc and the gap above the hint. Move from arrow keys back to pointer selection, then test hover in the editor without clicking.

Use a disposable profile to check the four-way window and eight-way browser examples, multiple displays, device disconnect, focus changes, lock and secure input. Check keyboard navigation, VoiceOver and Reduce Motion. Exercise a launch followed by a shortcut with the target already running and cold. Verify real updates from 1.4.3 and build 66, including grants and the [device checklist](LOGI-001.md).
