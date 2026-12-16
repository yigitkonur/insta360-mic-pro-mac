#!/usr/bin/env python3
"""Generate signed Sparkle 2 appcast.xml, release-meta.json, and formatted changelog notes."""
from __future__ import annotations

import argparse
import datetime as dt
import email.utils
import hashlib
import html
import json
import os
import plistlib
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

REPO = "yigitkonur/insta360-mic-pro-mac"
SITE_URL = "https://insta360micpro.com"


def extract_changelog_section(changelog_md: str, version: str) -> tuple[str, list[str]]:
    """Extract heading and bullet points for `## <version> ...` from CHANGELOG.md."""
    lines = changelog_md.splitlines()
    heading = f"Mic Pro Powerpack {version}"
    bullets: list[str] = []
    in_section = False
    for raw in lines:
        line = raw.strip()
        if line.startswith("## "):
            if in_section:
                break
            rest = line[3:].strip()
            if rest == version or rest.startswith(version + " "):
                in_section = True
                heading = rest
                continue
        if in_section:
            if line.startswith("- "):
                bullets.append(line[2:].strip())
    if not bullets:
        bullets = [f"Mic Pro Powerpack v{version} signed & notarized macOS release."]
    return heading, bullets


def inline_md_to_html(text: str) -> str:
    escaped = html.escape(text)
    escaped = re.sub(r"`([^`]+)`", r"<code>\1</code>", escaped)
    escaped = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", escaped)
    return escaped


def render_changelog_html(version: str, heading: str, bullets: list[str]) -> str:
    items = "\n".join(f"      <li>{inline_md_to_html(b)}</li>" for b in bullets)
    return f"""<style>
  :root {{ color-scheme: light dark; }}
  body {{ font-family: -apple-system, BlinkMacSystemFont, sans-serif; font-size: 13px; line-height: 1.5; margin: 14px 16px; }}
  h2 {{ font-size: 15px; font-weight: 600; margin: 0 0 10px; letter-spacing: -0.01em; }}
  ul {{ margin: 0; padding-left: 18px; }}
  li {{ margin: 0 0 7px; }}
  code {{ font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 12px; padding: 1px 4px; border-radius: 4px; background: rgba(128,128,128,0.16); }}
</style>
<h2>What&#x27;s New in {html.escape(heading)}</h2>
<ul>
{items}
</ul>"""


def format_mb_decimal(num_bytes: int) -> str:
    return f"{num_bytes / 1_000_000:.1f} MB"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def sign_archive_ed25519(sign_update_bin: Path, zip_path: Path, private_key_b64: str) -> str:
    proc = subprocess.run(
        [str(sign_update_bin), "--ed-key-file", "-", "-p", str(zip_path)],
        input=private_key_b64.strip(),
        text=True,
        capture_output=True,
        check=True,
    )
    sig = proc.stdout.strip()
    if not sig:
        raise RuntimeError("sign_update produced an empty signature")
    return sig


def build_appcast_xml(
    *,
    version: str,
    build_number: str,
    min_macos: str,
    zip_url: str,
    zip_length: int,
    ed_signature: str,
    release_notes_url: str,
    changelog_html: str,
    pub_date: str,
) -> str:
    return f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>Mic Pro Powerpack Updates</title>
    <link>{SITE_URL}/appcast.xml</link>
    <description>Signed &amp; notarized updates for Mic Pro Powerpack on macOS.</description>
    <language>en</language>
    <item>
      <title>Mic Pro Powerpack {html.escape(version)}</title>
      <pubDate>{html.escape(pub_date)}</pubDate>
      <sparkle:version>{html.escape(build_number)}</sparkle:version>
      <sparkle:shortVersionString>{html.escape(version)}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{html.escape(min_macos)}</sparkle:minimumSystemVersion>
      <sparkle:releaseNotesLink>{html.escape(release_notes_url)}</sparkle:releaseNotesLink>
      <description><![CDATA[{changelog_html}]]></description>
      <enclosure
        url="{html.escape(zip_url)}"
        sparkle:edSignature="{html.escape(ed_signature)}"
        length="{zip_length}"
        type="application/octet-stream"
      />
    </item>
  </channel>
</rss>
"""


def run_self_test() -> None:
    sample_md = """# Changelog

## 1.1.0 · Sparkle Auto-Updates

- **Sparkle 2 auto-updates** with `Ed25519` signatures.
- Fixed silent launch when opening from `/Applications`.

## 1.0.1 · Previous

