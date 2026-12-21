# Native macOS guide

Requires Apple silicon, macOS 14 or later and a compatible Codex CLI signed in with ChatGPT. This build supports a weekly Codex window alone or alongside a five-hour limit. It requires a verified zero purchased credit balance.

## Use

1. Open Idle Token. Check the weekly allowance and reset time.
2. Use New task to provide a self-contained brief. Save a priority, time limit and optional weekly repeat.
3. Review Schedule and enable automation when ready. Adaptive scheduling defaults to on. It starts with a 48-hour window, 15 idle minutes, four attempts and a 10% reserve. The window and wait adapt. A successful weekly task returns to the queue on rollover.
4. Keep the Mac awake and the app running. Closing the window leaves the menu bar active. Pause to stop a run. Open History to review drafts or queue interrupted tasks again.

## Limits and data

In manual mode the forecast uses the greater of a steady weekly rate and observed recent consumption after two hours of history. The percentage available is an estimate. Time limits do not guarantee a fixed cost. Checks are periodic, and a run can exceed the reserve. Results depend on the installed CLI and account. Use one account per Mac user and pause before switching accounts. The app sends each scheduled prompt to Codex for drafting. It requests read-only execution with shell, web search, apps, hooks and computer use disabled. Use non-sensitive briefs.

Settings, allowance samples, prompts and results are stored in plain JSON in ~/Library/Application Support/Idle Token/plan.json. The enabled setting persists across launches. This build is ad hoc signed and has no Apple notarization.

## Analytics

Daily totals come from Codex account/usage/read when available and refresh hourly. Seven-day groups end on the last date supplied. These are separate from weekly allowance reset windows. Prices and models vary, so a remaining percentage cannot be converted to exact wasted tokens.

Idle Token uses elapsed time since local input, without recording typed text, screenshots or browsing. The timer samples approximately every ten seconds. Gaps over 30 seconds are excluded. Results describe observed time only. Keep the app open to collect data. The app keeps up to 12 completed cycles and estimates unused allowance only from readings within 30 minutes of reset.

Advice uses the last two to four qualifying cycles with at least 12 hours of observation each. It tests idle windows against the longest pending duration, a cooldown, current reserve and run cap. It prefers a short window and a longer wait when enough slots exist. Slots estimate available time, not guaranteed throughput. In manual mode, Apply timing changes the window and idle threshold only.

## Adaptive timing in version 0.3

Schedule → Adaptive scheduling uses your manual timing as a starting point. Turn it off to restore the fixed window and idle wait. Automation must be enabled separately for execution. The reserve, priority, task time limit and cap still apply.

The local model groups observed allowance changes by hour and weekday over eight weeks. Daily token totals inform weekday weighting only. A rounded allowance change is spread across its sampling interval. Gaps over 20 minutes are unclassified. Usage during a task and shortly afterward is counted separately because other activity can overlap. Other Codex schedules and devices can contribute to any reading. Idle time reflects local input only.

With 24 hours of usable samples, the scheduler can expand the window to 72 or 120 hours if projected spare allowance covers the pending work. Busy hours increase the wait, quiet hours shorten it. Two qualifying weekly cycles enable the historical timing comparison above. The last six hours can shorten the wait even with limited history. Near reset the cooldown can drop from ten to three minutes. A task still needs room for its time limit plus a five-minute buffer. The app uses recent changes during similar runs to refine cost estimates. No synthetic work is created to exhaust a balance.

## Plus dual limits in version 0.4

Idle Token uses the durations reported by Codex. It accepts a 300-minute and a 10,080-minute window in either order. A Plus account must report both. Missing, expired or unsupported limits block dispatch. A previously detected five-hour limit cannot silently disappear. Use a separate macOS user for a different subscription.

In adaptive mode, a five-hour window opens an extra opportunity in its final 60 minutes. Under Schedule you can change this to 15–180 minutes, turn it off, and change the 15% short reserve. The manual schedule defaults to weekly timing unless you explicitly enable short opportunities. Every run needs enough remaining time before both resets for its full time limit plus five minutes. Both independent forecasts, reserves and task cost estimates must fit. No balances are added together.

The five-hour prediction starts at a uniform 20 points per hour, then adapts to observations by hour and weekday. Job cost starts at five points or one point per minute of configured run time, whichever is greater. Cost measurements can include concurrent account activity. The worker checks refreshed limits approximately once a minute and can overrun the forecast between checks. Analytics shows recent five-hour windows using the last reading within ten minutes of reset. Only weekly rollover resets attempts or requeues successful recurring tasks. No automatic extra paid credits are requested.

## Updating

This is a local Apple silicon build. Quit Idle Token before replacing the app bundle. Open the new copy using the same macOS user to keep your plan. For Windows, see the portable edition in the main README.

## Codex boosts

Review boost opens an editable copy of a local schedule brief. Saving opts that task into a separate drafting pass, initially weekly. Edit priority and duration before saving. Original Codex runs remain independent. The local reader supports compatible single-line string fields in ~/.codex/automations/*/automation.toml. It skips unrecognized files. Paused, missing and changed briefs block dispatch until reviewed. Unlink and review again to refresh a changed brief. Boosts cannot access the original thread, extend an active turn or perform external actions. They share the queue and reserve with ordinary tasks.

First launch copies the legacy CreditPilot plan if no Idle Token plan exists. Do not run both versions. No browser extension is required. The domain is branding only.

## Build

Quit Idle Token before rebuilding. From this folder run `bash build.sh` with Apple Command Line Tools installed. The script produces ../dist/Idle Token.app and runs offline scheduler tests. The CLI integration is experimental. Verify against your CLI version before unattended use.
