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

Bildtest: `build/Flutlicht.app/Contents/MacOS/Flutlicht --shot bild.png --scene solo|watch|goal|dive|corner|end|menu --at 20 --seed 3` (Bewegungen: `--closeup --frames 8 --step 0.08`, weitere Szenen `slide|header|shot|card|second|red|penalty`, `--human` für die Sicht des Spielers)
Controller-Diagnose: dasselbe Programm mit `--pads`. Sprecher-Protokoll: `--log-voice`.

Der Kommentator ist eine KI-generierte Stimme (Qwen3-TTS, Stimme `daniel`), Geräusche und Musik stammen aus Stable Audio 3.

## Karten und Elfmeter

- Fouls werden je nach Härte mit Gelb, Gelb-Rot oder Rot bestraft. Wer vom Platz fliegt, fehlt bis zum Schluss.
- Elfmeter schießen: Stick bewegt den Zielkreis, Schuss halten lädt die Kraft, loslassen startet den Anlauf. Ab etwa 75 % Kraft wird es ungenau.
- Elfmeter halten: Stick beim Schuss nach links oder rechts halten. Ohne Eingabe bleibt der Torwart in der Mitte.
- Zwischenszenen überspringen: Pass oder Schuss drücken.

## Fertige App von GitHub

Jeder Push auf `main` wird auf GitHub gebaut und getestet. Unter *Actions* den neuesten Lauf öffnen und unten `Flutlicht-macOS` laden (GitHub-Anmeldung nötig).
Mit einem Tag wie `v0.2` entsteht zusätzlich ein Release zum Herunterladen für alle.
Die App ist nicht bei Apple beglaubigt. Beim ersten Start blockiert macOS sie deshalb: danach unter *Systemeinstellungen → Datenschutz & Sicherheit* auf „Dennoch öffnen“ klicken.
