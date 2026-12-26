#!/usr/bin/env python3
"""Static integrity & privacy contract checks for ANMA Services (public/)."""
from __future__ import annotations

from html.parser import HTMLParser
from pathlib import Path
import sys
import urllib.parse

ROOT = Path(__file__).resolve().parent.parent
PUBLIC = ROOT / "public"

REQUIRED_PAGES = [
    "index.html",
    "mentions-legales/index.html",
    "graine-de-lecteur/index.html",
    "graine-de-lecteur/support/index.html",
    "graine-de-lecteur/confidentialite/index.html",
    "graine-de-lecteur/confidentialite/android/index.html",
]

REQUIRED_ASSETS = [
    "assets/anma.css",
    "assets/anma.webp",
    "assets/architecte-si.jpg",
    "assets/signe.svg",
]


class PageInspector(HTMLParser):
    def __init__(self):
        super().__init__()
        self.scripts = 0
        self.forms = 0
        self.inline_handlers = []
        self.ids = set()
        self.links = []
        self.resources = []
        self.robots = []

    def handle_starttag(self, tag, attrs):
        t = tag.lower()
        attr_map = {k.lower(): (v or "") for k, v in attrs}
        if t == "script":
            self.scripts += 1
        if t == "form":
            self.forms += 1
        for k in attr_map:
            if k.startswith("on"):
                self.inline_handlers.append(f"<{t} {k}>")
        if "id" in attr_map and attr_map["id"]:
            self.ids.add(attr_map["id"])
        if t == "meta" and attr_map.get("name", "").lower() == "robots":
            self.robots.append(attr_map.get("content", ""))
        if t == "a" and "href" in attr_map:
            self.links.append(attr_map["href"])
        if t in ("img", "source") and "src" in attr_map:
            self.resources.append((t, attr_map["src"]))
        if t == "link" and "href" in attr_map:
            rel = attr_map.get("rel", "").lower()
            if rel in ("stylesheet", "icon", "preload", "manifest"):
                self.resources.append((f"link[{rel}]", attr_map["href"]))


def resolve_local(page_path: Path, raw_ref: str) -> tuple[Path | None, str]:
    parsed = urllib.parse.urlsplit(raw_ref)
    if parsed.scheme or raw_ref.startswith("//"):
        return None, parsed.fragment
    path_part = parsed.path
    if not path_part:
        return page_path, parsed.fragment
    target = (page_path.parent / path_part).resolve()
    if target.is_dir():
        target = target / "index.html"
    return target, parsed.fragment


def main() -> int:
    errors: list[str] = []

    for rel in REQUIRED_PAGES + REQUIRED_ASSETS:
        p = PUBLIC / rel
        if not p.is_file() or p.stat().st_size == 0:
            errors.append(f"Fichier requis manquant ou vide : public/{rel}")

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    html_files = sorted(PUBLIC.rglob("*.html"))
    inspectors: dict[Path, PageInspector] = {}
    for html_file in html_files:
        ins = PageInspector()
        ins.feed(html_file.read_text(encoding="utf-8"))
        inspectors[html_file.resolve()] = ins

    for html_file, ins in inspectors.items():
        rel = html_file.relative_to(PUBLIC)
        if ins.scripts > 0:
            errors.append(f"{rel}: balise <script> interdite ({ins.scripts})")
        if ins.forms > 0:
            errors.append(f"{rel}: balise <form> interdite ({ins.forms})")
        if ins.inline_handlers:
            errors.append(f"{rel}: gestionnaires JS inline interdits ({ins.inline_handlers})")

        if str(rel) == "mentions-legales/index.html":
            if not any("noindex" in r.lower() for r in ins.robots):
                errors.append(f"{rel}: meta robots=noindex obligatoire")

        for kind, ref in ins.resources:
            if ref.startswith(("http://", "https://", "//")):
                errors.append(f"{rel}: ressource externe interdite ({kind} -> {ref})")
                continue
            target, _ = resolve_local(html_file, ref)
            if target is None or not target.is_file():
                errors.append(f"{rel}: ressource locale introuvable ({kind} -> {ref})")

        for href in ins.links:
            if href.startswith(("http://", "https://", "mailto:", "tel:")):
                continue
            target, frag = resolve_local(html_file, href)
            if target is None:
                continue
            try:
                target.relative_to(PUBLIC.resolve())
            except ValueError:
                errors.append(f"{rel}: lien sortant de public/ ({href})")
                continue
            if not target.is_file():
                errors.append(f"{rel}: cible locale introuvable ({href})")
                continue
            if frag and target in inspectors and frag not in inspectors[target].ids:
                errors.append(f"{rel}: ancre #{frag} introuvable dans {target.relative_to(PUBLIC)}")

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print(f"OK: {len(html_files)} pages HTML vérifiées, 0 script, 0 ressource externe, 0 lien/ancre cassé.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
