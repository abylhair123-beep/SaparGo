#!/usr/bin/env python3
"""Собирает правовые страницы сайта из шаблонов legal/templates/*.html.

Реквизиты берутся из одного файла legal/company.json. Пустое значение
выводится на странице как заметная жёлтая пометка «требуется заполнить».

Что получается:
  web/legal/index.html                — sapargo.kz/legal/
  web/legal/<документ>/index.html     — sapargo.kz/legal/offer/, /refund/, /privacy/, /company/
  backend/app/legal/pages/privacy.html — sapargo.kz/api/v1/legal/privacy (ссылка в сторах)

nginx отдаёт эти файлы как обычную статику (try_files $uri $uri/ …),
поэтому страницы открываются без входа и без загрузки Flutter-приложения.

Запуск:   python3 legal/build.py          — пересобрать страницы
          python3 legal/build.py --check  — проверить, что страницы в репозитории
                                             совпадают с шаблонами (для CI)
"""
from __future__ import annotations

import html
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LEGAL = ROOT / "legal"
TEMPLATES = LEGAL / "templates"

# slug -> (файл шаблона, заголовок вкладки, короткое название для меню)
DOCS = {
    "offer": ("offer.html", "Публичная оферта", "Оферта"),
    "refund": ("refund.html", "Правила отмены и возврата денег", "Возврат"),
    "privacy": ("privacy.html", "Политика конфиденциальности", "Конфиденциальность"),
    "company": ("company.html", "Реквизиты и контакты", "Реквизиты"),
}

# Подписи для пометок о незаполненных реквизитах
LABELS = {
    "owner_full_name": "ФИО индивидуального предпринимателя полностью",
    "registration": "дата и номер уведомления о начале деятельности ИП",
    "legal_address": "юридический адрес",
    "actual_address": "фактический адрес",
    "bank_name": "банк",
    "iban": "ИИК (IBAN)",
    "bik": "БИК",
    "kbe": "Кбе",
    "email": "email для обращений",
    "support_hours": "часы работы поддержки",
    "iin": "ИИН",
    "legal_name": "наименование ИП",
    "phone": "телефон",
}

CSS = """
:root{--teal:#0F766E;--ink:#0F172A;--muted:#64748B;--border:#E2E8F0;--bg:#F8FAFC}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.6 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Arial,sans-serif}
a{color:var(--teal)}
header.top{background:#fff;border-bottom:1px solid var(--border)}
header.top .in{max-width:860px;margin:0 auto;padding:14px 20px;display:flex;flex-wrap:wrap;gap:8px 18px;align-items:center}
header.top .logo{font-weight:800;font-size:18px;color:var(--teal);text-decoration:none;margin-right:auto}
header.top nav a{font-size:14px;text-decoration:none;color:var(--muted);margin-left:14px}
header.top nav a.on{color:var(--teal);font-weight:700}
main{max-width:860px;margin:0 auto;padding:24px 20px 40px}
.card{background:#fff;border:1px solid var(--border);border-radius:16px;padding:24px 28px}
h1{font-size:26px;line-height:1.25;margin:0 0 6px}
h2{font-size:19px;margin:28px 0 8px}
h3{font-size:16px;margin:18px 0 6px}
p,li{margin:6px 0}
ol,ul{padding-left:22px}
.meta{color:var(--muted);font-size:14px;margin:0 0 16px}
.note{background:#F0FDFA;border:1px solid #99F6E4;border-radius:12px;padding:12px 16px;margin:14px 0}
table.req{border-collapse:collapse;width:100%;margin:8px 0}
table.req td{border-top:1px solid var(--border);padding:8px 6px;vertical-align:top}
table.req td:first-child{color:var(--muted);width:42%}
mark.todo{background:#FEF3C7;color:#92400E;border:1px dashed #F59E0B;border-radius:4px;padding:0 4px;font-size:.92em}
.docs{list-style:none;padding:0}
.docs li{margin:10px 0}
.docs a{display:block;background:#fff;border:1px solid var(--border);border-radius:14px;padding:16px 18px;text-decoration:none;color:var(--ink)}
.docs a b{color:var(--teal)}
.docs a span{display:block;color:var(--muted);font-size:14px}
footer.bottom{max-width:860px;margin:0 auto;padding:0 20px 40px;color:var(--muted);font-size:13px}
@media (max-width:600px){.card{padding:18px}h1{font-size:22px}header.top nav a{margin-left:0;margin-right:12px}}
@media print{header.top,footer.bottom{display:none}.card{border:0;padding:0}body{background:#fff}}
"""

