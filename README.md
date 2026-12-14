# ClaudeUsageBar

ClaudeUsageBar is a macOS menu bar app. It shows how much of your Claude plan limits you used.

<img src="docs/screenshot.png" width="321" alt="The menu bar shows 6% · 27%. Its menu lists the usage in two columns: 5-hour, 6% used, resets 3:20 PM; Weekly, 27% used, resets Thu 11:00 PM; Updated 10:28 AM. Below are Refresh Now, History…, Settings…, About ClaudeUsageBar and Quit ClaudeUsageBar.">

By default, the menu bar shows two values: the 5-hour limit and the weekly limit, for example `42% · 18%`, or `42 % · 18 %` in German. A value turns orange from 80 % used and red from 95 % used. In **Settings… → General**, you can choose other limits, and the percentage that is left instead of the percentage that you used.

The menu shows:

- Each limit, the percentage that you used, and the time when it resets.
- The extra usage and its cap, if extra usage is on.
- The time of the last update. If it is more than an hour ago, the menu also shows how long ago it was, for example `6:18 PM (2 hours ago)`.
- An error message, if the last update failed. The menu bar then shows a warning triangle instead of the gauge, and the values of the last good update dimmed.
- **Run claude in Terminal**, if the login of Claude Code expired.

[Rules](#rules) can show a notification or run a shortcut when a limit reaches a threshold or resets. **History…** shows the usage of the last 30 days in charts.

The app is in English and German. It uses the language, time format and number format of your Mac.

The app works with VoiceOver. The menu bar item reads each value with the name of its limit, for example “5-hour 97% used, critical”, so the colors are not the only sign of a high value. The menu reads each row as one item, and the charts in **History…** have a summary and an audio graph.

## Requirements

- macOS 14 or later, on an Intel Mac or a Mac with Apple silicon.
- [Claude Code](https://claude.com/claude-code), logged in with a Claude account. The app reads the login token that Claude Code keeps in the Keychain.
- The Xcode Command Line Tools, only if you build the app yourself. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Install

1. Download `ClaudeUsageBar.dmg` from the latest [release](https://github.com/mrcgrtz/claude-usage-bar/releases).
2. Open the file and drag `ClaudeUsageBar.app` to the `Applications` folder.
3. Open the app. The app is not notarised, thus macOS blocks it the first time. Go to **System Settings → Privacy & Security** and click **Open Anyway**.
4. When macOS asks for access to the `Claude Code-credentials` Keychain item, click **Always Allow**.

To start the app when you log in, turn on **Launch at Login** in **Settings…**.

## Build

```sh
./build.sh            # Builds build/ClaudeUsageBar.app
./build.sh --install  # Builds the app and copies it to ~/Applications
./build.sh --dmg      # Builds the app and makes build/ClaudeUsageBar.dmg
./test.sh             # Runs the tests
```

The app icon is `AppIcon.icns`. To change it, edit `scripts/make-icon.swift` and run `swift scripts/make-icon.swift` from the repository root.

The DMG window background is `DMGBackground.tiff`. To change it, edit `scripts/make-dmg-background.swift` and run `swift scripts/make-dmg-background.swift` from the repository root. The window layout is `DMGLayout.DS_Store`. If you move the icons in the picture, change their positions in `scripts/make-dmg-layout.sh` and run it on a Mac. Finder then opens the window for a short time and the script saves the new layout.

To use a custom menu bar icon, put a `claude-icon.png` file in the repository root before you build. Use a black icon on a transparent background. macOS changes its colour for light and dark menu bars.

## Use

- **Refresh Now** (⌘R) gets the usage data immediately.
- The app also gets new data 10 seconds after the Mac wakes from sleep, if **Auto Refresh** is on.
- If an update fails because the Mac is offline or the usage API is busy, the app tries again after 1 minute, then after 2, 4, 8 minutes and so on, but not later than the next auto refresh. The menu shows the time of the next try. If the API sends a time to wait, the app waits that long.
- **History…** (⌘Y) opens the usage history: a chart for each limit over the last 24 hours, 7 days or 30 days. Hold the pointer over a chart to see the value at that time. The app saves the usage at each update, only while it runs, and keeps it for 30 days in `~/Library/Application Support/ClaudeUsageBar/history.json`. The history never leaves your Mac.

  <img src="docs/history.png" width="672" alt="The Usage History window shows 7 Days. The 5-hour chart rises and falls on each workday and stays low on the weekend. The pointer is on a peak, and a tooltip says 49%, Fri 1:00 PM. The Weekly chart rises from 41% to 72%, drops to 0% after the reset on Thursday night, and rises to 27%. Both charts have gaps at night, when the Mac was off.">

- **Settings…** (⌘,) opens the settings, with the panes **General** and **Rules**.
- **Download Version …** shows when a new version is available. It opens the release on GitHub.
- **About ClaudeUsageBar** shows the version, the license, a link to the website of the developer and a link to the source code on GitHub.

<img src="docs/general.png" width="752" alt="The General pane of the settings has three groups. Startup and Updates: Launch at Login and Check for Updates Automatically, both on. Usage Data: Auto Refresh, Every 30 Minutes, and Show Time Until Reset, off. Menu Bar: Limits 5-hour and Weekly on, Weekly (single model) and Extra usage off; Show Percent Used; Colors: Color Values by Usage, on, Orange from 80% used, red from 95% used.">

The **General** pane has three groups. **Startup and Updates** has:

- **Launch at Login** starts the app when you log in. If you turned the app off in **System Settings → General → Login Items**, it opens that page, so that you can turn it on again there.
- **Check for Updates Automatically** checks GitHub once a day for a new version. The app does not install updates itself: download the new DMG and drag the app to the `Applications` folder again.

**Usage Data** has:

- **Auto Refresh** sets the update interval: off, or every 5, 10, 20, 30 or 60 minutes. The default is 30 minutes.
- **Show Time Until Reset** shows how long it is until a limit resets, for example `resets in 1 hr, 40 min`, instead of the time, for example `resets 11:30 PM`. It is off by default.

**Menu Bar** has:

- **Limits** chooses the limits in the menu bar: 5-hour, weekly, the weekly limit of a single model, and extra usage. A limit without data, for example extra usage when it is off, does not show.
- **Show** chooses between the percentage that you used and the percentage that is left.
- **Color Values by Usage** shows a value in orange from 80 % used and in red from 95 % used. The colors always use the percentage that you used, also when the menu bar shows the percentage that is left. It is on by default.

## Rules

A rule does something when the usage of a limit reaches a threshold, or when a limit resets. For example, it can show a notification when the weekly usage reaches 80 %, run a shortcut that turns on a Focus when the 5-hour usage reaches 95 %, or show a notification when the 5-hour limit resets.

<img src="docs/settings.png" width="752" alt="The Rules pane of the settings lists four rules: Weekly at 80% – Notification (active); 5-hour at 95% – Notification and Shortcut “Focus” (active); 5-hour resets – Notification (active); Extra usage at 50% – Shortcut “Log Usage” (inactive). Next to the list are the buttons Add Rule, Edit, Duplicate and Remove.">

To add a rule, open **Settings…**, choose **Rules** and click **Add Rule**. To change a rule, double-click it or select it and click **Edit**. **Duplicate** copies the selected rule, and **Remove** (or the Delete key) removes it. Turn off **Active** to keep a rule without running it.

Each rule has:

- **Limit**: the 5-hour limit, the weekly limit, the weekly limit of a single model (for example Fable) or the extra usage. For the extra usage, the percentage is the amount that you spent of your cap.
- **When**: **Usage Reaches Threshold** or **Limit Resets**. The extra usage has no reset time, so it can only use a threshold.
- **Threshold**: the percentage, from 5 % to 100 %. Only for **Usage Reaches Threshold**.
- **Show Notification**: shows a macOS notification. The first time, macOS asks if ClaudeUsageBar can send notifications.
- **Run Shortcut**: runs one of your shortcuts from the Shortcuts app.

A rule runs once when the usage reaches its threshold. It runs again only after the usage went below the threshold, for example when the limit resets. The app checks the rules each time that it gets new data, so a rule can run up to one auto refresh interval late.

A **Limit Resets** rule runs once each time that its limit resets. If **Auto Refresh** is on, the app gets new data 30 seconds after the next reset of such a rule, so the rule runs on time. The app sees a reset only when it ran before the reset, so the first reset after you add the rule or install the app can be missing.

The shortcut gets a JSON file as its input, for example:

```json
{"event": "threshold", "limit": "weekly_all", "percent": 82, "threshold": 80, "resetsAt": "2026-11-14T22:20:00Z"}
```

`event` is `threshold` or `reset`. A reset rule has no `threshold`, and `resetsAt` is the next reset. `limit` is `session` (5-hour), `weekly_all` (weekly), `weekly_scoped` (weekly, single model) or `extra` (extra usage). To use the values in the shortcut, add the **Get Dictionary from Input** action. If a shortcut or a notification fails, the menu shows the error.

## Privacy

The app has no account, no analytics and no server of its own.

- **What it reads:** the `Claude Code-credentials` item in your Keychain, with the `security` command. It uses only the access token and its expiry date. It never writes to the item and never sees your password.
- **What it sends:** the access token to `api.anthropic.com`, to get your usage. If **Check for Updates Automatically** is on, it also asks `api.github.com` once a day for the latest release, without any data about you. The [Internet Access Policy](InternetAccessPolicy.plist) lists both connections for firewalls such as Little Snitch.
- **What it saves on your Mac:** the settings and the rules in the app's preferences (`de.marcgoertz.ClaudeUsageBar`), and the usage history of the last 30 days in `~/Library/Application Support/ClaudeUsageBar/history.json`. To remove everything, quit the app, delete it, and delete that folder and `~/Library/Preferences/de.marcgoertz.ClaudeUsageBar.plist`.
- **What it runs:** the shortcuts of your rules, with the `shortcuts` command, and, when you choose **Run claude in Terminal**, a small script in the temporary folder that runs `claude`.

## Troubleshooting

| Message | Cause | Fix |
| --- | --- | --- |
| Claude Code Keychain credentials unavailable | The app cannot read the Keychain item. | Log in to Claude Code. Make sure that you allowed Keychain access. |
| Your Claude Code login expired. Run claude to renew it. | The OAuth token is not valid anymore. Claude Code renews it each time that it runs. | Choose **Run claude in Terminal** in the menu, or run `claude` yourself. The app checks the Keychain each minute and updates as soon as Claude Code saved a new token. |
| Usage API returned HTTP … | The usage API sent an error. | Try again later. For a server error (HTTP 500 to 599), the app tries again itself. |
| The usage API is busy (HTTP 429). | The app asked for data too often. | Wait. The app tries again itself. Choose a longer **Auto Refresh** interval if this happens often. |
| Usage API request failed: … | The app could not connect, for example because the Mac is offline. | Check the network connection. The app tries again itself. |
| Notifications are off for ClaudeUsageBar. … | A rule tried to show a notification, but notifications are off. | Turn on notifications for ClaudeUsageBar in **System Settings → Notifications**. |
| Shortcut “…” failed: … | A rule could not run its shortcut, for example because you deleted or renamed it. | Edit the rule and choose the shortcut again. Run the shortcut in the Shortcuts app to see its own errors. |

If the shortcut menu of a rule shows only **None**, close the rule with **Cancel** and open it again. The app loads your shortcuts when the rule opens, which can take a second.

## Release

GitHub builds the release when you push a version tag:

1. In `Info.plist`, change `CFBundleShortVersionString` to the new version and add 1 to `CFBundleVersion`. In `CHANGELOG.md`, move the **Unreleased** entries to the new version.
2. Commit the change on `main`, then tag and push it:

   ```sh
   git tag v0.4
   git push origin main v0.4
   ```

The release workflow checks that the tag matches the version in `Info.plist`, runs `./build.sh --dmg` and makes a GitHub release with the DMG. The release notes are the section of the version in `CHANGELOG.md`.

## License

ClaudeUsageBar is released under the [MIT License](LICENSE.md).
