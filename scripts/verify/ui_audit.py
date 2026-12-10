#!/usr/bin/env python3
"""ui_audit.py — L5. The rendered-UI audit.

WHY THIS IS NOT A UNIT TEST: code review and tsc cannot see pixels. A styled
component can pass every type check and still render unreadable text, overflow
its container, or throw console errors. This opens a real browser and measures.

Four checks, all of them things a diff cannot show you:
  1. no horizontal overflow
  2. zero console errors / page errors
  3. text contrast >= 4.5:1 (WCAG AA) against its effective background
  4. screenshots for a human to glance at

Config comes from the environment so this file stays project-agnostic:
  UI_AUDIT_BASE_URL   default http://localhost:3000
  UI_AUDIT_PATHS      comma-separated, default "/"
  UI_AUDIT_LOGIN      optional path to a login URL to visit first
  UI_AUDIT_SHOTS      directory for screenshots, default /tmp/ui-audit

Exits non-zero on any failure, with the offending element named. A missing
browser or unreachable app is a FAIL, never a silent skip: a UI gate that
quietly does nothing is worse than no UI gate.
"""

import os
import sys
from pathlib import Path

BASE = os.environ.get("UI_AUDIT_BASE_URL", "http://localhost:3000").rstrip("/")
PATHS = [p.strip() for p in os.environ.get("UI_AUDIT_PATHS", "/").split(",") if p.strip()]
SHOTS = Path(os.environ.get("UI_AUDIT_SHOTS", "/tmp/ui-audit"))
MIN_CONTRAST = 4.5

# Runs in the page: returns measurable problems, so the decision happens in
# Python rather than in string-matching browser output.
PROBE = """
() => {
  const out = { overflow: null, lowContrast: [], noText: 0 };
  const de = document.documentElement;
  if (de.scrollWidth > de.clientWidth + 1) {
    out.overflow = { scrollWidth: de.scrollWidth, clientWidth: de.clientWidth };
  }

  const parse = c => {
    const m = (c || '').match(/rgba?\\(([^)]+)\\)/);
    if (!m) return null;
    const p = m[1].split(',').map(s => parseFloat(s.trim()));
    return { r: p[0], g: p[1], b: p[2], a: p.length > 3 ? p[3] : 1 };
  };
  const lum = ({ r, g, b }) => {
    const f = c => { c /= 255; return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4); };
    return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b);
  };
  const ratio = (a, b) => {
    const [hi, lo] = [lum(a), lum(b)].sort((x, y) => y - x);
    return (hi + 0.05) / (lo + 0.05);
  };
  const effectiveBg = el => {
    for (let n = el; n; n = n.parentElement) {
      const c = parse(getComputedStyle(n).backgroundColor);
      if (c && c.a > 0.5) return c;
    }
    return { r: 255, g: 255, b: 255, a: 1 };
  };

  const nodes = document.querySelectorAll(
    'main p, main h1, main h2, main h3, main a, main button, main label, main span, main li'
  );
  let checked = 0;
  for (const el of nodes) {
    const text = (el.textContent || '').trim();
    if (!text || el.offsetParent === null) continue;
    const st = getComputedStyle(el);
    if (parseFloat(st.fontSize) < 12) continue;
    const fg = parse(st.color);
    if (!fg) continue;
    if (checked++ > 300) break;   // sample; a full walk is O(huge) on big pages
    const r = ratio(fg, effectiveBg(el));
    if (r < %MIN%) {
      out.lowContrast.push({
        selector: el.tagName.toLowerCase() + (el.className && typeof el.className === 'string'
          ? '.' + el.className.trim().split(/\\s+/).slice(0, 2).join('.') : ''),
        text: text.slice(0, 40),
        ratio: Math.round(r * 100) / 100,
      });
    }
  }
  out.checked = checked;
  return out;
}
""".replace("%MIN%", str(MIN_CONTRAST))


def main() -> int:
    try:
        from playwright.sync_api import sync_playwright
    except ImportError:
        print("FAIL  ui — playwright (python) is not installed.")
        print("      python3 -m venv /tmp/pw-env && /tmp/pw-env/bin/pip install -q playwright")
        print("      (reuse the chromium cache; do not run `playwright install`)")
        return 3

    SHOTS.mkdir(parents=True, exist_ok=True)
    problems: list[str] = []

    with sync_playwright() as pw:
        try:
            browser = pw.chromium.launch()
        except Exception as exc:
            print(f"FAIL  ui — cannot launch chromium: {exc}")
            return 3

        page = browser.new_page(viewport={"width": 1280, "height": 900})
        console_errors: list[str] = []
        page.on("console", lambda m: console_errors.append(m.text) if m.type == "error" else None)
        page.on("pageerror", lambda e: console_errors.append(str(e)))

        login = os.environ.get("UI_AUDIT_LOGIN")
        if login:
            try:
                page.goto(login, wait_until="networkidle", timeout=20000)
            except Exception as exc:
                print(f"FAIL  ui — login page {login} unreachable: {exc}")
                return 1

        for path in PATHS:
            url = BASE + path
            try:
                page.goto(url, wait_until="networkidle", timeout=20000)
            except Exception as exc:
                print(f"FAIL  ui — {path} unreachable: {exc}")
                return 1

            r = page.evaluate(PROBE)
            slug = path.strip("/").replace("/", "_") or "root"

            if r["overflow"]:
                problems.append(
                    f"{path} horizontal overflow: scrollWidth {r['overflow']['scrollWidth']} "
                    f"> clientWidth {r['overflow']['clientWidth']}"
                )
            for item in r["lowContrast"]:
                problems.append(
                    f"{path} contrast {item['ratio']}:1 (min {MIN_CONTRAST}) "
                    f"on {item['selector']} — {item['text']!r}"
                )
            if console_errors:
                for e in console_errors[:5]:
                    problems.append(f"{path} console error: {e[:160]}")
                console_errors.clear()

            page.screenshot(path=str(SHOTS / f"{slug}.png"), full_page=True)

        browser.close()

    if problems:
        print("FAIL  ui")
        for p in problems[:10]:
            print(f"      {p}")
        print(f"      screenshots: {SHOTS}")
        return 1

    print("PASS  ui")
    print(f"      {len(PATHS)} page(s): no overflow, zero console errors, contrast >= {MIN_CONTRAST}")
    print(f"      screenshots: {SHOTS}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
