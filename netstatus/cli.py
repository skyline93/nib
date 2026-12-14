"""Command-line interface.

Commands
--------
netstatus              live dashboard (default)
netstatus list         list network interfaces
netstatus once         print a single snapshot (text or JSON)
netstatus version      print version

Run ``netstatus --help`` for options.
"""

from __future__ import annotations

import json
import time

import click

from . import __version__
from .monitor import NetworkMonitor
from .ui import UIConfig, render
from .utils import active_ipv4_interfaces

CONTEXT = {"help_option_names": ["-h", "--help"]}


def _split_interfaces(raw: list[str]) -> list[str]:
    """Flatten ``-i a,b -i c`` style input into a flat list of names."""
    out: list[str] = []
    for chunk in raw:
        out.extend(part.strip() for part in chunk.split(",") if part.strip())
    return out


# ── shared option helpers ─────────────────────────────────────────────────────


def _common_options(f):
    f = click.option(
        "-i",
        "--interface",
        "interfaces",
        multiple=True,
        help="Interface(s) to watch (repeatable, comma-separated). "
        "Default: auto-detect active interfaces.",
    )(f)
    f = click.option(
        "-u",
        "--unit",
        type=click.Choice(["bytes", "bits"], case_sensitive=False),
        default="bytes",
        help="Display units: bytes (default) or bits.",
    )(f)
    f = click.option(
        "-t",
        "--top",
        type=int,
        default=6,
        show_default=True,
        help="Number of interfaces to list in the table.",
    )(f)
    f = click.option(
        "--history",
        type=int,
        default=60,
        show_default=True,
        help="Number of samples kept for the sparkline / peak tracking.",
    )(f)
    f = click.option(
        "--bar-width",
        type=int,
        default=32,
        show_default=True,
        help="Width of the rate meters.",
    )(f)
    f = click.option(
        "--title",
        default="Network Monitor",
        show_default=True,
        help="Dashboard title.",
    )(f)
    f = click.option(
        "-q",
        "--quiet",
        is_flag=True,
        help="Hide the per-interface table.",
    )(f)
    return f


def _warn_unknown(monitor: NetworkMonitor, console) -> None:
    requested = monitor.interfaces
    if not requested:
        return
    found = {st.name for st in monitor.sample().ifaces}
    missing = [n for n in requested if n not in found]
    if missing:
        console.print(
            f"[yellow]warning:[/yellow] unknown interface(s): {', '.join(missing)} "
            f"(available: {', '.join(_available()) or 'none'})"
        )


def _available() -> list[str]:
    """A short, human-friendly list of interfaces worth naming in warnings."""
    try:
        import psutil

        per = psutil.net_io_counters(pernic=True)
        up = {name for name, s in psutil.net_if_stats().items() if s.isup}
        active = set(active_ipv4_interfaces())
        seen, out = set(), []
        for name in per:
            if name.startswith("lo"):
                continue
            st = per[name]
            if name in up or name in active or (st.bytes_recv + st.bytes_sent) > 0:
                if name not in seen:
                    seen.add(name)
                    out.append(name)
        return out or [n for n in per if not n.startswith("lo")]
    except Exception:
        return []


# ── CLI ────────────────────────────────────────────────────────────────────────


@click.group(context_settings=CONTEXT, invoke_without_command=True)
@_common_options
@click.option(
    "--interval",
    type=float,
    default=1.0,
    show_default=True,
    help="Refresh interval in seconds for the live dashboard.",
)
@click.pass_context
def main(ctx: click.Context, **params) -> None:
    """netstatus — a pretty, real-time network speed monitor.

    With no subcommand, launches the live dashboard. See the subcommands
    (``list``, ``once``) for one-shot output.
    """
    ctx.ensure_object(dict)
    ctx.obj["unit"] = "bytes"
    ctx.obj["top"] = 6
    ctx.obj["history"] = 60
    ctx.obj["bar_width"] = 32
    ctx.obj["title"] = "Network Monitor"
    ctx.obj["quiet"] = False

    if ctx.invoked_subcommand is not None:
        return  # a subcommand will handle everything
    # No subcommand → run the default live dashboard with the root-level options.
    _run_dashboard(ctx, ctx.params, run_forever=True)


@main.command(name="list")
@_common_options
@click.pass_context
def list_ifaces(ctx: click.Context, **params) -> None:
    """List network interfaces and their current throughput."""
    from rich import get_console

    console = get_console()
    ctx.obj.update(_collect_obj(params))
    monitor = NetworkMonitor(interfaces=_split_list(params) or None, history=ctx.obj["history"])
    snap = monitor.sample()
    time.sleep(0.5)
    snap = monitor.sample()  # second sample gives a real rate

    from rich.table import Table

    table = Table(title="Network Interfaces", expand=True, show_lines=False)
    table.add_column("Interface", style="bold")
    table.add_column("Status", justify="left")
    table.add_column("Download", justify="right", style="cyan")
    table.add_column("Upload", justify="right", style="green")
    table.add_column("Rx total", justify="right", style="dim")
    table.add_column("Tx total", justify="right", style="dim")

    import psutil

    statuses = psutil.net_if_stats()
    for st in snap.ifaces:
        info = statuses.get(st.name)
        up = "up" if info and info.isup else "down"
        table.add_row(
            st.name,
            Text_style(up, "green" if up == "up" else "red"),
            _rate(st.rx_rate, ctx.obj["unit"]),
            _rate(st.tx_rate, ctx.obj["unit"]),
            _bytes(st.rx_total, ctx.obj["unit"]),
            _bytes(st.tx_total, ctx.obj["unit"]),
        )
    console.print(table)


