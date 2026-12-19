# DictBund icon sources

- `icon-simplified.png`: the app icon as drawn (Zack, 2026-12-19). The app uses it flipped left to right, so the stack rises to the right like "/".
- `about-detailed.png`: the decorative version, shown on the About page (`assets/about.webp`), not flipped.

Regenerate every icon (Android adaptive, legacy and round, launch screen, Windows `.ico`, `assets/icon.png` for Linux and the tray):

```bash
python3 -I tools/branding/make_subject.py tools/branding/icon-simplified.png /tmp/subject.png flip
python3 -I tools/branding/gen_icons.py . /tmp/subject.png
```

The adaptive foreground keeps the books inside the 66dp safe circle, on a white background layer. macOS icons were not regenerated (no macOS build here).
