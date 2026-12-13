"""Terminal UI. All the "pretty" lives here, on top of rich.

The public entry point is :func:`render`, which turns a :class:`Snapshot` into a
single rich renderable suitable for ``rich.live.Live``.
"""

from __future__ import annotations

import socket
from dataclasses import dataclass

from rich import box
from rich.console import Group, RenderableType
from rich.panel import Panel
from rich.table import Table
from rich.text import Text

from .monitor import Snapshot
from .utils import bar, human_bytes, human_rate, sparkline

# ── configuration ─────────────────────────────────────────────────────────────


@dataclass
class UIConfig:
    """Tunable knobs for the dashboard look & feel."""

    unit: str = "bytes"          # "bytes" or "bits"
    bar_width: int = 32
    title: str = "Network Monitor"
    top_n: int = 6              # how many interfaces to list in the table
    history_width: int = 40     # sparkline width
    show_total: bool = True


def _fmt_uptime(seconds: float) -> str:
    seconds = int(seconds)
    h, rem = divmod(seconds, 3600)
    m, s = divmod(rem, 60)
    return f"{h:02d}:{m:02d}:{s:02d}"


def _direction_panel(
    title: str,
    icon: str,
    color: str,
    rate: float,
    peak: float,
    total: float,
    history,
    cfg: UIConfig,
) -> Panel:
    # Fraction of the bar: rate relative to the running peak (avoids jumpy
    # rescaling while still showing how close to peak we are right now).
    denom = max(peak, rate, 1.0)
    frac = rate / denom if denom else 0.0

    rate_text = Text.assemble(
        (human_rate(rate, cfg.unit), f"bold {color}"),
        ("   peak " + human_rate(peak, cfg.unit), "dim"),
    )
    total_text = Text(
        f"total {human_bytes(total, cfg.unit)}" + ("   " if cfg.show_total else ""),
        style="dim",
    )
    spark = Text(sparkline(history, width=cfg.history_width), style=color)
    meter = Text(bar(frac, cfg.bar_width), style=color)

    body = Group(
        Text.assemble((icon + " ", f"bold {color}")),
        rate_text,
        meter,
        spark,
        total_text,
    )
    return Panel(
        body,
        title=Text.assemble((title, f"bold {color}")),
        border_style=color,
        box=box.ROUNDED,
        padding=(0, 1),
    )


def render(snap: Snapshot, cfg: UIConfig, interfaces: list[str] | None) -> RenderableType:
    """Render a full dashboard for one snapshot."""
    iface_label = ", ".join(interfaces) if interfaces else "all active"

    # ── header ──
    header = Table.grid(padding=(0, 1), expand=True)
    header.add_column(ratio=1, justify="left")
    header.add_column(ratio=1, justify="right")
    header.add_row(
        Text.assemble(
            ("● ", "green"),
            (cfg.title, "bold"),
            ("   host ", "dim"),
            (socket.gethostname(), "cyan"),
        ),
        Text.assemble(
            ("ifaces ", "dim"),
            (iface_label, "bold white"),
        ),
    )
    sub = Table.grid(padding=(0, 1))
    sub.add_column(ratio=1, justify="left")
    sub.add_column(ratio=1, justify="right")
    sub.add_row(
        Text.assemble(
            ("uptime ", "dim"),
            (_fmt_uptime(snap.uptime), "white"),
        ),
        Text.assemble(
            (f"{snap.sample_count} samples", "dim"),
        ),
    )
    header_panel = Panel(Group(header, sub), border_style="bright_magenta", box=box.ROUNDED)

    # ── direction panels ──
    rx = _direction_panel(
        "Download", "⬇", "cyan", snap.rx_rate, snap.rx_peak, snap.rx_total, snap.rx_history, cfg
    )
    tx = _direction_panel(
        "Upload", "⬆", "green", snap.tx_rate, snap.tx_peak, snap.tx_total, snap.tx_history, cfg
    )
    directions = Table.grid(expand=True, padding=(0, 1))
    directions.add_column(ratio=1)
    directions.add_column(ratio=1)
    directions.add_row(rx, tx)

    # ── per-interface table ──
    iface_table = Table(
        title="Interfaces",
        box=box.SIMPLE,
        expand=True,
        title_justify="left",
        show_edge=False,
    )
    iface_table.add_column("Interface", style="bold", no_wrap=True, ratio=1)
    iface_table.add_column("Download", justify="right", style="cyan", ratio=1)
    iface_table.add_column("Upload", justify="right", style="green", ratio=1)
    iface_table.add_column("Activity", justify="left", ratio=2)
    iface_table.add_column("Rx total", justify="right", style="dim", ratio=1)
    iface_table.add_column("Tx total", justify="right", style="dim", ratio=1)

    listed = snap.ifaces[: cfg.top_n]
    max_rate = max((st.total_rate for st in listed), default=1.0) or 1.0
    for st in listed:
        # Activity meter for this interface, scaled to the busiest one on screen.
        meter = Text(bar(st.total_rate / max_rate, 16), style="magenta")
        iface_table.add_row(
            st.name,
            human_rate(st.rx_rate, cfg.unit),
            human_rate(st.tx_rate, cfg.unit),
            meter,
            human_bytes(st.rx_total, cfg.unit),
            human_bytes(st.tx_total, cfg.unit),
        )
    if not snap.ifaces:
        iface_table.add_row(Text("no interfaces", style="dim"), "", "", Text("", "dim"), "", "")

    return Group(header_panel, directions, iface_table)
