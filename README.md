<img src="site/icon.svg" width="96" alt="">

# Foliwren

A free, native PDF editor for Mac. Sign, mark up, organize, redact, OCR, protect, compress and export PDFs, and ask AI about them on-device or with your own key. No account.

![Foliwren with a PDF open](site/foliwren-mac-pdf-editor.webp)

## Build

Needs macOS 14 or later, and Xcode 26 or later for the Liquid Glass design.

```bash
./build.sh --open
```

`./build.sh --test` runs the self-test. `./build.sh --install` installs the app. `./build.sh --dmg` makes `dist/Foliwren.dmg` to share, for Apple silicon and Intel.

## Ask AI

Apple Intelligence and [Ollama](https://ollama.com) run on your Mac. Claude and OpenAI-compatible services use your own API key, which is kept in the Keychain. Those services receive text from the PDF when you ask a question.

## Limits

Foliwren does not change existing text in a PDF, request signatures from others or add certificate-based signatures. It includes a Quick Look extension, but macOS currently keeps its own viewer for PDFs.

## Website

`site/` is static. Edit `tools/site.html` or `site/build.py`, run `python3 site/build.py`, commit, then publish with `git subtree push --prefix site origin gh-pages`.

## License

[MIT](LICENSE)
