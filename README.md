<p align="center">
  <img src="Assets/Limitum.svg" width="112" height="112" alt="Limitum app icon">
</p>

<h1 align="center">Limitum</h1>

<p align="center">
  <img width="496" height="30" alt="Screenshot 2026-12-04 at 21 32 57" src="https://github.com/user-attachments/assets/ab979c10-26cd-4c66-bef7-89949fb06988" />
</p>

<p align="center">
  Remaining Claude and Codex quota in your macOS menu bar.
</p>

Limitum is a small, native macOS app for checking how much of your Claude and Codex
subscription allowance is left. It shows two text labels in the menu bar, such as
`Claude 72% · Codex 48%`. Click the readout to see each available quota window
and its reset time.

## Provider support

Limitum tracks subscription quotas reported by each provider. Individual model
caps and API billing are outside the current scope.

| Provider or client | Support | What you can see |
| --- | --- | --- |
| Anthropic Claude Code | Supported | Five-hour and weekly subscription quotas and reset times through the signed-in CLI, plus a local status-line fallback. |
| Anthropic Claude Desktop | Experimental | Five-hour and weekly percentages from the desktop app’s local usage history, when available. The history does not include reset times. |
| OpenAI Codex | Supported | Subscription quota windows and reset times reported by the signed-in Codex CLI. |
| Google Gemini and Antigravity | Unsupported | — |
| GitHub Copilot | Unsupported | — |

## Build from source

Limitum runs on macOS 15 or later. Building the app bundle requires Xcode 26.6 or
later with its command-line tools selected. The app uses AppKit and has no
third-party package dependencies.

```sh
git clone https://github.com/AwaitLukas/limitum.git
cd limitum
./Scripts/build-app.sh
open dist/Limitum.app
```

The script builds an ad-hoc-signed app in `dist/Limitum.app`. Build and run it from
the same folder on future updates so any Claude Code configuration stays valid.

## Connect your providers

### Codex

Install the [Codex CLI](https://developers.openai.com/codex/cli) and run
`codex login` to sign in with your ChatGPT account. Limitum reads quota through
the local [Codex App Server](https://learn.chatgpt.com/docs/app-server#auth-endpoints).
It looks for `codex` on its launch path and in common install locations, including
`~/.local/bin`, `~/.cargo/bin`, `/opt/homebrew/bin`, and `/usr/local/bin`.

### Claude Code

Sign in to a Claude subscription in the [Claude Code CLI](https://code.claude.com/docs/en/overview).
Limitum asks your local CLI for usage through its experimental structured usage
request. The request checks plan limits without sending a model prompt.

If your CLI version cannot return a live reading, you can use a status-line
snapshot as a fallback. Add the following property to your existing
`~/.claude/settings.json` with the absolute path to your built app, preserving
the rest of your settings.

```json
{
  "statusLine": {
    "type": "command",
    "command": "\"/absolute/path/to/limitum/dist/Limitum.app/Contents/MacOS/Limitum\" --capture-claude"
  }
}
```

If you already use a custom status line, pass a copy of its JSON input to the
Limitum command from your existing script and continue printing your usual
status line. Claude Code’s [status-line documentation](https://code.claude.com/docs/en/statusline)
describes the JSON input and when it updates.

Use Claude Code normally. For supported plans, Anthropic provides the quota
fields after the first model response in a session. Limitum stores only the
quota values, reset times, source, and time captured.

### Claude Desktop

Open **Settings → Usage** in Claude Desktop. If the installed version writes
compatible local plan history, Limitum can show its latest percentages. This is
an experimental fallback because the file format and update timing are
undocumented. Use the same subscription account in Claude Code and Desktop if
you use both. Limitum displays reset times when the reading includes them.

## Refresh and updates

- While awake, Limitum checks every two minutes on external power and every five
  minutes on battery. It also checks at launch, when the Mac wakes, and when you
  choose **Refresh Now**. Opening the menu shows cached readings immediately and
  triggers a check if the last attempt was at least 30 seconds ago. For Claude
  snapshot fallbacks, freshness depends on when Claude writes its local data.
- Providers without a configured subscription or local quota reading stay
  hidden in both the menu bar and its dropdown. With neither provider configured,
  Limitum stays in the background and the menu bar item appears when a provider becomes available.
- The first available window is shown in the menu bar. A weekly-only reading
  carries a `wk` suffix. An expired or unavailable reading appears as `—`.
  Desktop readings without a reset time are shown for up to 30 minutes.
- When any limit is used up, the menu bar shows when it resets instead of `0%`:
  a countdown such as `↻ 2h 14m` within a day, otherwise the weekday and time.
  If several limits are used up, it shows the latest reset. Desktop readings
  without a reset time show `0%`.
- To update, quit Limitum, run `git pull --ff-only`, rebuild with
  `./Scripts/build-app.sh`, and reopen the app.

## Development

Run the tests with `swift test`. The test suite uses local fixtures and stub
Claude Code and Codex CLI processes. To check the providers available on your Mac, run
`dist/Limitum.app/Contents/MacOS/Limitum --check`.

The [README icon](Assets/Limitum.svg) is SVG. The app’s
[Icon Composer document](Assets/Limitum.icon) uses matching SVG layers and
compiles into the macOS app icon during packaging.

## Privacy and license

Limitum runs locally. It has no backend or telemetry. Claude data comes from the
official CLI, its status-line output, or local Desktop history. Provider
authentication stays with the official clients. Limitum never reads browser cookies, provider credential
files, or conversation transcripts.

Limitum is an independent project released under the [MIT License](LICENSE).
