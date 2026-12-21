# Optional Claude Code status line

Portable reads only the two limit windows from a local snapshot. This integration is experimental and requires a compatible Claude Code subscription login. See the [official status-line reference](https://code.claude.com/docs/en/statusline) and [CLI flags](https://code.claude.com/docs/en/cli-reference).

The helper receives Claude's status-line JSON on standard input, keeps the two percentages, reset timestamps and sample time, and displays the remaining percentages. It discards the rest of the payload. Keep the helper in a trusted location. Check its source in [statusline.py](../portable/statusline.py).

1. Back up your user-level `~/.claude/settings.json`. If you already have a status line, do not overwrite it without saving the previous configuration. This example replaces the status line.
2. Merge the appropriate `statusLine` entry into the existing object. Replace the example path with your actual absolute path. Keep other fields intact.
3. Start Claude Code and use it normally. The first answer may be needed before rate-limit data appears. Confirm a line like `Idle Token · 5h 85% left · 168h 75% left`.
4. Disable paid extra usage through your provider, then opt in through the Portable window. The app refuses missing windows, gateway limits and stale samples when checked. The helper does not refresh independently.
5. To disconnect, turn off Claude in Portable, restore the previous setting and restart Claude Code. Remove the snapshot if desired.

### Packaged Mac helper

```json
{
  "statusLine": {
    "type": "command",
    "command": "\"/Applications/Portable/idle-token-status\""
  }
}
```

### Windows with Python

Use the actual path to the extracted file. Check that `py -3` is available to the shell Claude Code uses.

```json
{
  "statusLine": {
    "type": "command",
    "command": "py -3 \"C:/Tools/IdleToken/statusline.py\""
  }
}
```

For a source checkout on macOS, use `python3 /absolute/path/to/portable/statusline.py`. The helper needs `providers.py` beside it. Do not add account tokens or keys to these settings for Idle Token.

The helper cannot establish which account generated the snapshot. Use one account per OS user. The app checks `claude auth status` and requests tool-free, restricted print mode. CLI flags, account policies and paid usage behavior can change. If a flag is rejected, update Claude Code. Do not disable the safeguards to force a run.
