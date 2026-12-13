# netstatus

A pretty, real-time **network speed monitor** for the terminal. It shows your
host's live **download / upload** throughput with animated meters and sparklines,
plus a per-interface breakdown — all rendered with [`rich`](https://github.com/Textualize/rich).

```
╭──────────────────────────────────────────────────────────────────────────────╮
│ ● Network Monitor   host greenedeMacBook-Pro-2.local   ifaces en0            │
│ uptime 00:01:23   83 samples                                                │
╰──────────────────────────────────────────────────────────────────────────────╯
╭────────────── Download ──────────────╮ ╭────────────── Upload ───────────────╮
│ ⬇                                    │ ║ ⬆                                    │
│ 19.0 MB/s   peak 45.2 MB/s           │ ║  1.9 MB/s   peak  8.9 MB/s          │
│ ████████████████████████             │ ║ ██████░░░░░░░░░░░░░░░░░░░░░░░░░░   │
│ ▁▂▄▆█▇▅▃▂▁▂▄█▇▅▃                     │ ║ ▁▁▂▁▃▂▁▁▂▃▁▂▃                      │
│ total 1.1 GB                         │ ║ total 340 MB                         │
╰──────────────────────────────────────────╯ ╰──────────────────────────────────╯
Interfaces
 Interface  Download     Upload    Activity           Rx total    Tx total
 en0        19.0 MB/s   1.9 MB/s   ████████████████   1.1 GB      340 MB
 utun4       0.3 MB/s   0.1 MB/s   ▁░░░░░░░░░░░░░░░   12.4 MB     8.1 MB
```

## Install

```bash
# dependencies
pip install -r requirements.txt      # psutil, rich, click

# (optional) install the `netstatus` command on your PATH
pip install .
```

No install? Just run it from the repo:

```bash
python -m netstatus
# or the convenience launcher:
./netstatus.sh
```

## Usage

| Command | What it does |
| --- | --- |
| `netstatus` | Live dashboard (default). `Ctrl-C` to quit. |
| `netstatus list` | One-shot table of all interfaces + current throughput. |
| `netstatus once` | Print a single snapshot (dashboard or `--json`). |
| `netstatus version` | Print version. |

Common options (work for the dashboard and for `list` / `once`):

| Option | Meaning | Default |
| --- | --- | --- |
| `-i, --interface NAME` | Interface(s) to watch; repeatable & comma-separated. | auto-detect |
| `-u, --unit {bytes,bits}` | Display units. | `bytes` |
| `-t, --top N` | How many interfaces to list. | `6` |
| `--history N` | Sparkline / peak window (samples). | `60` |
| `--bar-width N` | Width of the rate meters. | `32` |
| `--title TEXT` | Dashboard title. | `Network Monitor` |
| `-q, --quiet` | Hide the per-interface table. | off |
| `--interval SEC` | Refresh interval (dashboard only). | `1.0` |

### Examples

```bash
# Watch a specific interface, refresh 2×/s
netstatus -i en0 --interval 0.5

# Watch several interfaces at once
netstatus -i en0,en1,utun4

# Show bits instead of bytes
netstatus -u bits

# One-shot JSON snapshot (great for scripts / dashboards)
netstatus once --json

# Quick one-time read of every interface
netstatus list
```

## How it works

* **Data**: `psutil.net_io_counters(pernic=True)` gives cumulative byte counters
  per interface since boot. A rate is simply `Δbytes / Δt`; the tool keeps a small
  rolling window for the sparkline and tracks running peaks.
* **UI**: everything pretty is [`rich`](https://github.com/Textualize/rich)
  (`Live`, `Panel`, `Table`, `Text`) — no manual terminal drawing.
* **CLI**: [`click`](https://click.palletsprojects.com/) for friendly, auto-documented
  commands and options.

This deliberately leans on mature third-party libraries rather than reinventing
counters, formatting, or TUI rendering.

## Layout

```
netstatus/
├── netstatus/
│   ├── __init__.py      version metadata
│   ├── __main__.py      `python -m netstatus` entry point
│   ├── cli.py           click CLI (list / once / version / dashboard)
│   ├── monitor.py       sampling + rate math (NetworkMonitor, Snapshot)
│   ├── ui.py            rich dashboard rendering
│   └── utils.py         byte formatting, sparkline, interface detection
├── requirements.txt
├── pyproject.toml       installable package + `netstatus` console script
└── netstatus.sh         no-install launcher
```

## Notes

* No superuser required — `psutil` reads interface counters without root.
* Auto-detection picks interfaces that currently hold a routable IPv4 address
  (on macOS this is usually `en0`); pass `-i` to override.
* Rates are computed from the actual elapsed wall time between samples, so a
  slow refresh still reports an accurate average.

## License

MIT
