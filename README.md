<p align="center">
  <img src="docs/icon.png" width="128" alt="AI Usage Tracker icon">
</p>

<h1 align="center">AI Usage Tracker</h1>

<p align="center">See your AI usage limits, subscription costs, and upcoming renewals from the macOS menu bar.</p>

## Install

**[Download AI Usage Tracker](https://github.com/KaanEkimoz/usage-tracker-bar/releases/latest/download/UsageTracker.dmg)** · Apple silicon and Intel · macOS 14+

Open the DMG, drag the app to Applications, and open it. Click the menu bar icon, then open **Settings** to choose your tools and enter your subscription details.

The v0.1.1 download appears as **Usage Tracker** in Applications. If you are on v0.1.0, install the current DMG once to enable in-app updates.

<p align="center">
  <img src="docs/panel.png" width="316" alt="AI Usage Tracker panel in light appearance">
  &nbsp;&nbsp;
  <img src="docs/panel-dark.png" width="316" alt="AI Usage Tracker panel in dark appearance">
</p>

<p align="center"><em>Example subscription data</em></p>

## Features

- **Usage at a glance.** See which limits are closest, when they reset, and how many credits are left.
- **One monthly total in USD.** See a rounded equivalent in your preferred currency. Enter prices in USD, TRY, EUR, GBP, CAD, AUD, CHF, or JPY. Yearly plans count at their monthly equivalent.
- **Renewal reminders.** Choose how many days in advance you want a notification.
- **Weekly quota at a glance.** Show the first tracked tool’s weekly usage above the panel. A quiet reminder can flag unused quota in the final three days when your usage is behind its weekly pace.
- **Desktop widget.** See the first enabled tool’s weekly quota above the small, medium, or large AI Subscriptions widget. Change the order in Settings.
- **Right-click shortcuts.** Open tool settings and account pages, manage Open at Login, and check for updates.
- **Signed updates.** Check for Updates downloads and installs releases in the app via [Sparkle](https://sparkle-project.org).
- **English and Turkish.** The interface follows your Mac’s language.
- **Built-in feedback.** Settings → General → Support opens a GitHub issue draft or copies basic diagnostics for you to review.

To uninstall, remove the desktop widget, turn off **Open at Login**, quit the app, and move it to the Trash.

## How it works

The app reads quotas from provider sessions, APIs, or local apps. Prices and renewal dates are entered in Settings. Any tracked tool can use manual entry.

| Tool | Usage source |
| --- | --- |
| Claude | Claude Code sign-in |
| ChatGPT / Codex | Codex CLI sign-in |
| GitHub Copilot | Monthly quota from your GitHub account |
| Gemini | Gemini app 5-hour and weekly limits via CodexBar and a signed-in browser, or Gemini CLI for eligible accounts |
| Antigravity | Local language server or a signed-in Antigravity CLI (1.5.22+) while the desktop app is closed |
| Grok | Background plan quota from a signed-in Grok Build CLI 2+, with xAI sign-in as a fallback |
| ElevenLabs | API key with `user_read` permission |
| Meshy | API key for credit balance |
| Higgsfield, Google Flow | Manual credit entry |

For the Gemini web limits, install a current [CodexBar release](https://github.com/steipete/CodexBar/releases) and enable **Use Gemini app usage** under Gemini in Settings. Sign in at [Gemini usage](https://gemini.google.com/usage). If prompted, grant CodexBar permission to use the browser's existing session. AI Usage Tracker reads the quota output from CodexBar.

Subscription details stay on your Mac. API keys and tokens added in Settings are stored in Keychain. The app and widget share a local snapshot through a macOS App Group.

Currency conversion uses the Turkish central bank’s daily rates, with an exchange-rate API as a fallback. Choose the secondary currency under **Settings → General**, where you can also override the USD-to-TRY rate.

<details>
<summary>Build from source and package a release</summary>

Requires Xcode 26+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
Scripts/build.sh release
open build/Build/Products/Release
```

For your own Apple developer team, update `DEVELOPMENT_TEAM` in [project.yml](project.yml) and the App Group identifier in [SharedStore.swift](Shared/SharedStore.swift).

For a tagged release, bump the marketing version and build number in `project.yml`, then run:

```bash
NOTARY_PROFILE=your-profile Scripts/make-dmg.sh
Scripts/make-appcast.sh <version> <release-notes.md>
```

The packaging script uses your team’s Developer ID and a saved notarization profile. The appcast script uses the `UsageTracker` Sparkle Keychain account and verifies the signed feed. Attach both DMG filenames and `appcast.xml` from `build/dmg/` to the matching GitHub release.

</details>

## Notes

- Tested on Apple silicon with macOS 27.2.1. The DMG contains both Apple silicon and Intel binaries.
- Provider integrations depend on account access and available quota data. Manual entry is available when a provider does not expose usage.

## License

[MIT](LICENSE) © 2026 Kaan Usta. Usage integrations are based in part on [CodexBar](https://github.com/steipete/CodexBar) by Peter Steinberger. Provider names and logos belong to their respective owners.
