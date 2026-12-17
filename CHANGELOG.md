# Changelog

All important changes to this project are in this file.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [0.9.1] - 2026-12-17

### Changed

- The charts of 7 days and 30 days in **History…** show the highest value of each hour or 4 hours, so their lines are smooth. The lowest value after a reset stays in the chart.
- In the charts, a line changes to orange and red within 1 % below the threshold, without the gray in between.

## [0.9] - 2026-12-17

### Changed

- On macOS 26 and later, the app icon is made of Liquid Glass and follows the icon style that you choose in **System Settings → Appearance**, such as dark, clear or tinted.
- On macOS 26, the menu shows a symbol next to each command, as the menus of macOS 26 do.
- The charts in **History…** draw smooth lines. With **Color Values by Usage** on, a line turns orange from 80 % used and red from 95 % used, as the values in the menu bar.

## [0.8] - 2026-12-14

### Added

- **History…** (⌘Y) in the menu: a chart of each limit over the last 24 hours, 7 days or 30 days.
- Rules can run when a limit resets: choose **When: Limit Resets** in a rule. The input of a shortcut has the new field `event`.
- **Color Values by Usage**: the menu bar shows a value in orange from 80 % used and in red from 95 % used. It is on by default, and you can turn it off in **Settings… → General**.
- **Show Time Until Reset** in **Settings… → General**: the menu shows when a limit resets as the time left, for example “resets in 1 hr, 40 min”. It is off by default.
- After a failed update, the menu bar shows the last values dimmed, and the tooltip says when they are from.
- The menu shows how old the last update is, if it is more than an hour ago.
- After a network error, a busy usage API (HTTP 429) or a server error, the app tries again after 1, 2, 4, 8 … minutes, up to the auto refresh interval. The menu shows the time of the next try.
- **Run claude in Terminal** in the menu when the login of Claude Code expired. The app updates by itself as soon as Claude Code saved a new token.
- VoiceOver support: the menu bar item reads each value with the name of its limit and its color (high or critical), each row of the menu is one item, the **Active** checkboxes in the Rules pane read their rule, and the charts in **History…** have a summary and an audio graph.
- The About window links to the source code on GitHub.

### Changed

- **Auto Refresh** moved from the menu to **Settings… → General**.
- The app sees an expired login in the Keychain item and does not send the old token to the API.

## [0.7] - 2026-12-08

### Changed

- The usage in the menu shows as small text in two columns, no longer dimmed.

## [0.6] - 2026-11-11

### Added

- MIT License. The About window shows it.

## [0.5] - 2026-11-11

### Added

- **Check for Updates Automatically**: the app checks GitHub once a day, and the menu shows **Download Version …** when a new version is available.
- **Menu Bar** setting to choose the limits in the menu bar, and **Show** to show the percentage that is left.
- Rules can use the weekly limit of a single model.

### Fixed

- A rule that was inactive while its limit reset runs again when the usage reaches its threshold after you turn it on.

## [0.4] - 2026-11-11

### Added

- Rules: show a notification or run a shortcut when the 5-hour, weekly or extra usage reaches a threshold.
- **Settings…** window for the rules and **Launch at Login**.

### Changed

- **Launch at Login** moved from the menu to the Settings window.
- The weekly limit of a single model shows the name of the model, for example “Weekly (Fable)” instead of “weekly scoped”.

## [0.3] - 2026-11-11

### Added

- **Launch at Login** menu item.
- **About ClaudeUsageBar** menu item, which shows the version and a link to marcgoertz.de.
- German translation of the app and of its Internet Access Policy.

### Changed

- Reset times and extra usage amounts follow the time format, language and region of the Mac.
- Menu items use title-style capitalisation, as in other Mac apps.
- The menu bar shows a warning triangle instead of the gauge when the last update failed.

## [0.2] - 2026-11-11

### Added

- Internet Access Policy. Firewalls such as Little Snitch show why the app connects to `api.anthropic.com`.

## [0.1] - 2026-11-10

### Added

- Menu bar title with the 5-hour and weekly usage.
- Menu with all limits, reset times, extra usage and the last update time.
- Manual refresh and auto refresh every 5 to 60 minutes.
- Refresh after the Mac wakes from sleep.
- App icon.
- Universal app for Intel Macs and Macs with Apple silicon.
- Releases are a DMG file with an illustrated window. Drag the app to the `Applications` folder to install it.
- README with a screenshot, and changelog.
- SwiftLint check in GitHub Actions.

[Unreleased]: https://github.com/mrcgrtz/claude-usage-bar/compare/v0.9.1...main
[0.9.1]: https://github.com/mrcgrtz/claude-usage-bar/releases/tag/v0.9.1
[0.9]: https://github.com/mrcgrtz/claude-usage-bar/releases/tag/v0.9
[0.8]: https://github.com/mrcgrtz/claude-usage-bar/releases/tag/v0.8
[0.7]: https://github.com/mrcgrtz/claude-usage-bar/releases/tag/v0.7
[0.6]: https://github.com/mrcgrtz/claude-usage-bar/releases/tag/v0.6
[0.5]: https://github.com/mrcgrtz/claude-usage-bar/releases/tag/v0.5
[0.4]: https://github.com/mrcgrtz/claude-usage-bar/releases/tag/v0.4
[0.3]: https://github.com/mrcgrtz/claude-usage-bar/releases/tag/v0.3
[0.2]: https://github.com/mrcgrtz/claude-usage-bar/releases/tag/v0.2
[0.1]: https://github.com/mrcgrtz/claude-usage-bar/releases/tag/v0.1
