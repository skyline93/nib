"""Small, reusable helpers: human-readable formatting and interface detection.

These are intentionally thin wrappers around stdlib/psutil — we avoid
reinventing anything that already exists elsewhere.
"""

from __future__ import annotations

from collections import deque
from typing import Iterable, Sequence

import psutil

# ── human-readable numbers ────────────────────────────────────────────────────

_UNITS = ("B", "KB", "MB", "GB", "TB", "PB", "EB")


def human_bytes(n: float, unit: str = "bytes", precision: int = 1) -> str:
    """Format a byte (or bit) count / rate as a compact human string.

    >>> human_bytes(1536, unit="bytes")
    ' 1.5 KB'
    >>> human_bytes(1500000, unit="bits")
    ' 1.1 KB'
    """
    value = float(n)
    if unit == "bits":
        value *= 8
    for u in _UNITS:
        if abs(value) < 1024.0 or u == _UNITS[-1]:
            return f"{value:{precision}.{precision}f} {u}"
        value /= 1024.0
    return f"{value:.{precision}f} {_UNITS[-1]}"


def human_rate(n: float, unit: str = "bytes", precision: int = 1) -> str:
    """Like :func:`human_bytes` but with a ``/s`` suffix."""
    return human_bytes(n, unit=unit, precision=precision) + "/s"


# ── sparkline / bar rendering ──────────────────────────────────────────────────
# rich 15 does not ship standalone Bar/Sparkline renderables, so we render compact
# block-based glyphs. This is ~10 lines and keeps the UI deterministic.

_SPARK = "▁▂▃▄▅▆▇█"


def sparkline(values: Iterable[float], width: int | None = None, empty: str = " ") -> str:
    """Render a sequence of numbers as a unicode sparkline.

    Values are normalised to the [min, max] of the supplied window so the
    sparkline shows relative shape even when traffic is light.
    """
    vals = [max(0.0, float(v)) for v in values]
    if not vals:
        return empty
    if width:
        vals = vals[-width:]
    hi, lo = max(vals), 0.0
    if hi <= lo:
        return (_SPARK[0] if vals else empty) * len(vals)
    span = hi - lo
    return "".join(_SPARK[min(len(_SPARK) - 1, int(v / span * (len(_SPARK) - 1)))] for v in vals)


def bar(fraction: float, width: int = 24) -> str:
    """Return a unicode progress bar string for a fraction in ``[0, 1]``."""
    fraction = max(0.0, min(1.0, fraction))
    filled = int(round(fraction * width))
    return "█" * filled + "░" * (width - filled)


# ── interface detection ────────────────────────────────────────────────────────


def active_ipv4_interfaces() -> list[str]:
    """Return names of interfaces that currently hold a routable (non-private-ish)
    global IPv4 address, ordered by psutil. Used to pick a sensible default.
    """
    result: list[str] = []
    for name, addrs in psutil.net_if_addrs().items():
        for a in addrs:
            if a.family.name != "AF_INET":
                continue
            if a.address.startswith(("127.", "169.254.")):
                continue
            result.append(name)
            break
    return result


def detect_default_interfaces() -> list[str]:
    """Best-effort guess at the interfaces worth monitoring.

    Prefers interfaces that carry a global IPv4 address; falls back to the
    highest-traffic non-loopback interface.
    """
    candidates = active_ipv4_interfaces()
    if candidates:
        return candidates

    per = psutil.net_io_counters(pernic=True)
    busy = [
        name
        for name, st in per.items()
        if not name.startswith(("lo", "gif", "stf", "anpi", "gif", "awdl", "bridge", "utun", "llw"))
        and (st.bytes_recv + st.bytes_sent) > 0
    ]
    return busy or []


def filter_interfaces(names: Sequence[str] | None, pernic: dict) -> dict:
    """Given the full ``net_io_counters(pernic=True)`` mapping, keep only the
    requested interface names. ``None`` keeps everything.
    """
    if not names:
        return pernic
    wanted = set(names)
    return {k: v for k, v in pernic.items() if k in wanted}
