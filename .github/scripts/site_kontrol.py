"""Sitedeki yerel bağlantı, görsel ve bölüm (#) hedefleri gerçekten var mı?"""
import sys
from functools import cache
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urlsplit

page = Path(sys.argv[1]).resolve()
root = page.parent  # yayımlanan klasör


class P(HTMLParser):
    def __init__(self):
        super().__init__()
        self.refs, self.ids = [], set()

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if a.get("id"):
            self.ids.add(a["id"])
        self.refs.extend(a[k] for k in ("src", "href", "poster") if a.get(k))


@cache
def oku(path):
    p = P()
    p.feed(path.read_text(encoding="utf-8"))
    return p


refs, bad = oku(page).refs, []
for r in refs:
    u = urlsplit(r)
    if u.scheme or u.netloc:
        continue
    if u.path.startswith("/"):
        # Site GitHub Pages'te /centik/ altında; kökten başlayan yol orada kırılır
        bad.append(f"kökten başlayan yol, göreli yaz: {r}")
        continue
    target = (root / unquote(u.path)).resolve() if u.path else page
    if target != root and root not in target.parents:
        bad.append(f"yayımlanan klasörün dışında: {r}")
        continue
    if not target.exists():
        bad.append(f"dosya yok: {r}")
        continue
    if target.is_dir():
        target = target / "index.html"
    bolum = unquote(u.fragment)
    if bolum and bolum != "top" and target.suffix == ".html" and (not target.exists() or bolum not in oku(target).ids):
        bad.append(f"bölüm yok: {r}")
print(f"{len(refs)} bağlantı denetlendi, {len(bad)} sorun")
for b in bad:
    print(f"::error file={sys.argv[1]}::{b}")
sys.exit(bool(bad))
