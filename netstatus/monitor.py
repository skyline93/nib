"""Core sampling logic: turn cumulative byte counters into live transfer rates.

All byte counters from :func:`psutil.net_io_counters` are *cumulative since boot*,
so a rate is just ``(now - prev) / dt``. We keep a little rolling history per
interface for the sparklines and running peaks for the dashboard.
"""

from __future__ import annotations

import time
from collections import deque
from dataclasses import dataclass, field
from typing import Deque

import psutil

from .utils import detect_default_interfaces, filter_interfaces


@dataclass
class IfaceStat:
    """Per-interface snapshot for a single sample."""

    name: str
    rx_rate: float  # bytes / second (download)
    tx_rate: float  # bytes / second (upload)
    rx_total: float  # cumulative bytes received
    tx_total: float  # cumulative bytes sent

    @property
    def total_rate(self) -> float:
        return self.rx_rate + self.tx_rate


@dataclass
class Snapshot:
    """Everything the UI needs for one refresh tick."""

    timestamp: float
    uptime: float  # seconds the monitor has been running
    rx_rate: float
    tx_rate: float
    rx_total: float
    tx_total: float
    rx_peak: float
    tx_peak: float
    ifaces: list[IfaceStat]
    rx_history: Deque[float]
    tx_history: Deque[float]
    sample_count: int


class NetworkMonitor:
    """Samples network counters and derives transfer rates.

    Parameters
    ----------
    interfaces:
        Restrict monitoring to these interface names. ``None`` (default) means
        auto-detect the active interfaces; an empty list means "all interfaces".
    history:
        Number of samples to keep for sparklines / peak tracking.
    """

    def __init__(self, interfaces: list[str] | None = None, history: int = 60):
        self.history_len = max(1, int(history))
        self._prev: dict[str, tuple[int, int]] | None = None
        self._prev_time: float | None = None
        self._rx_hist: Deque[float] = deque(maxlen=self.history_len)
        self._tx_hist: Deque[float] = deque(maxlen=self.history_len)
        self._rx_peak = 0.0
        self._tx_peak = 0.0
        self._start = time.monotonic()
        self._count = 0

        if interfaces is None:
            self._want = detect_default_interfaces() or None
        else:
            self._want = list(interfaces)

    @property
    def interfaces(self) -> list[str] | None:
        return self._want

    def sample(self) -> Snapshot:
        """Take one fresh sample and return a :class:`Snapshot`."""
        now = time.monotonic()
        dt = now - self._prev_time if self._prev_time is not None else 0.0

        per = filter_interfaces(self._want, psutil.net_io_counters(pernic=True))

        ifaces: list[IfaceStat] = []
        rx_total = tx_total = rx_rate = tx_rate = 0.0

        for name, st in per.items():
            prx, ptx = (
                self._prev[name]
                if self._prev and name in self._prev
                else (st.bytes_recv, st.bytes_sent)
            )
            # Guard against counter wrap / interface appearing mid-run.
            rx = max(st.bytes_recv - prx, 0)
            tx = max(st.bytes_sent - ptx, 0)
            r_rate = rx / dt if dt > 0 else 0.0
            t_rate = tx / dt if dt > 0 else 0.0

            rx_rate += r_rate
            tx_rate += t_rate
            rx_total += st.bytes_recv
            tx_total += st.bytes_sent
            ifaces.append(IfaceStat(name, r_rate, t_rate, st.bytes_recv, st.bytes_sent))

        self._prev = {name: (st.bytes_recv, st.bytes_sent) for name, st in per.items()}
        self._prev_time = now

        ifaces.sort(key=lambda s: s.total_rate, reverse=True)
        self._rx_peak = max(self._rx_peak, rx_rate)
        self._tx_peak = max(self._tx_peak, tx_rate)
        self._rx_hist.append(rx_rate)
        self._tx_hist.append(tx_rate)
        self._count += 1

        return Snapshot(
            timestamp=now,
            uptime=now - self._start,
            rx_rate=rx_rate,
            tx_rate=tx_rate,
            rx_total=rx_total,
            tx_total=tx_total,
            rx_peak=self._rx_peak,
            tx_peak=self._tx_peak,
            ifaces=ifaces,
            rx_history=self._rx_hist,
            tx_history=self._tx_hist,
            sample_count=self._count,
        )

    def reset_peaks(self) -> None:
        self._rx_peak = max(self._rx_hist) if self._rx_hist else 0.0
        self._tx_peak = max(self._tx_hist) if self._tx_hist else 0.0
