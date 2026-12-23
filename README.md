<img src="site/icon.svg" width="96" alt="">

# Foliwren

A free PDF editor for Windows and Mac. Sign, comment on, organize, redact, OCR, protect, compress and export PDFs, and ask AI about them on-device or with your own key. No account.

![Foliwren on Windows with a PDF open](site/foliwren-windows-pdf-editor.webp)

## Windows

[Download the installer](https://github.com/tapariapurv/Foliwren/releases/latest/download/Foliwren-Setup.exe) for 64-bit Windows 10 or 11. It is not signed yet, so Windows may warn you the first time: choose More info, then Run anyway.

The source is in `windows/`. To run it: `npm ci`, then `npm start`. `npm test` runs the self-test and `npm run dist` makes the installer. GitHub Actions builds and tests it on Windows after every change.

<a id="build"></a>

## Mac

![Foliwren on a Mac](site/foliwren-mac-pdf-editor.webp)

Needs macOS 14 or later, and Xcode 26 or later for the Liquid Glass design.

```bash
./build.sh --open
```

`./build.sh --test` runs the self-test. `./build.sh --install` installs the app. `./build.sh --dmg` makes `dist/Foliwren.dmg` to share, for Apple silicon and Intel.

## Ask AI

[Ollama](https://ollama.com) runs on your computer, and so does Apple Intelligence on a Mac. Claude and OpenAI-compatible services use your own API key, which is kept in the Keychain, or encrypted by Windows. Those services receive text from the PDF when you ask a question.

## Limits

Foliwren does not change existing text in a PDF or add certificate-based signatures. Requests to sign go out by email, and it does not track who has signed. On Windows, text recognition reads English. The Mac app includes a Quick Look extension, but macOS currently keeps its own viewer for PDFs.

## Website

`site/` is static. Edit `tools/site.html` or `site/build.py`, run `python3 site/build.py`, commit, then publish with `git subtree push --prefix site origin gh-pages`.

## License

[MIT](LICENSE)
