"""Writes index.html, llms.txt, sitemap.xml and robots.txt. Change URL here when the site gets its own domain."""
import json, html
URL = "https://tapariapurv.github.io/Foliwren/"
REPO = "https://github.com/tapariapurv/Foliwren"
GET = REPO + "#build"  # switch to /releases/latest, and the labels to "Download for Mac", once a notarized build is released
TITLE = "Foliwren: free PDF editor for Mac, with no account"
DESC = "Sign, mark up, organize, redact, OCR and compress PDFs on your Mac. Ask AI about any PDF on-device or with your own key. Free, with no account or subscription."
GROUPS = [
 ("Mark up and sign", "Highlight, underline, draw, and add notes, text and shapes. Sign by drawing, typing or importing an image. Add stamps and watermarks, or crop pages."),
 ("Organize pages", "Drag to reorder. Rotate, insert, duplicate, extract, delete, split and combine files."),
 ("Read scans", "Turn scanned pages into text you can search and copy. Recognition runs on your Mac."),
 ("Protect", "Remove content for good with redaction, add or remove a password, and flatten markup."),
 ("Export", "Save as Word, plain text or images, make big files smaller, or have a page read aloud."),
]
FAQ = [
 ("Is Foliwren really free?", "Yes. Every feature is free. There is no account, trial, subscription, watermark on your files or page limit. If you connect an online AI model with your own key, that provider may charge you for its use."),
 ("Is Foliwren an alternative to Adobe Acrobat?", "For many everyday jobs, yes: viewing, commenting, signing, organizing, OCR, redaction, passwords and export. It does not change existing text inside a PDF, collect signatures from other people or add certificate-based signatures. Foliwren is an independent app and is not affiliated with Adobe."),
 ("Do my PDFs get uploaded?", "No. Editing, OCR and export happen on your Mac. Ask AI also stays on your Mac with Apple Intelligence or Ollama. If you choose an online model, text from your PDF is sent to that provider when you ask a question, and the app tells you so."),
 ("Which AI models work with Ask AI?", "Apple Intelligence and Ollama run on your Mac. You can also use your own API key for Claude or for any OpenAI-compatible service. Your key is kept in the macOS Keychain."),
 ("Can Foliwren make a scanned PDF searchable?", "Yes. Choose OCR in the Tools panel. Foliwren finds the text on each scanned page, on your Mac, so that you can search and copy it."),
 ("Which Macs does it run on?", "Any Mac with macOS 14 Sonoma or later. The Liquid Glass design needs macOS 26 or later; earlier versions use standard Mac materials. Apple Intelligence needs a supported Mac."),
]
e = html.escape
ld = {"@context": "https://schema.org", "@graph": [
 {"@type": "SoftwareApplication", "name": "Foliwren", "url": URL, "description": DESC, "applicationCategory": "BusinessApplication", "operatingSystem": "macOS 14 or later",
  "image": URL + "og.jpg", "screenshot": URL + "foliwren-mac-pdf-editor.webp", "sameAs": [REPO], "featureList": [f"{a}: {b}" for a, b in GROUPS] + ["Ask AI: questions about a PDF, answered with page numbers"],
  "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"}},
 {"@type": "WebSite", "name": "Foliwren", "url": URL},
 {"@type": "FAQPage", "mainEntity": [{"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": a}} for q, a in FAQ]}]}
