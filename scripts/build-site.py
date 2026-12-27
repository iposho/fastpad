"""Build static GitHub Pages entry points from the bilingual landing page."""
import json
import re
import shutil
import sys
from pathlib import Path

BASE = 'https://iposho.github.io/fastpad/'
DEST = Path(sys.argv[1])
shutil.copytree(Path(__file__).resolve().parents[1] / 'site', DEST)
template = (DEST / 'index.html').read_text(encoding='utf-8')
titles = {
    'ru': 'FastPad — редактор для Мака, который помнит черновики',
    'en': 'FastPad — a Mac text editor that remembers your drafts',
}
descriptions = {
    'ru': 'FastPad восстанавливает черновики после перезагрузки Мака. Ищите по тексту вкладок, проверяйте JSON и YAML, фильтруйте CSV. Скачать бесплатно для macOS.',
    'en': 'FastPad restores unsaved tabs after a restart. Search drafts by text, validate JSON and YAML, and filter CSV files. Free download for macOS.',
}


def metadata(lang, url):
    title, description = titles[lang], descriptions[lang]
    locale, other = ('en_US', 'ru_RU') if lang == 'en' else ('ru_RU', 'en_US')
    image = BASE + 'og-' + lang + '.png'
    app = {
        '@context': 'https://schema.org', '@type': 'SoftwareApplication',
        'name': 'FastPad', 'url': url, 'description': description,
        'applicationCategory': 'UtilitiesApplication', 'operatingSystem': 'macOS 13+',
        'inLanguage': ['en', 'ru'], 'image': image,
        'license': 'https://github.com/iposho/fastpad/blob/main/LICENSE.md',
        'offers': {'@type': 'Offer', 'price': '0', 'priceCurrency': 'USD'},
    }
    return f"""<title>{title}</title>
<meta name="description" content="{description}">
<link rel="canonical" href="{url}">
<link rel="alternate" hreflang="ru" href="{BASE}ru/">
<link rel="alternate" hreflang="en" href="{BASE}en/">
<link rel="alternate" hreflang="x-default" href="{BASE}">
<meta property="og:type" content="website">
<meta property="og:site_name" content="FastPad">
<meta property="og:locale" content="{locale}">
<meta property="og:locale:alternate" content="{other}">
<meta property="og:url" content="{url}">
<meta property="og:title" content="{title}">
<meta property="og:description" content="{description}">
<meta property="og:image" content="{image}">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="{title}">
<meta name="twitter:card" content="summary_large_image">
<meta name="twitter:title" content="{title}">
<meta name="twitter:description" content="{description}">
<meta name="twitter:image" content="{image}">
<meta name="twitter:image:alt" content="{title}">
<script type="application/ld+json">{json.dumps(app, ensure_ascii=False)}</script>"""


urls = []
for path in ('', 'ru/', 'en/'):
    lang = path.rstrip('/') or 'ru'
    url = BASE + path
    urls.append(url)
    html = template
    html = re.sub(r'<meta name="description".*?</title>', metadata(lang, url), html, flags=re.S)
    html = html.replace('<html lang="ru">', '<html lang="ru" data-built>')
    if path:
        html = html.replace('<html lang="ru" data-built>', f'<html data-built lang="{lang}" data-locale="{lang}">')
        html = html.replace('<meta charset="utf-8">', '<meta charset="utf-8">\n<base href="../">')
        html = html.replace('href="#gatekeeper"', f'href="{path}#gatekeeper"')
    if lang == 'en':
        # Translatable elements contain only text. Keep entities HTML-escaped.
        html = re.sub(r' data-en="([^"]*)"([^>]*)>[^<]*', r'\2>\1', html)
        html = html.replace('help.ru.md', 'help.en.md').replace('ru/light.png', 'en/light.png')
        html = html.replace('Черновик заказа №4821 во вкладке без имени', 'Order #4821 in an untitled FastPad tab')
        html = html.replace('Окно FastPad с редактором JSON', 'FastPad window with the JSON editor')
        html = html.replace('Темная тема', 'Dark theme').replace('en/" lang="en">EN', 'ru/" lang="ru">RU')
        html = html.replace('support.apple.com/ru-ru/', 'support.apple.com/en-us/')
        assert not re.search('[а-яА-ЯёЁ]', html), 'Untranslated text on English page'
    assert html.count('rel="canonical"') == html.count('<h1') == 1
    assert html.count('<summary') == 8
    for asset in re.findall(r'(?:src|srcset|href)="([^"]+)"', html):
        if not asset.startswith(('https:', '#')):
            assert (DEST / asset.split('#')[0]).exists(), asset
    (DEST / path / 'index.html').write_text(html, encoding='utf-8')

(DEST / 'sitemap.xml').write_text(
    '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
    + ''.join(f'  <url><loc>{url}</loc></url>\n' for url in urls)
    + '</urlset>\n', encoding='utf-8')
