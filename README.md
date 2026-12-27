# Flutlicht

Natives 3D-Fußballspiel für macOS (Swift, SceneKit, SwiftUI, GameController). Alle Vereine, Spieler und Werbebanden sind erfunden.

![Spielszene](docs/spiel.jpg)
![Einwurf](docs/einwurf.jpg)

    ./build.sh run                      # bauen und starten (build/Flutlicht.app)
    python3 tools/make_audio.py         # fehlende Sprach- und Tondateien erzeugen (braucht ffmpeg, Qwen3-TTS und Stable Audio; Adressen über TTS_URL und SFX_URL)
    swift build -c release --product SimCheck && .build/release/SimCheck 60 1        # 60 Partien Computer gegen Computer prüfen
    .build/release/SimCheck 60 1 fuzz   # dasselbe mit zufälligen Spielereingaben

| Ordner | Inhalt |
|---|---|
| `Sources/MatchCore` | Spielregeln, Ballphysik, KI. Ohne Grafik, daher separat testbar |
| `Sources/Flutlicht` | Stadion, Figuren, Kamera, HUD, Eingabe, Ton |
| `Sources/SimCheck` | Prüfprogramm für Regeln und Balance |
| `Assets/audio` | erzeugte Sprach- und Tondateien |

Bildtest: `build/Flutlicht.app/Contents/MacOS/Flutlicht --shot bild.png --scene solo|watch|goal|dive|corner|end|menu --at 20 --seed 3`
Controller-Diagnose: dasselbe Programm mit `--pads`. Sprecher-Protokoll: `--log-voice`.

Der Kommentator ist eine KI-generierte Stimme (Qwen3-TTS, Stimme `daniel`), Geräusche und Musik stammen aus Stable Audio 3.
