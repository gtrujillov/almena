#!/usr/bin/env python3
"""Writes the website in docs/, one page for each language: scripts/site.py
The page is site/index.html, in English. Each file in site/languages translates its texts."""
import json, pathlib, re

root = pathlib.Path(__file__).resolve().parent.parent
site, docs, home = root / "site", root / "docs", "https://gtrujillov.github.io/almena/"
template = (site / "index.html").read_text()
dynamic = json.loads((site / "texts.json").read_text())
names = {"en": "English", "es": "Español", "fr": "Français", "de": "Deutsch", "pt": "Português", "ja": "日本語", "zh": "中文"}
address = {code: home + ("" if code == "en" else code + "/") for code in names}
own = {"code", "url", "alternates", "root", "options", "texts", "shots", "ios"}
keys = {key for key in re.findall(r"\{\{(.+?)\}\}", template) if key not in own} | set(dynamic)

for code in names:
    table = {} if code == "en" else json.loads((site / "languages" / f"{code}.json").read_text())
    if code != "en" and set(table) != keys:
        raise SystemExit(f"{code}: missing {sorted(keys - set(table))}, unused {sorted(set(table) - keys)}")
    values = {
        "code": code, "url": address[code], "root": "" if code == "en" else "../", "shots": "es" if code == "es" else "en",
        "ios": "ios/" if code in ("en", "es") else "../ios/",
        "alternates": "\n".join(f'<link rel="alternate" hreflang="{other}" href="{link}">' for other, link in {**address, "x-default": home}.items()),
        "options": "".join(f'<option value="{other}" lang="{other}"{" selected" if other == code else ""}>{name}</option>' for other, name in names.items()),
        "texts": json.dumps({key: table.get(key, key) for key in dynamic}, ensure_ascii=False).replace("<", "\\u003c"),
    }
    page = re.sub(r"\{\{(.+?)\}\}", lambda match: values.get(match[1]) if match[1] in own else table.get(match[1], match[1]), template)
    folder = docs if code == "en" else docs / code
    folder.mkdir(exist_ok=True)
    (folder / "index.html").write_text(page)

# The page for iOS developers, only in two languages.
template = (site / "ios.html").read_text()
table = json.loads((site / "ios-es.json").read_text())
own = {"code", "url", "alternates", "root", "shots", "home", "other", "othercode", "othername"}
keys = {key for key in re.findall(r"\{\{(.+?)\}\}", template) if key not in own}
if set(table) != keys:
    raise SystemExit(f"ios: missing {sorted(keys - set(table))}, unused {sorted(set(table) - keys)}")
pages = {"en": home + "ios/", "es": home + "es/ios/"}
for code, other in (("en", "es"), ("es", "en")):
    values = {
        "code": code, "url": pages[code], "root": "../" if code == "en" else "../../", "shots": code, "home": "../",
        "other": "../es/ios/" if code == "en" else "../../ios/", "othercode": other, "othername": names[other],
        "alternates": "\n".join(f'<link rel="alternate" hreflang="{name}" href="{link}">' for name, link in {**pages, "x-default": pages["en"]}.items()),
    }
    folder = (docs if code == "en" else docs / code) / "ios"
    folder.mkdir(exist_ok=True)
    (folder / "index.html").write_text(re.sub(r"\{\{(.+?)\}\}", lambda match: values[match[1]] if match[1] in own else table[match[1]] if code == "es" else match[1], template))

(docs / "sitemap.xml").write_text('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
    + "".join(f"<url><loc>{link}</loc></url>\n" for link in [*address.values(), *pages.values()]) + "</urlset>\n")
print(f"docs/ · {len(names)} languages · {len(keys)} texts")
