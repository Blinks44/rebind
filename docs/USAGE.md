# Using Rebind

Rebind assigns actions to keys, mouse buttons and supported touch gestures. It runs locally and keeps working when you close its window. The current touch features are experimental; see [supported subsets and limits](CAPABILITIES.md).

## Start with one binding

1. Install the app in Applications and open that copy. For a downloaded build blocked by macOS, follow [first-launch instructions](../README.md#install).
2. Allow Rebind in **System Settings → Privacy & Security → Accessibility**. Return to Rebind and check the status. If event sending is still unavailable, choose **Allow Event Sending** and follow the displayed instructions.
3. Choose **Keyboard**, **Mouse**, **Trackpad**, **Magic Trackpad** or **Magic Mouse**. The two trackpad categories have independent bindings.
4. Choose **Add Binding**. Record a key/shortcut or middle/extra mouse button. For a touch device, select a complete gesture. Recording a trigger or output shortcut does not run its action. Escape cancels recording.
5. Choose an action, complete any required fields, save, and enable bindings. New configurations start paused.

A binding works in all apps unless you select one in the editor. An app-specific binding replaces an all-app binding with the same trigger while that app is in front. Profiles switch manually; naming a profile after a mouse does not restrict it to that mouse.

## Temporary pause, battery warnings and window undo

- In the menu bar, choose **Pause** and select 5, 15, 30 or 60 minutes, or **Until I resume**. Choose **Resume** to turn bindings back on at any time. Quitting Rebind or replacing the configuration cancels the timer and leaves bindings paused.
- When battery display is enabled, an exclamation mark appears beside the menu bar icon if any reported level is at or below 15% and the device is not charging. Hover for names and levels. Sleeping devices can retain their last reported charge.
- Assign **Undo Last Window Layout** in the Windows category. It restores one successful Rebind move or resize in the current session. Focus the same window and leave its position, size and display arrangement unchanged. Undo does not affect edits inside the app.

## Actions and bindings in 1.5

- Choose **Radial Menu** in the action picker, then **Edit…**. Select a direction and assign an action. Switching to four directions preserves the diagonal assignments. Choose **Done** and save the binding. Hold the assigned mouse button, move toward an action and release. Return to the center or press Esc to cancel. After a keyboard shortcut or gesture, or when the ring shifts to fit the screen, click a sector or use the arrow keys and Return. Tab cycles through assigned directions.
- Choose **Action Sequence** and add steps in order. Set each delay in milliseconds. Use the arrows to reorder steps. **Copy steps from…** appends a copy of another sequence in this profile. Press Esc to interrupt a running sequence. New key presses and mouse clicks, a failed step or an unexpected change of app stop the remaining steps.
- Enter a name and group in the binding editor. Open the options menu beside the profile to filter by group, find a trigger by pressing it, change all visible results, or undo and redo binding edits. The last 20 edits are available until you switch profiles, replace the configuration or quit. The options menu on a binding shows when it runs and any app-specific overrides.

## Logitech controls in 1.5

Open **Devices** with the device awake. Quit G HUB before changing settings it controls.

- **G603 over LIGHTSPEED.** Choose a supported DPI preset or use the slider. Polling rate offers the intervals reported by the mouse. Rebind checks the rate after a change. The mouse can reset it on reconnect. Keyboard polling rates appear only in diagnostics.
- **G915 TKL.** Choose a color, then enable **Use a different color for the logo** to set the logo independently. Turn that option off to use the key color for both zones. The color controls show your preference. This keyboard does not report its current RGB colors.
- **My presets.** Save the current colors and brightness to one of three slots. Applying a slot turns on lighting and keeps the idle timer and battery settings. Use the menu bar to change brightness, turn lighting off, apply a preset or reapply the last saved settings. The menu appears after you save lighting on a compatible keyboard.
- **Quick actions.** In the binding editor, choose **Rebind** and select a lighting preset or **Reapply saved lighting**. A preset number refers to that slot on each connected supported keyboard. Save it before using the binding.
- **Dim as the battery runs low.** This optional setting limits brightness to 25% below 20% charge and 12% below 10% charge. It never increases a lower setting. Charging removes the limit. The red low-battery warning temporarily replaces both colors.

## Useful starting points

- **Control + Mouse Button 4 → Select All** leaves plain Button 4 unchanged.
- **Button 4 + Wheel Up/Down → Increase/Decrease Volume** changes volume while the button is held. A click without scrolling still works normally.
- **Control + Option + Left/Right Arrow → Left/Right Half** moves the active window. Some apps restrict window sizes; full-screen windows must leave full screen first.
- **Three-finger Magic Mouse click → Middle Click** replaces that physical click. Rest three fingers on the surface and press; it is different from a light tap.
- A keyboard **Hold** binding can send one shortcut on a short press and run its chosen action after the hold threshold. Use its **Short press** field. Do not create separate press/double/hold bindings for the same input: they conflict.

## Taps, clicks and macOS gestures

A **tap** is a light touch followed by lifting your fingers. A **click** physically presses the surface. Trackpads have 12 presets per category. Magic Mouse has eight: one/two/three-finger taps, one-finger taps on the left or right half, three-finger click and two-finger scroll up/down. A left or right tap rule wins on its half; a tap in the middle, or on a half without such a rule, counts as an ordinary one-finger tap. There are no swipe, pinch or rotation presets.

Touch capture uses a private macOS interface and may change after system updates. Overlapping macOS gestures can also respond. Rebind explains the relevant setting; change it yourself or choose another gesture. It never changes system gestures automatically. Magic Mouse scroll directions follow your fingers, independently of Natural Scrolling. A recognized stroke performs one action instead of scrolling; unclear starts retain native scrolling.

## Pause and recover

Choose **Pause** in the Rebind menu or turn bindings off in the window. While input capture is active, **Control + Option + Shift + Command + Escape** is the emergency pause shortcut. Pausing keeps your rules. If both app icons are hidden, open Rebind from Applications or Spotlight to reach its window.

If a binding does not work:

1. Check that bindings are on, the correct profile is selected, and the binding is enabled for the app in front. Check **Settings → General → Excluded Apps**.
2. Check **Settings → Permissions**. Enable the running Rebind copy and reopen it if macOS requests that. Password fields can enable macOS Secure Input; leave the field before testing again.
3. For a mouse, check **Devices** in the main window for a competing vendor app. Quit that app and retry if it controls the same buttons. Available settings and battery readings depend on the model and connection.
4. For touch, reconnect the device, lift all fingers, and allow capture to start. Check the native gesture guidance. A disconnected device’s saved rules remain editable.
5. If needed, use **Settings → Advanced → Copy Report** and [report a bug](https://github.com/Blinks44/rebind/issues/new/choose) with steps, version/build, macOS and device model. Do not post your configuration or backups publicly. [Security problems need a private report](../SECURITY.md#reporting-a-vulnerability).

## Backups, updates and privacy

**Settings → Advanced** exports/imports a full backup. Import and reset ask before replacing current data; imported bindings start paused. Export a backup first. Profiles can also be exported/imported individually. **Show Backups** reveals up to 10 different configurations loaded at launch; these are local recovery copies, not an off-device backup or a daily schedule.

Rebind checks for a new version once a day; turn this off with **Settings → General → Check for updates automatically**. **Check for Updates…** in the Rebind menu or the menu bar menu checks right away. When an update is found, Rebind shows what is new and asks before downloading and installing it, then relaunches. Updates are verified with Rebind's signing key before they are installed. macOS may ask for renewed access after a signing change.

Rebind does not keep a typing history or send analytics. Settings and rules stay on your Mac. Text you deliberately save in **Insert Text** is stored unencrypted in the configuration and its backups: do not use it for passwords. User-configured web/Shortcuts actions may access the network; the update check sends no rule, input, device or system data.
