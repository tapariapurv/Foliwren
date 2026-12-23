"""Writes index.html, llms.txt, sitemap.xml and robots.txt. Change URL here when the site gets its own domain."""
import html, json, os
URL = "https://tapariapurv.github.io/Foliwren/"
REPO = "https://github.com/tapariapurv/Foliwren"
WIN = REPO + "/releases/latest/download/Foliwren-Setup.exe"
GET = REPO + "#build"  # switch to /releases/latest, and the labels to "Download for Mac", once a notarized build is released
TITLE = "Foliwren: free PDF editor for Windows and Mac"
DESC = "Sign, comment on, organize, redact, OCR and compress PDFs on Windows and Mac. Ask AI on-device or with your own key. Free, with no account or subscription."
GROUPS = [
 ("Mark up and sign", "Highlight, underline, draw, and add comments, replies, text and shapes. Fill in forms. Sign by drawing, typing or importing an image. Add stamps and watermarks, or crop pages."),
 ("Organize pages", "Drag to reorder. Rotate, insert, duplicate, extract, delete, split and combine files."),
 ("Read scans", "Turn scanned pages into text you can search and copy. Recognition runs on your computer."),
 ("Protect", "Remove content for good with redaction, add or remove a password, and flatten markup."),
 ("Export", "Save as Word, plain text or images, make big files smaller, or have a page read aloud."),
]
FAQ = [
 ("Is Foliwren really free?", "Yes. Every feature is free. There is no account, trial, subscription, watermark on your files or page limit. If you connect an online AI model with your own key, that provider may charge you for its use."),
 ("Is Foliwren an alternative to Adobe Acrobat?", "For many everyday jobs, yes: viewing, commenting, signing, organizing, OCR, redaction, passwords and export. You can also ask someone to sign by email. It does not change existing text inside a PDF, track who has signed or add certificate-based signatures. Foliwren is an independent app and is not affiliated with Adobe."),
 ("Do my PDFs get uploaded?", "No. Editing, OCR and export happen on your computer. Ask AI also stays there with Ollama, or with Apple Intelligence on a Mac. If you choose an online model, text from your PDF is sent to that provider when you ask a question, and the app tells you so. The app also asks GitHub whether there is a newer version; you can turn that off in Settings."),
 ("Which AI models work with Ask AI?", "Ollama runs on your computer, and so does Apple Intelligence on a Mac. You can also use your own API key for Claude or for any OpenAI-compatible service. Your key is kept in the macOS Keychain, or encrypted by Windows."),
 ("Can Foliwren make a scanned PDF searchable?", "Yes. Choose Recognize Text (OCR) in All tools. Foliwren finds the text on each scanned page, on your computer, so that you can search and copy it."),
 ("Does Foliwren work on Windows?", "Yes, on 64-bit Windows 10 and 11. Download the installer and open it. The installer is not signed yet, so Windows may show a warning the first time: choose More info, then Run anyway. Text recognition on Windows reads English."),
 ("Which Macs does it run on?", "Any Mac with macOS 14 Sonoma or later. The Liquid Glass design needs macOS 26 or later; earlier versions use standard Mac materials. Apple Intelligence needs a supported Mac."),
]
e = html.escape
ld = {"@context": "https://schema.org", "@graph": [
 {"@type": "SoftwareApplication", "name": "Foliwren", "url": URL, "description": DESC, "applicationCategory": "BusinessApplication", "operatingSystem": "Windows 10, Windows 11, macOS 14 or later", "downloadUrl": WIN,
  "image": URL + "og.jpg", "screenshot": [URL + "foliwren-windows-pdf-editor.webp", URL + "foliwren-mac-pdf-editor.webp"], "sameAs": [REPO], "featureList": [f"{a}: {b}" for a, b in GROUPS] + ["Ask AI: questions about a PDF, answered with page numbers"],
  "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"}},
 {"@type": "WebSite", "name": "Foliwren", "url": URL},
 {"@type": "FAQPage", "mainEntity": [{"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": a}} for q, a in FAQ]}]}
DOCK = [("hl", "Highlight"), ("ul", "Underline"), ("st", "Strike out"), ("draw", "Draw"), ("sign", "Sign"), ("rd", "Redact"), ("er", "Eraser")]
page = open(os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + "/tools/site.html").read()
for k, v in {
    "TITLE": e(TITLE), "DESC": e(DESC), "URL": URL, "REPO": REPO, "GET": GET, "WIN": WIN, "WW": "1652", "WH": "1034", "SIZE": "3 MB",
    "LD": json.dumps(ld).replace("</", "<\\/"),
    "DOCK": "".join(f'<button data-t="{i}" title="{n}" aria-label="{n}"><svg class="i"><use href="#{i}"/></svg></button>' for i, n in DOCK),
    "FEATURES": "".join(f"<div><dt>{e(a)}</dt><dd>{e(b)}</dd></div>" for a, b in GROUPS),
    "FAQ": "".join(f"<details><summary>{e(q)}</summary><p>{e(a)}</p></details>" for q, a in FAQ),
}.items():
    page = page.replace(f"@@{k}@@", v)
assert "@@" not in page
llms = f"# Foliwren\n\n> {DESC}\n\nFoliwren runs on Windows 10 and 11 (64-bit) and as a native Mac app on macOS 14 or later. Price: free.\n\n## Features\n\n" + "".join(f"- {a}: {b}\n" for a, b in GROUPS) + "- Ask AI: answers questions about a PDF with page numbers, using Ollama, Apple Intelligence (Mac only), Claude or an OpenAI-compatible service.\n\n## Questions\n\n" + "".join(f"### {q}\n\n{a}\n\n" for q, a in FAQ) + f"## Links\n\n- [Website]({URL})\n- [Download for Windows]({WIN})\n- [Build for Mac]({GET})\n- [Source code]({REPO})\n"
for name, text in {"index.html": page, "llms.txt": llms, "robots.txt": f"User-agent: *\nAllow: /\n\nSitemap: {URL}sitemap.xml\n",
 "sitemap.xml": f'<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"><url><loc>{URL}</loc></url></urlset>\n'}.items():
    open(os.path.dirname(os.path.abspath(__file__)) + "/" + name, "w").write(text)
assert 50 <= len(DESC) <= 165 and len(TITLE) <= 60, (len(DESC), len(TITLE))
