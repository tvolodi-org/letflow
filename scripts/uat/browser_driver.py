#!/usr/bin/env python3
"""The default browser driver of the runner's `browser` step (T-3827, M-4): python3 -I -B browser_driver.py <url>,
token in BPM_BROWSER_TOKEN. Headless Chromium through `playwright` (not installed here; absent: exit 3 playwright_missing).
The SPA reads its e2e session from sessionStorage `__e2e_session` (web/src/api/client.ts), set before any page script.
Prints {"elements": [data-testid...], "text": "...", "final_path": "/..."} or {"error": "<reason>"}."""

from __future__ import annotations

import json
import os
import sys
from urllib.parse import urlsplit

NAV_TIMEOUT_MS = 45_000
SETTLE_TIMEOUT_MS = 15_000
TYPED_EXIT = {"playwright_missing": 3, "navigation_failed": 3, "timeout": 3}


class DriverError(Exception):
    """A typed failure: str(err) is the reason the runner reports."""


def session_script(token: str) -> str:
    session = json.dumps({"token": token, "display_name": "UAT actor"})
    return f"try {{ sessionStorage.setItem('__e2e_session', {json.dumps(session)}); }} catch (e) {{}}"


# The phone/PWA viewport (T-3818, M-5): the width the owner checklist names (390 px), touch, mobile layout.
PHONE_CONTEXT = {"viewport": {"width": 390, "height": 844}, "is_mobile": True, "has_touch": True, "device_scale_factor": 2}


def open_screen(url: str, token: str, factory=None, device: str = "desktop") -> dict:
    """Open `url` as the holder of `token`; return the test ids, the visible text and the final path."""
    if not token:
        raise DriverError("no_token")
    if urlsplit(url).scheme not in ("http", "https"):
        raise DriverError("bad_url")
    if device not in ("desktop", "phone"):
        raise DriverError("device_unknown")
    if factory is None:
        try:
            from playwright.sync_api import sync_playwright as factory
        except ImportError:
            raise DriverError("playwright_missing") from None
    try:
        with factory() as p:
            browser = p.chromium.launch(headless=True)
            try:
                context = browser.new_context(**(PHONE_CONTEXT if device == "phone" else {}))
                context.add_init_script(session_script(token))
                page = context.new_page()
                try:
                    page.goto(url, wait_until="domcontentloaded", timeout=NAV_TIMEOUT_MS)
                    page.wait_for_load_state("networkidle", timeout=SETTLE_TIMEOUT_MS)
                except Exception as err:  # Playwright's TimeoutError and navigation errors
                    raise DriverError("timeout" if type(err).__name__ == "TimeoutError" else "navigation_failed") from None
                elements = page.eval_on_selector_all("[data-testid]", "els => els.map(e => e.getAttribute('data-testid'))")
                return {"elements": sorted({str(e) for e in elements if e}), "text": page.inner_text("body"),
                        "final_path": urlsplit(page.url).path}
            finally:
                browser.close()
    except DriverError:
        raise
    except Exception:  # no Chromium on the host, or anything else Playwright raises
        raise DriverError("browser_failed") from None


def main(argv: list[str]) -> int:
    try:
        page = open_screen(argv[-1], os.environ.get("BPM_BROWSER_TOKEN", ""),
                           device=os.environ.get("BPM_BROWSER_DEVICE") or "desktop") if argv else None
    except DriverError as err:
        print(json.dumps({"error": str(err)}))
        return TYPED_EXIT.get(str(err), 1)
    if page is None:
        print(json.dumps({"error": "usage"}))
        return 1
    print(json.dumps(page))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