LAYOUT = """<!DOCTYPE html>
<html lang="ru">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title} — {brand} ({site})</title>
<meta name="description" content="{description}">
<link rel="canonical" href="{site_url}{path}">
<link rel="icon" type="image/png" href="/favicon.png">
<style>{css}</style>
</head>
<body>
<!-- Сгенерировано legal/build.py из legal/templates/{template}. Не правьте вручную. -->
<header class="top"><div class="in">
<a class="logo" href="/">{brand}</a>
<nav>{nav}</nav>
</div></header>
<main><div class="card">
{body}
</div></main>
<footer class="bottom">
{legal_name}, ИИН {iin} · {phone_link} · <a href="/legal/company/">Реквизиты</a> · <a href="/">{site}</a>
</footer>
</body>
</html>
"""


def load_company() -> dict[str, str]:
    data = json.loads((LEGAL / "company.json").read_text(encoding="utf-8"))
    return {k: str(v) for k, v in data.items() if not k.startswith("_")}


def value_html(company: dict[str, str], key: str) -> str:
    raw = company.get(key, "").strip()
    if raw:
        return html.escape(raw)
    label = LABELS.get(key, key)
    return f'<mark class="todo">[требуется заполнить: {html.escape(label)}]</mark>'


def render(text: str, company: dict[str, str]) -> str:
    """{{key}} — значение из company.json (или пометка), {{key?}} — само значение без пометки."""

    def repl(m: re.Match[str]) -> str:
        key, optional = m.group(1), m.group(2) == "?"
        if key not in company and key not in LABELS:
            raise KeyError(f"Неизвестный ключ {{{{{key}}}}} в шаблоне")
        if optional:
            return html.escape(company.get(key, "").strip())
        return value_html(company, key)

    return re.sub(r"\{\{(\w+)(\??)\}\}", repl, text)


def page(slug: str | None, company: dict[str, str]) -> str:
    if slug is None:
        template, title, path = "index.html", "Правовая информация", "/legal/"
    else:
        template, title, _ = DOCS[slug]
        path = f"/legal/{slug}/"
    body = render((TEMPLATES / template).read_text(encoding="utf-8"), company)
    on = ' class="on"'
    nav = "".join(
        f'<a href="/legal/{s}/"{on if s == slug else ""}>{short}</a>'
        for s, (_, _, short) in DOCS.items()
    )
    phone = html.escape(company["phone"])
    return LAYOUT.format(
        title=html.escape(title),
        description=html.escape(f"{title} сервиса бронирования туров {company['brand']} ({company['site']})"),
        brand=html.escape(company["brand"]),
        site=html.escape(company["site"]),
        site_url=html.escape(company["site_url"]),
        path=path,
        css=" ".join(CSS.split()),
        template=template,
        nav=nav,
        body=body.strip(),
        legal_name=html.escape(company["legal_name"]),
        iin=html.escape(company["iin"]),
        phone_link=f'<a href="tel:{html.escape(company["phone_e164"])}">{phone}</a>',
    )


def outputs() -> dict[Path, str]:
    company = load_company()
    out: dict[Path, str] = {ROOT / "web/legal/index.html": page(None, company)}
    for slug in DOCS:
        out[ROOT / f"web/legal/{slug}/index.html"] = page(slug, company)
    # Ссылка для Google Play / App Store ведёт на API — отдаём там ту же страницу.
    out[ROOT / "backend/app/legal/pages/privacy.html"] = out[ROOT / "web/legal/privacy/index.html"]
    return out


def main() -> int:
    check = "--check" in sys.argv
    stale = []
    for path, content in outputs().items():
        current = path.read_text(encoding="utf-8") if path.exists() else None
        if current == content:
            continue
        if check:
            stale.append(path.relative_to(ROOT))
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content, encoding="utf-8")
            print(f"записано: {path.relative_to(ROOT)}")
    if stale:
        print("Правовые страницы устарели, запустите python3 legal/build.py:")
        for p in stale:
            print(f"  {p}")
        return 1
    todo = [LABELS.get(k, k) for k, v in load_company().items() if k in LABELS and not v.strip()]
    if todo:
        print("Не заполнены реквизиты в legal/company.json: " + ", ".join(todo))
    return 0


if __name__ == "__main__":
    sys.exit(main())
