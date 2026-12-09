"""Bounded, read-only receipt polling. Deliberately has no submission interface."""
from __future__ import annotations

import errno
import socket
import ssl
import time
from urllib.error import URLError

TRANSIENT_HTTP = (502, 503, 504)
MAX_READ_RETRIES = 3


def http_status(error):
    for key in ("status", "status_code", "code"):
        n = getattr(error, key, None)
        if type(n) is int and 100 <= n <= 599:
            return n
    return None


def transient_read(error):
    """Classify by status or exception type, never by potentially private text."""
    seen = set()
    while isinstance(error, Exception) and id(error) not in seen:
        seen.add(id(error))
        status = http_status(error)
        if status is not None:
            return status in TRANSIENT_HTTP
        if isinstance(error, ssl.SSLError):
            return False
        if isinstance(error, socket.gaierror):
            return error.errno == socket.EAI_AGAIN
        if isinstance(error, (TimeoutError, ConnectionError)):
            return True
        if isinstance(error, OSError) and error.errno in (
                errno.EHOSTUNREACH, errno.ENETDOWN, errno.ENETUNREACH):
            return True
        error = error.reason if isinstance(error, URLError) else error.__cause__
    return False


def poll_receipt(read, correlate, emit, *, deadline, is_auth_error, allow_progress=True,
                 clock=time.monotonic, sleep=time.sleep):
    """Observe a receipt until deadline. read(remaining_seconds) and correlate are injected.

    No request can be resent here. Three transient-read retries total, including
    intermittent failures. Protocol/authorization/rate failures are terminal.
    The caller must separately enforce per-request network I/O timeouts.
    """
    start = clock()
    retries = 0
    announced = False
    while (remaining := deadline - clock()) > 0:
        try:
            rows = read(remaining)
        except Exception as err:
            if is_auth_error(err) or http_status(err) == 401:
                return {"state": "auth_needed"}
            if http_status(err) == 429:
                return {"state": "rate_limited"}
            if not transient_read(err):
                return {"state": "read_unavailable"}
            if retries >= MAX_READ_RETRIES:
                return {"state": "read_unavailable"}
            delay = (1, 2, 4)[retries]
            retries += 1
            remaining = deadline - clock()
            if remaining <= delay:
                return {"state": "read_unavailable"}
            sleep(delay)
            continue
        if not isinstance(rows, (list, tuple)):
            return {"state": "read_unavailable"}
        progress = None
        for row in rows:
            hit = correlate(row)
            if hit is None:
                continue
            kind, body = hit
            if kind == "reply":
                return {"state": "reply", "reply": body}
            if kind == "progress":
                progress = body
        if allow_progress and not announced and progress:
            emit({"state": "progress", "reply": progress})
            announced = True
        elapsed = clock() - start
        interval = 1 if elapsed < 8 else 2 if elapsed < 24 else 4
        sleep(max(0, min(deadline - clock(), interval)))
    return {"state": "timeout"}
