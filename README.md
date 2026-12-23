<img src="site/icon.svg" width="96" alt="">

# Foliwren

A free, native PDF editor for Mac. Sign, mark up, organize, redact, OCR, protect, compress and export PDFs, and ask AI about them on-device or with your own key. No account.

![Foliwren with a PDF open](site/foliwren-mac-pdf-editor.webp)

## Build

Needs macOS 14 or later, and Xcode 26 or later for the Liquid Glass design.

```bash
./build.sh --open
```

`./build.sh --test` runs the self-test. `./build.sh --install` installs the app.

## Ask AI

Apple Intelligence and [Ollama](https://ollama.com) run on your Mac. Claude and OpenAI-compatible services use your own API key, which is kept in the Keychain. Those services receive text from the PDF when you ask a question.

## Limits

Foliwren does not change existing text in a PDF, request signatures from others or add certificate-based signatures.

## Website

`site/` is static. Edit and run `site/build.py` to regenerate it, commit, then publish with `git subtree push --prefix site origin gh-pages`.
