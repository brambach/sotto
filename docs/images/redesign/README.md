# Sotto on macOS

Each folder contains 26 native captures from macOS 26.5.2 at 2× display scale. The original build at `c707212` forced dark windows even when the app requested light mode. It had no glass picker, so each row shares one set of original screenshots.

| Appearance | Before | Automatic | Clear | Tinted | Dark |
|---|---|---|---|---|---|
| Light | [Original](before/light/) | [Automatic](after/light/system/) | [Clear](after/light/clear/) | [Tinted](after/light/tinted/) | [Dark](after/light/dark/) |
| Dark | [Original](before/dark/) | [Automatic](after/dark/system/) | [Clear](after/dark/clear/) | [Tinted](after/dark/tinted/) | [Dark](after/dark/dark/) |

## Recording

| Style | Light mode | Dark mode |
|---|---|---|
| Original | ![Original in light mode](before/light/recording.png) | ![Original in dark mode](before/dark/recording.png) |
| Automatic | ![Automatic in light mode](after/light/system/recording.png) | ![Automatic in dark mode](after/dark/system/recording.png) |
| Clear | ![Clear in light mode](after/light/clear/recording.png) | ![Clear in dark mode](after/dark/clear/recording.png) |
| Tinted | ![Tinted in light mode](after/light/tinted/recording.png) | ![Tinted in dark mode](after/dark/tinted/recording.png) |
| Dark | ![Dark glass in light mode](after/light/dark/recording.png) | ![Dark glass in dark mode](after/dark/dark/recording.png) |

The listening capsule measures 96 × 32 points. The transparent space around it leaves room for the edge, shadow and wider error messages. The idle image is transparent by design. The meter uses synthetic input, so bar heights vary between captures.

## Windows and menu

| Before | After in light mode | After in dark mode |
|---|---|---|
| ![Original menu](before/light/menu.png) | ![Recent](after/light/system/menu.png) | ![Recent in dark mode](after/dark/system/menu.png) |
| ![Original preferences](before/light/settings.png) | ![Settings](after/light/system/settings.png) | ![Settings in dark mode](after/dark/system/settings.png) |
| ![Original permissions](before/light/permissions.png) | ![Permissions](after/light/system/permissions.png) | ![Permissions in dark mode](after/dark/system/permissions.png) |
| ![Original Teach Sotto](before/light/corrections.png) | ![Teach Sotto](after/light/system/corrections.png) | ![Teach Sotto in dark mode](after/dark/system/corrections.png) |

Automatic follows the Mac’s appearance. Clear lets more of the background through. Tinted uses the Mac’s accent color, green here. Dark keeps the indicator, glass accents and popover dark while the main windows follow the system. AppKit draws the popover material. Its background can look flatter in an isolated window capture than it does over a desktop.

Each folder also includes permissions granted, model download, the test editor before and after dictation, an empty menu, a paste warning, the corrections library before and after saving, and the rule editor. The four status images show Sotto’s button alone. The reduced example shows a static, opaque indicator.

## Design and capture notes

The windows use system typography, SF Symbols, 20-point outer insets, 12-point group spacing and 12-point corners for custom groups. Native forms and buttons keep their own spacing. The pill sits 18 points above the bottom of the visible screen. Reduce Motion stops the live meter and skips the scale transition. Reduce Transparency and Increase Contrast give glass elements an opaque background.

I compared these with Apple’s [System Settings](https://help.apple.com/assets/69DD569682238CF8EC0621E2/69DD569982238CF8EC0621E9/en_US/1a55c8ea0fef87ffd5215a0ef88a615c.png), [Control Center](https://help.apple.com/assets/69DD569682238CF8EC0621E2/69DD569982238CF8EC0621E9/en_US/5f1603a45534476fcfc0d06e26ee5b4e.png) and [Siri](https://help.apple.com/assets/69DD569682238CF8EC0621E2/69DD569982238CF8EC0621E9/en_US/77a8b51a0aaac3fe493c7437d8374aec.png). Apple’s [Meet Liquid Glass](https://developer.apple.com/videos/play/wwdc2025/219/) informed where to use glass and where to keep a standard reading background.

I also checked the older material and high contrast branches in a preview on macOS 26. I haven’t tested on a Mac running 15.4 or used VoiceOver to navigate the app.

For the original images, I expanded the capture sequence in a local archive of `c707212` without changing its views. The [development guide](../../development.md#screenshots) explains how to render the current set.