page = f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{e(TITLE)}</title><meta name="description" content="{e(DESC)}"><link rel="canonical" href="{URL}">
<meta name="robots" content="index,follow,max-image-preview:large"><meta name="theme-color" content="#fbf7ef">
<link rel="icon" href="icon.svg" type="image/svg+xml"><link rel="apple-touch-icon" href="icon.png">
<meta property="og:type" content="website"><meta property="og:site_name" content="Foliwren"><meta property="og:title" content="{e(TITLE)}"><meta property="og:description" content="{e(DESC)}"><meta property="og:url" content="{URL}">
<meta property="og:image" content="{URL}og.jpg"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630"><meta property="og:image:alt" content="Foliwren on a Mac with a PDF open"><meta name="twitter:card" content="summary_large_image">
<script type="application/ld+json">{json.dumps(ld).replace("</", "<\\/")}</script>
<style>
:root{{--ink:#12332f;--soft:#4d6561;--teal:#0f766e;--paper:#fbf7ef;--line:#dcd8cb;--wren:#f7923a}}
*{{box-sizing:border-box;margin:0}}html{{scroll-behavior:smooth}}
body{{background:var(--paper);color:var(--ink);font:17px/1.55 -apple-system,BlinkMacSystemFont,"Segoe UI",system-ui,sans-serif;-webkit-font-smoothing:antialiased}}
.w{{max-width:1120px;margin:auto;padding:0 24px}}a{{color:var(--teal)}}
h1,h2{{font-family:ui-serif,"New York",Georgia,serif;font-weight:700;letter-spacing:-.02em;line-height:1.06;text-wrap:balance}}
h1{{font-size:clamp(42px,7vw,80px);max-width:12ch}}h2{{font-size:clamp(30px,4vw,46px)}}h3{{font-size:19px}}
header{{display:flex;align-items:center;gap:24px;padding:20px 0}}header a{{color:inherit;text-decoration:none}}.b{{display:flex;align-items:center;gap:10px;font-weight:650;margin-right:auto}}
.go{{display:inline-block;background:var(--teal);color:#fff;text-decoration:none;font-weight:600;padding:14px 24px;border-radius:99px;transition:background .15s,transform .1s}}.go:active{{transform:scale(.97)}}
@media(hover:hover){{.go:hover{{background:#0b5c56}}}}:focus-visible{{outline:3px solid var(--wren);outline-offset:3px;border-radius:8px}}
.hero{{padding:56px 0 48px;display:grid;grid-template-columns:1.25fr 1fr;gap:24px 56px;align-items:end}}.hero p{{font-size:20px;color:var(--soft);margin-bottom:24px}}.hero small{{display:block;margin-top:12px;color:var(--soft);font-size:15px}}
.shot{{background:radial-gradient(60% 90% at 12% 10%,#a9d6d0,transparent),radial-gradient(60% 90% at 92% 90%,#ffd3a6,transparent),#efe9db;border-radius:28px;padding:clamp(12px,4vw,56px)}}
.shot img{{display:block;width:100%;height:auto;border-radius:14px;box-shadow:0 24px 60px #12332f33}}
section{{padding:104px 0 0}}dl{{margin-top:36px}}dl div{{display:grid;grid-template-columns:1fr 2fr;gap:8px 56px;padding:22px 0;border-top:1px solid var(--line)}}dt{{font-weight:650;font-size:19px}}dd{{color:var(--soft)}}
.ask{{background:var(--ink);color:#eaf4f1;border-radius:28px;padding:clamp(28px,6vw,72px);display:grid;grid-template-columns:1fr 1fr;gap:32px 64px;margin-top:104px}}.ask p{{color:#b9d2cc}}.ask p+p{{margin-top:14px}}.ask b{{color:#fff}}
details{{border-top:1px solid var(--line);padding:18px 0}}summary{{font-weight:600;font-size:18px;cursor:pointer}}details p{{color:var(--soft);margin-top:10px;max-width:70ch}}.faq{{margin-top:36px}}
.end{{text-align:center}}.end h2{{margin-bottom:28px}}footer{{margin-top:104px;border-top:1px solid var(--line);padding:28px 0;color:var(--soft);font-size:15px}}
@media(max-width:760px){{.hero,.ask,dl div{{grid-template-columns:1fr}}.hero{{padding-top:28px}}section{{padding-top:72px}}.ask{{margin-top:72px}}header .l{{display:none}}}}
@media(prefers-reduced-motion:reduce){{*{{transition:none!important;scroll-behavior:auto!important}}}}
</style></head><body><div class="w">
<header><a class="b" href="#"><img src="icon.svg" width="36" height="36" alt="">Foliwren</a><a class="l" href="#features">Features</a><a class="l" href="#ask">Ask AI</a><a class="l" href="#faq">Questions</a><a href="{REPO}">GitHub</a></header>
<main><div class="hero"><h1>The free PDF editor for Mac</h1><div><p>Sign, mark up, organize, redact and read scans. Your files stay on your Mac.</p><a class="go" href="{GET}">Get it on GitHub</a><small>Free, with no account. macOS 14 or later. For now you build it yourself with Xcode; a ready-made download is planned.</small></div></div>
<div class="shot"><img src="foliwren-mac-pdf-editor.webp" width="1280" height="820" fetchpriority="high" alt="Foliwren with a project plan open, page thumbnails on the left and an AI summary with page links on the right"></div>
<section id="features"><h2>Everything you do with a PDF</h2><dl>{"".join(f"<div><dt>{e(a)}</dt><dd>{e(b)}</dd></div>" for a, b in GROUPS)}</dl></section>
<div class="ask" id="ask"><h2>Ask your PDF a question</h2><div><p>Get a summary, find a date or have a page explained. <b>Answers link to the page they came from</b>, so you can check them.</p><p>Use Apple Intelligence or Ollama and nothing leaves your Mac. Or bring your own key for Claude or an OpenAI-compatible service.</p></div></div>
<section id="faq"><h2>Questions</h2><div class="faq">{"".join(f"<details{' open' if i == 0 else ''}><summary>{e(q)}</summary><p>{e(a)}</p></details>" for i, (q, a) in enumerate(FAQ))}</div></section>
<section class="end"><h2>Open your next PDF in Foliwren</h2><a class="go" href="{GET}">Get it on GitHub</a></section></main>
<footer>Foliwren is an independent app. Adobe and Acrobat are trademarks of Adobe. Mac and Apple Intelligence are trademarks of Apple Inc.</footer>
</div></body></html>
"""
llms = f"# Foliwren\n\n> {DESC}\n\nFoliwren is a native Mac app (macOS 14 or later). Price: free.\n\n## Features\n\n" + "".join(f"- {a}: {b}\n" for a, b in GROUPS) + "- Ask AI: answers questions about a PDF with page numbers, using Apple Intelligence, Ollama, Claude or an OpenAI-compatible service.\n\n## Questions\n\n" + "".join(f"### {q}\n\n{a}\n\n" for q, a in FAQ) + f"## Links\n\n- [Website]({URL})\n- [Build and install]({GET})\n- [Source code]({REPO})\n"
for name, text in {"index.html": page, "llms.txt": llms, "robots.txt": f"User-agent: *\nAllow: /\n\nSitemap: {URL}sitemap.xml\n",
 "sitemap.xml": f'<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"><url><loc>{URL}</loc></url></urlset>\n'}.items():
    open(__file__.rsplit("/", 1)[0] + "/" + name, "w").write(text)
assert 50 <= len(DESC) <= 165 and len(TITLE) <= 60, (len(DESC), len(TITLE))