@main.command(name="once")
@_common_options
@click.option("-n", "--samples", type=int, default=1, help="Take N samples (rate needs 2).")
@click.option("--interval", type=float, default=0.5, help="Seconds between samples.")
@click.option("--json", "as_json", is_flag=True, help="Output JSON instead of the dashboard.")
@click.pass_context
def once(ctx: click.Context, samples: int, interval: float, as_json: bool, **params) -> None:
    """Print a single snapshot (or N samples for an accurate rate)."""
    from rich import get_console

    console = get_console()
    ctx.obj.update(_collect_obj(params))
    interfaces = _split_list(params)
    monitor = NetworkMonitor(interfaces=interfaces or None, history=ctx.obj["history"])

    snaps = []
    for i in range(max(1, samples)):
        snaps.append(monitor.sample())
        if i < len(snaps) - 1:
            time.sleep(interval)
    snap = snaps[-1]

    _warn_unknown(monitor, console)

    if as_json:
        click.echo(json.dumps(_to_json(snap), indent=2))
        return

    cfg = UIConfig(
        unit=ctx.obj["unit"],
        top_n=0 if ctx.obj["quiet"] else ctx.obj["top"],
        bar_width=ctx.obj["bar_width"],
        title=ctx.obj["title"],
    )
    console.print(render(snap, cfg, monitor.interfaces))


@main.command(name="version")
@click.pass_context
def version(ctx: click.Context) -> None:
    """Print the version and exit."""
    click.echo(f"netstatus {__version__}")


# ── dashboard loop ─────────────────────────────────────────────────────────────


def _run_dashboard(ctx, params, run_forever: bool) -> None:
    from rich import get_console
    from rich.live import Live

    console = get_console()
    ctx.obj.update(_collect_obj(params))
    interfaces = _split_list(params)

    interval = ctx.obj.get("interval", 1.0)
    monitor = NetworkMonitor(interfaces=interfaces or None, history=ctx.obj["history"])
    cfg = UIConfig(
        unit=ctx.obj["unit"],
        top_n=0 if ctx.obj["quiet"] else ctx.obj["top"],
        bar_width=ctx.obj["bar_width"],
        title=ctx.obj["title"],
    )
    monitor.sample()  # prime the baseline
    _warn_unknown(monitor, console)

    console.print(
        f"[dim]Monitoring {interfaces or 'auto-detect'} · "
        f"Ctrl-C to quit · {interval:g}s refresh[/dim]"
    )

    snap = monitor.sample()
    try:
        with Live(
            render(snap, cfg, monitor.interfaces),
            console=console,
            refresh_per_second=15,
            # Like `top`: enter the alternate screen buffer (clears the
            # screen) and restore the terminal on exit, including on
            # Ctrl-C. rich handles raw-mode / cursor save-restore for us.
            screen=True,
        ) as live:
            if run_forever:
                while True:
                    time.sleep(interval)
                    live.update(render((snap := monitor.sample()), cfg, monitor.interfaces))
            else:
                live.update(render(snap, cfg, monitor.interfaces))
    except KeyboardInterrupt:
        console.print("\n[dim]stopped[/dim]")


# ── option plumbing helpers ─────────────────────────────────────────────────────


def _collect_obj(params: dict) -> dict:
    return {
        "unit": params.get("unit", "bytes"),
        "top": params.get("top", 6),
        "history": params.get("history", 60),
        "bar_width": params.get("bar_width", 32),
        "title": params.get("title", "Network Monitor"),
        "quiet": params.get("quiet", False),
        "interval": params.get("interval", 1.0),
    }


def _split_list(params: dict) -> list[str]:
    return _split_interfaces(params.get("interfaces", ()))


def _rate(v: float, unit: str) -> str:
    from .utils import human_rate

    return human_rate(v, unit)


def _bytes(v: float, unit: str) -> str:
    from .utils import human_bytes

    return human_bytes(v, unit)


class Text_style:
    """Tiny helper so ``list`` can colour a status word via rich markup."""

    def __init__(self, text: str, color: str):
        self.text = text
        self.color = color

    def __rich__(self):
        from rich.text import Text

        return Text(self.text, style=self.color)


def _to_json(snap) -> dict:
    return {
        "timestamp": snap.timestamp,
        "uptime": round(snap.uptime, 2),
        "rx_rate": round(snap.rx_rate, 2),
        "tx_rate": round(snap.tx_rate, 2),
        "rx_peak": round(snap.rx_peak, 2),
        "tx_peak": round(snap.tx_peak, 2),
        "rx_total": snap.rx_total,
        "tx_total": snap.tx_total,
        "interfaces": [
            {
                "name": st.name,
                "rx_rate": round(st.rx_rate, 2),
                "tx_rate": round(st.tx_rate, 2),
                "rx_total": st.rx_total,
                "tx_total": st.tx_total,
            }
            for st in snap.ifaces
        ],
    }


if __name__ == "__main__":  # pragma: no cover
    main()
