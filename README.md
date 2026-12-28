# Flutlicht

![Flutlicht: Fußball mit großer Klappe](docs/titel.jpg)

Natives 3D-Fußballspiel für macOS (Swift, SceneKit, SwiftUI, GameController). Alle Vereine, Spieler und Werbebanden sind erfunden.

**Unterstützt PS4-Controller** (DualShock 4) mit Vibration. Ein oder zwei Spieler, spielbar auch mit der Tastatur.

![Tor im Spiel](docs/spiel.webp)

![Rote Karte und Elfmeter](docs/elfmeter.webp)

![Spielszene](docs/spiel.jpg)
![Einwurf](docs/einwurf.jpg)

    ./build.sh run                      # bauen und starten (build/Flutlicht.app)
    swift build -c release --product SimCheck && .build/release/SimCheck 60 1        # 60 Partien Computer gegen Computer prüfen
    .build/release/SimCheck 60 1 fuzz   # dasselbe mit zufälligen Spielereingaben

| Ordner | Inhalt |
|---|---|
| `Sources/MatchCore` | Spielregeln, Ballphysik, KI. Ohne Grafik, daher separat testbar |
| `Sources/Flutlicht` | Stadion, Figuren, Kamera, HUD, Eingabe, Ton |
| `Sources/SimCheck` | Prüfprogramm für Regeln und Balance |
| `Assets/audio` | alle Sprach- und Tondateien, fertig enthalten |
| `Assets/bilder` | Titelbild |

Bildtest: `build/Flutlicht.app/Contents/MacOS/Flutlicht --shot bild.png --scene solo|watch|goal|dive|corner|end|menu|title --at 20 --seed 3` (Bewegungen: `--closeup --frames 8 --step 0.08`, weitere Szenen `slide|header|shot|card|second|red|penalty`, `--human` für die Sicht des Spielers)
Filmsequenz: `--clip 15 --frames 125 --lead 3` speichert Einzelbilder mit fester Bildrate, daraus entstehen `docs/spiel.webp` und `docs/elfmeter.webp`.
Controller-Diagnose: dasselbe Programm mit `--pads`. Sprecher-Protokoll: `--log-voice`.

Der Kommentator ist eine KI-generierte Stimme (Qwen3-TTS, Stimme `daniel`), Geräusche und Musik stammen aus Stable Audio 3, das Titelbild aus FLUX.3 Klein.

## Steuerung

Der PS4-Controller funktioniert per Bluetooth oder USB. Für Bluetooth am Controller *Share* und die *PS-Taste* gedrückt halten, bis die Leuchte blinkt, dann in den Systemeinstellungen des Macs unter *Bluetooth* verbinden. Auch DualSense- und Xbox-Controller werden erkannt, bei Xbox zeigt das Spiel A B X Y an.

| Mit Ball · ohne Ball | PS4-Controller | Tastatur |
|---|---|---|
| Laufen | linker Stick / Steuerkreuz | WASD / Pfeile |
| Sprint | R1 / R2 | Shift |
| Pass · Spielerwechsel | ✕ | J / Leertaste |
| Schuss (halten) · Zweikampf | ○ | K |
| Flanke · Grätsche | □ | L |
| Steilpass · Torwart raus | △ | I |
| Mitspieler schicken · wechseln | L1 | Q |
| Doppelpass | L1 + ✕ | Q + J |
| Schlenzer | L1 + ○ | Q + K |
| Abschirmen · Stellen | L2 | E |
| Pause · Ton | Options · – | Esc · M |

Bei zwei Spielern reicht ein Controller, der andere spielt dann mit der Tastatur.

## Schießen

Das Heimteam spielt in beiden Halbzeiten nach rechts, einen Seitenwechsel gibt es nicht. In Tornähe (bis 42 m) geht die Schusstaste immer aufs gegnerische Tor, weiter weg wird sie zum Befreiungsschlag in Stickrichtung.

## Karten und Elfmeter

- Fouls werden je nach Härte mit Gelb, Gelb-Rot oder Rot bestraft. Wer vom Platz fliegt, fehlt bis zum Schluss.
- Elfmeter schießen: Stick bewegt den Zielkreis, Schuss halten lädt die Kraft, loslassen startet den Anlauf. Ab etwa 75 % Kraft wird es ungenau.
- Elfmeter halten: Stick beim Schuss nach links oder rechts halten. Ohne Eingabe bleibt der Torwart in der Mitte.
- Zwischenszenen überspringen: Pass oder Schuss drücken.

## Fertige App von GitHub

Jeder Push auf `main` wird auf GitHub gebaut und getestet. Unter *Actions* den neuesten Lauf öffnen und unten `Flutlicht-macOS` laden (GitHub-Anmeldung nötig).
Mit einem Tag wie `v0.3` entsteht zusätzlich ein Release zum Herunterladen für alle.
Die App ist nicht bei Apple beglaubigt. Beim ersten Start blockiert macOS sie deshalb: danach unter *Systemeinstellungen → Datenschutz & Sicherheit* auf „Dennoch öffnen“ klicken.
