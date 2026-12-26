"""Sitedeki yerel bağlantı, görsel ve bölüm (#) hedefleri gerçekten var mı?"""
import sys
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urlsplit

page = Path(sys.argv[1])
refs, ids = [], set()


class P(HTMLParser):
    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if a.get("id"):
            ids.add(a["id"])
        refs.extend(a[k] for k in ("src", "href", "poster") if a.get(k))


P().feed(page.read_text(encoding="utf-8"))
bad = []
for r in refs:
    u = urlsplit(r)
    if u.scheme or u.netloc:
        continue
    if u.path and not (page.parent / unquote(u.path)).exists():
        bad.append(f"dosya yok: {r}")
    elif not u.path and u.fragment and u.fragment not in ids:
        bad.append(f"bölüm yok: {r}")
print(f"{len(refs)} bağlantı denetlendi, {len(bad)} sorun")
for b in bad:
    print(f"::error file={page}::{b}")
sys.exit(bool(bad))