- Older entry.
"""
    heading, bullets = extract_changelog_section(sample_md, "1.1.0")
    assert heading.startswith("1.1.0"), heading
    assert len(bullets) == 2, bullets
    html_out = render_changelog_html("1.1.0", heading, bullets)
    assert "<strong>Sparkle 2 auto-updates</strong>" in html_out
    assert "<code>Ed25519</code>" in html_out
    xml_text = build_appcast_xml(
        version="1.1.0",
        build_number="42",
        min_macos="15.0",
        zip_url=f"https://github.com/{REPO}/releases/download/v1.1.0/Mic-Pro-Powerpack-v1.1.0.zip",
        zip_length=4123456,
        ed_signature="AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA==",
        release_notes_url=f"https://github.com/{REPO}/releases/tag/v1.1.0",
        changelog_html=html_out,
        pub_date=email.utils.format_datetime(dt.datetime.now(dt.timezone.utc)),
    )
    root = ET.fromstring(xml_text)
    enclosure = root.find(".//item/enclosure")
    assert enclosure is not None and enclosure.attrib["length"] == "4123456"
    assert format_mb_decimal(3_864_891) == "3.9 MB"
    print("PASS: generate-appcast.py self-test OK")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true", help="Run offline XML/changelog tests")
    parser.add_argument("--dist-dir", type=Path, default=Path("dist"))
    parser.add_argument("--app-bundle", type=Path, default=Path("build/Mic Pro Powerpack.app"))
    parser.add_argument("--sign-update", type=Path, default=Path("build/vendor/sparkle-2.11.0/bin/sign_update"))
    parser.add_argument("--changelog", type=Path, default=Path("CHANGELOG.md"))
    parser.add_argument("--tag", default="")
    args = parser.parse_args()

    if args.self_test:
        run_self_test()
        return 0

    plist_path = args.app_bundle / "Contents/Info.plist"
    with plist_path.open("rb") as f:
        info = plistlib.load(f)

    version = str(info["CFBundleShortVersionString"]).strip()
    build_number = str(info["CFBundleVersion"]).strip()
    min_macos = str(info.get("LSMinimumSystemVersion", "15.0")).strip()
    tag = args.tag.strip() or f"v{version}"

    zip_path = args.dist_dir / f"Mic-Pro-Powerpack-v{version}.zip"
    dmg_path = args.dist_dir / f"Mic-Pro-Powerpack-v{version}.dmg"
    if not zip_path.is_file() or not dmg_path.is_file():
        raise FileNotFoundError(f"Expected both {zip_path} and {dmg_path} in {args.dist_dir}")

    private_key = os.environ.get("SPARKLE_PRIVATE_EDKEY", "").strip()
    if not private_key:
        raise RuntimeError("SPARKLE_PRIVATE_EDKEY environment variable is required")
    if not args.sign_update.is_file():
        raise FileNotFoundError(f"Sparkle sign_update not found at {args.sign_update}")

    heading, bullets = extract_changelog_section(args.changelog.read_text(encoding="utf-8"), version)
    changelog_html = render_changelog_html(version, heading, bullets)
    ed_signature = sign_archive_ed25519(args.sign_update, zip_path, private_key)

    now = dt.datetime.now(dt.timezone.utc)
    pub_date = email.utils.format_datetime(now)
    zip_url = f"https://github.com/{REPO}/releases/download/{tag}/{zip_path.name}"
    dmg_url = f"https://github.com/{REPO}/releases/download/{tag}/{dmg_path.name}"
    release_notes_url = f"https://github.com/{REPO}/releases/tag/{tag}"

    appcast_xml = build_appcast_xml(
        version=version,
        build_number=build_number,
        min_macos=min_macos,
        zip_url=zip_url,
        zip_length=zip_path.stat().st_size,
        ed_signature=ed_signature,
        release_notes_url=release_notes_url,
        changelog_html=changelog_html,
        pub_date=pub_date,
    )
    # Parse back to guarantee well-formed XML before writing.
    ET.fromstring(appcast_xml)
    (args.dist_dir / "appcast.xml").write_text(appcast_xml, encoding="utf-8")

    dmg_size = dmg_path.stat().st_size
    meta = {
        "version": version,
        "build": build_number,
        "tag": tag,
        "minMacOS": min_macos,
        "dmgUrl": dmg_url,
        "dmgFilename": dmg_path.name,
        "dmgSizeBytes": dmg_size,
        "dmgSizeLabel": format_mb_decimal(dmg_size),
        "dmgSha256": sha256_file(dmg_path),
        "zipUrl": zip_url,
        "zipSizeBytes": zip_path.stat().st_size,
        "appcastUrl": f"{SITE_URL}/appcast.xml",
        "releaseNotesUrl": release_notes_url,
        "publishedAt": now.isoformat().replace("+00:00", "Z"),
        "changelog": bullets,
    }
    (args.dist_dir / "release-meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")

    notes_lines = [
        f"### Mic Pro Powerpack {tag}",
        "",
        "Apple Developer ID signed & notarized macOS app for Insta360 Mic Pro — with built-in Sparkle auto-updates, zero receiver dongle, zero BlackHole driver, and bundled `liblc3.dylib`.",
        "",
        *[f"- {b}" for b in bullets],
        "",
        f"> Download `{dmg_path.name}` ({meta['dmgSizeLabel']}), drag **Mic Pro Powerpack.app** into `/Applications`, and open it. Future updates install automatically inside the app with release notes.",
    ]
    (args.dist_dir / "RELEASE_NOTES.md").write_text("\n".join(notes_lines) + "\n", encoding="utf-8")

    print(f"Generated {args.dist_dir / 'appcast.xml'} & release-meta.json (v{version}, build {build_number}, dmg={meta['dmgSizeLabel']})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
