# GameTranslator

A macOS app that **finds Japanese text on screen and translates it into Korean**. It works on any window, such as an iPad mirroring window or an emulator.
The translation is drawn over the original text, in place.
It only reads pixels on the screen. It never touches game files or memory.

> Early stage (0.3). The app's UI is in Korean, and it currently translates Japanese → Korean only.

## How it works

```
Capture the window (every 0.25 s)
  → If the pixels under an overlay changed since it was read (the next line of dialogue), remove that overlay right away
  → Quickly locate text regions (Vision text-rectangle detection, ~0.02 s)
  → Once the text regions stop changing (the line has finished typing out), run full OCR once (Apple Vision, whole window)
  → Group lines into blocks: dialogue / name plate / puzzle paragraph / menu item
     (furigana, button labels, noise in artwork and non-Japanese text are dropped)
  → ① Apple Translation: shown immediately
  → ② Local model (Ollama): replaces ① when it finishes (more accurate, slower)
  → Paint over the original text with its background color and write the translation on top (name plates too)
     The overlay is removed as soon as the text disappears or changes
  → Every block currently on screen is also listed in the app, next to the original
```

| Part | File | Uses |
|---|---|---|
| Window capture | `Capture.swift` | ScreenCaptureKit |
| Finding and reading text lines | `OCR.swift` | Vision (built into macOS) |
| Fast change detection | `Motion.swift` | Vision text-rectangle detection, small grayscale thumbnail comparison |
| Grouping lines into blocks | `TextLayout.swift` | Rules on glyph size, line spacing and position |
| Translation engines | `Translators.swift` | Translation framework (built into macOS), Ollama |
| Glossary | `Glossary.swift` | `~/.game-translator/glossary.json` |
| Pipeline | `Pipeline.swift` | — |
| Settings and log | `Storage.swift` | UserDefaults, `~/.game-translator/log.jsonl` |
| Overlay on the original text | `OverlayPanel.swift` | Click-through transparent window (NSPanel) kept right above the captured window |
| App window and subtitle bar | `ContentView.swift`, `RegionPicker.swift`, `SubtitlePanel.swift` | SwiftUI, NSPanel |

## Requirements

- Apple silicon Mac, macOS 26 or later
- Translation languages: System Settings → General → Language & Region → Translation Languages → Japanese and Korean
- (Optional, recommended) [Ollama](https://ollama.com) with the translation model [Hy-MT2](https://huggingface.co/tencent/Hy-MT2-7B-GGUF) (Tencent, Apache-2.0)
  ```bash
  ollama pull hf.co/tencent/Hy-MT2-7B-GGUF:Q4_K_M   # ~4.6 GB, accurate
  ```
  For something lighter, use the 1.8B model (~1.1 GB, faster but less accurate) and register it as described in `models/Hy-MT2-1.8B.Modelfile`.

## Build and run

```bash
scripts/build_app.sh
open build/GameTranslator.app
```

On first launch macOS asks for **Screen Recording** permission. Allow it in System Settings → Privacy & Security → Screen & System Audio Recording, then reopen the app.

You can also test text detection and translation on a single image, without the app window:

```bash
build/GameTranslator --image shot.png                        # print detected blocks and both translations
build/GameTranslator --image shot.png --render covered.png   # draw the app's overlay onto the image and save it
```

The build is ad-hoc signed, so **every rebuild drops the Screen Recording permission**: the signature is a hash of the binary and changes on each build. Remove GameTranslator from the list with the − button and allow it again.

## Using it with iPad games (wireless)

The Mac's built-in AirPlay receiver blocks other apps from capturing the mirrored screen (it is captured as black), so it can't be used.
Instead, use the open-source AirPlay receiver [UxPlay](https://github.com/FDH2/UxPlay) (GPLv3, a separate program).

1. Build UxPlay (once):
   ```bash
   brew install libplist gstreamer
   git clone https://github.com/FDH2/UxPlay.git && cd UxPlay
   cmake -S . -B build && cmake --build build
   ```
2. Run UxPlay. The first run takes about a minute while GStreamer scans its plugins.
   ```bash
   ./build/uxplay -n GameMirror -nh -vsync no -vs "osxvideosink force-aspect-ratio=true"
   ```
3. Connect the iPad to **the same Wi-Fi as the Mac**, then choose Control Center → Screen Mirroring → **GameMirror**.
4. In GameTranslator, pick the `uxplay` window and press Start (시작). Play on the iPad as usual; the translation appears over the original text in the uxplay window on the Mac.
   You can switch to a subtitle bar instead under "번역 보여주기" (display mode).

With "auto start when the chosen window appears" (고른 창이 뜨면 자동으로 시작) turned on, you only need to keep the app open and start mirroring on the iPad next time.

To stop, end mirroring on the iPad. Don't close the uxplay window on the Mac: after that, UxPlay can no longer show a new mirroring window until it is restarted.

A wired setup (USB-C + QuickTime's iPad screen window) works the same way.

## Glossary

The glossary pins words that are easy to get wrong without context, such as character names and titles. If OCR keeps misreading a name (for example, reading dakuten 'バ' as handakuten 'パ'), add the misread form too. Create `~/.game-translator/glossary.json` for each game; see `examples/glossary.example.json` for the format.

```json
{ "先生": "선생님" }
```

For Apple Translation, matching words are replaced in the source text before translating. For Hy-MT2, the entries are passed in the model's officially supported terminology format. Speaker names on name plates are translated through the glossary too.

## Translation log

Each translation is appended to `~/.game-translator/log.jsonl`: what was read and how it was translated. When a translation looks wrong, this tells you whether OCR was wrong (`ja`) or the translation was wrong (`quick` / `refined`).

## Kept out of this repository

Game screenshots, collections of dialogue and translations, per-game glossaries and translation logs contain the game publisher's copyrighted material, so they are never committed.

## Roadmap

Planned improvements are listed in [ROADMAP.md](ROADMAP.md) (in Korean).

## License

The code in this repository is under the [MIT License](LICENSE).

The programs and models it works with are installed separately and are not included in this repository.

| Name | License | How it is used |
|---|---|---|
| [UxPlay](https://github.com/FDH2/UxPlay) | GPLv3 | Run as a separate program (no code is combined) |
| [Hy-MT2](https://huggingface.co/tencent/Hy-MT2-7B) (Tencent) | Apache-2.0 | Run through Ollama |
| [Ollama](https://github.com/ollama/ollama) | MIT | Separate program |

This app only reads the text shown on screen and translates it; it does not modify game files or memory. No copyrighted game material (screenshots, dialogue, names, logos) is included in this repository.
