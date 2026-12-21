# Idle Token

**Make every AI subscription count.**

Idle Token turns a queue of writing briefs into drafts while your computer is idle. It checks the allowance your AI tools report, keeps a reserve, and waits if a task is unlikely to fit before reset. Review each draft locally before you use it.

[**Download for Mac**](https://github.com/RaviPandey33/idle-token/releases/latest/download/IdleToken-macOS-arm64.zip) · [**Portable Mac**](https://github.com/RaviPandey33/idle-token/releases/latest/download/IdleToken-Portable-macOS-arm64.zip) · [**Windows with Python**](https://github.com/RaviPandey33/idle-token/releases/latest/download/IdleToken-Windows-Python.zip) · [All releases and checksums](https://github.com/RaviPandey33/idle-token/releases/latest)

![Idle Token showing two allowance windows and three sample briefs](docs/dashboard.png)

*Native Mac dashboard with simulated data. This independent beta is MIT-licensed. Your AI provider’s subscription, limits, terms and charges still apply.*

## Which download should I choose?

| | Native Mac | Portable desktop |
|---|---|---|
| System | Apple silicon, macOS 14+ | Apple silicon Mac or Windows with Python and Tk |
| Providers | Codex | Codex and optional Claude Code |
| Timing | Adaptive or manual, adjustable reserves and run caps | Fixed idle threshold, configurable reserve |
| Work | Weekly repeats, priorities, optional Codex schedule follow-ups | Priorities, two-provider routing, parallel drafts, second-provider review |
| Analytics | Hourly heatmap, token totals, reset history | Current limits and reset times |
| When closed | Menu bar keeps running | Stops workers and exits |

Pick **one edition**. They use separate queues and cannot coordinate spending with each other. Both start paused on a fresh install. Neither needs a browser extension, an Idle Token account or a fork of this repository.

## Install

1. Download and extract the complete ZIP for your platform. The GitHub source archives are for developers.
2. **Native Mac:** move `Idle Token.app` to Applications. **Portable Mac:** keep the extracted Portable folder together and open `IdleToken.app`. The adjacent status helper is optional.
3. **Windows:** install [Python 3.13 with Tcl/Tk](https://www.python.org/downloads/windows/) and the Python launcher. Extract the Windows ZIP, then double-click `Start.cmd`. Alternatively, run `py -3 desktop.py` inside the extracted folder. This is a Python distribution, with no standalone Windows executable.
4. Install at least one compatible provider CLI as described below. You can check the app first with automation off.

The Mac packages use ad hoc signatures and lack Apple notarization. macOS may block a downloaded copy. Verify the download or build from reviewed source. Keep system security protections enabled. Compare `shasum -a 256 filename.zip` on Mac or `Get-FileHash filename.zip -Algorithm SHA256` in PowerShell with the matching release's `SHA256SUMS.txt`.

### Connect Codex

Install the [official Codex CLI](https://developers.openai.com/codex/cli/) and sign in with ChatGPT using `codex login`. Check `codex login status`. Open Idle Token and refresh. Your provider handles login. A browser-only session is insufficient.

The native app checks the bundled ChatGPT and Codex applications, `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin`. Portable also checks PATH. On Windows it needs a real `codex.exe`, not just an npm command wrapper.

Both editions use Codex app-server over local standard input and output. They require a verified zero purchased-credit balance and recognized limits. They handle a weekly window or paired five-hour and weekly windows. A Plus snapshot missing either window blocks dispatch. The weekly budget and the five-hour budget overlap. Both must fit.

### Connect Claude Code in Portable

Experimental. Use a current [Claude Code installation](https://code.claude.com/docs/en/overview) with your own subscription. Check that `claude auth status` reports `claude.ai`. Disable paid extra usage in Claude first. Idle Token cannot verify that setting. Avoid API-key or gateway configurations.

1. Follow [the status-line setup guide](docs/claude.md). Claude reports window readings to the local helper only when its status line updates.
2. Start an interactive Claude Code session and wait for both usage windows to appear after a response.
3. In Portable, enable **Allow Claude this session** and refresh. The switch resets on restart. If the last reading is five minutes old when polled, the app waits. A closed or inactive Claude Code session may therefore prevent unattended Claude work.
4. Choose a provider for each brief. **Either provider** permits the eligible provider with the earliest reset to take it. **Codex → Claude** and **Claude → Codex** share the original brief and first draft with the second provider for a separate revision. The app asks before enabling cross-provider sharing for a task.

## First run

Try this brief with no sensitive information.

> Write five interview questions for a teacher trying a new attendance tool. Include a follow-up question for each and flag assumptions.

1. Choose **New task** on native Mac or enter the brief directly in Portable. Set priority and save.
2. Review your provider, reserve and reset times. Enable automation only when you want the queue to run.
3. Keep the computer awake and connected. The app waits for inactivity, available capacity and a suitable reset window. An empty queue never generates work.
4. Return to **History** on native Mac or select **View result** in Portable. Input activity can stop a run. Check partial results before manually requeuing anything.

These workers request text drafts from self-contained prompts. They do not browse for leads, send messages, repair repositories or resume the hidden state of an existing AI conversation. Native **Codex boosts** produce separate follow-up drafts for selected local schedules. They leave the original schedule intact.

## How the scheduler decides

**Native Mac** starts with 15 idle minutes, a 10% weekly reserve, four attempts per week and a 48-hour weekly window. Paired-limit accounts also have a 15% short reserve and an optional final-hour opportunity. The scheduler adjusts timing as observations accumulate. It checks each reset separately. [Read the full scheduling and analytics guide](IdleTokenSource/README.md).

**Portable** checks about once a minute. It waits for 15 minutes of local inactivity and a reset within 48 hours weekly or one hour for the five-hour limit. It estimates future demand from the remaining fraction of each window, protects the selected reserve and requires at least five additional percentage points plus ten minutes of runway. It allows one draft per provider at once, five minutes per attempt, a ten-minute cooldown per provider and four starts across both providers per rolling seven days. Each revision counts as another start. Closing the app stops active attempts. A failed attempt pauses automation.

Reserves are estimates. Usage readings can be delayed, and another device may consume capacity between checks. A task can exceed its forecast. There is no guarantee of zero extra cost, full allowance use or a specific number of tokens.

## Privacy and storage

| Edition | Local files |
|---|---|
| Native | `~/Library/Application Support/Idle Token/plan.json` |
| Portable | `~/.idle-token/tasks.json`, `claude-limits.json` and a process lock |

Prompts, results and usage information are local plaintext. Protect them as you would your documents. The selected CLI sends briefs to its provider. Provider settings, policies, logs and data handling still apply. Idle Token has no central server. It measures time since local input without capturing keystrokes or screenshots. Native scans compatible local schedule files under `~/.codex/automations`. Use one subscription per provider per OS user. Quit before changing accounts.

To update, quit the app, download the next release, verify its checksum and replace the old app or folder. The Mac menu and Portable **Updates** button open GitHub Releases. Updates are manual. To uninstall, quit, remove the app and undo any optional Claude status-line configuration. Back up any drafts you need before deleting local data.

## Build and test

| Component | Stack |
|---|---|
| Native UI and scheduler | Swift, SwiftUI, AppKit, Foundation, CoreGraphics |
| Portable UI and queue | Python 3, Tkinter/ttk, threads, subprocess, ctypes |
| Provider adapters | Codex JSON-RPC and noninteractive CLI, Claude Code CLI and status-line JSON |
| Distribution | Swift compiler, ad hoc codesign, PyInstaller for portable Mac, ZIP and SHA-256 |

Clone the repository only if building or contributing.

```sh
git clone https://github.com/RaviPandey33/idle-token.git
cd idle-token
```

On Apple silicon with recent Xcode Command Line Tools, build and run the native offline tests.

```sh
bash IdleTokenSource/build.sh
open "dist/Idle Token.app"
```

Portable uses the standard library with Tk. Python 3.13 or 3.14 is recommended. On Windows substitute `py -3` for `python3`.

```sh
python3 -m tkinter
python3 -m unittest discover -s portable -v
python3 portable/desktop.py
```

See [packaging](docs/releasing.md), [contributing](CONTRIBUTING.md), [security](SECURITY.md) and the [MIT license](LICENSE).

## Troubleshooting

| Symptom | Check |
|---|---|
| No allowance | Confirm CLI sign-in and supported limits. A positive credit balance blocks Codex. |
| Waiting for tasks or idle time | Check that a brief is queued, the machine is awake and automation is on. |
| Plenty left, nothing runs | Check the other window, time before reset, forecast, reserve, cooldown and attempt cap. |
| Claude unavailable | Confirm both status-line readings are recent and the CLI accepts the required flags. |
| Draft fails | Update the official CLI and check login. Older versions may reject restricted execution flags. |
| Missing Windows command | Check `where.exe codex.exe` or `where.exe claude.exe`. Restart after updating PATH. |

**Validation scope:** Native Mac usage monitoring has been checked against a weekly Codex account. Dual limits, automatic dispatch, routing and review use test data. The portable Mac app was smoke-tested with an isolated local profile. Live Claude execution and Windows runtime behavior still need independent validation.
