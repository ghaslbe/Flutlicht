#!/usr/bin/env python3
"""Erzeugt Kommentator (Qwen3-TTS) und Stadionsound (Stable Audio) in Assets/audio.
Vorhandene Dateien werden übersprungen; zum Neuerzeugen einzelne Dateien löschen.
Server über TTS_URL / SFX_URL änderbar."""
import base64, json, os, re, subprocess, tempfile, threading, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Assets/audio"
TTS = os.environ.get("TTS_URL", "http://127.0.0.1:8199/generate")
SFX = os.environ.get("SFX_URL", "http://127.0.0.1:8177/generate")
VOICE = "daniel"

LINES = {
    "goal": ["Tor! Tor! Was für ein Treffer!", "Und der ist drin! Tor!", "Drin! Das Stadion steht Kopf!", "Da zappelt der Ball im Netz! Tor!", "Den schaut er sich heute Abend noch dreimal an! Tor!", "Tor! Genau dafür kauft man sich eine Dauerkarte!"],
    "owngoal": ["Oh nein, das ist ein Eigentor!"],
    "save": ["Stark gehalten!", "Der Torwart ist zur Stelle!", "Was für eine Parade!", "Da ist der Keeper unten!", "Glänzend reagiert vom Torwart!", "Der hat heute Kleber an den Handschuhen!", "An dem kommt nicht mal die Post vorbei!"],
    "miss": ["Knapp vorbei!", "Da fehlte nicht viel!", "Der geht am Tor vorbei.", "Das war die Chance!", "Schade, der war nicht genau genug.", "Da war mehr Wille als Zielwasser dabei."],
    "post": ["Aluminium! Was für ein Pech!", "An den Pfosten! Das gibt es doch nicht!", "Da rettet das Gestänge!"],
    "corner": ["Es gibt Ecke.", "Eckball. Jetzt wird es gefährlich.", "Die nächste Ecke."],
    "freekick": ["Der Schiedsrichter pfeift. Freistoß.", "Das war ein Foul.", "Zu hart eingestiegen. Freistoß!", "Ball gespielt. Also fast.", "Da hat er den Ball mit dem Schienbein verwechselt."],
    "penalty": ["Elfmeter! Der Schiedsrichter zeigt auf den Punkt!", "Foul im Strafraum! Es gibt Elfmeter!"],
    "halftime": ["Halbzeit. Durchatmen für beide Mannschaften.", "Und damit geht es in die Kabinen.", "Halbzeit. Zeit für eine Bratwurst."],
    "fulltime": ["Schluss, aus, das Spiel ist vorbei!", "Und da ist der Abpfiff!"],
    "tackle": ["Sauber dazwischen gegangen.", "Starker Zweikampf!", "Ballgewinn.", "Da hat er ihm ganz höflich den Ball abgenommen.", "Ball weg, Laune weg."],
    "sitter": ["Den kriegt ja meine Oma rein!", "Den hätte meine Oma mit dem Rollator gemacht!", "Wie kann man den denn nicht machen?", "Kleiner Tipp: Das Tor ist das große Ding mit dem Netz.", "Aus der Entfernung trifft sogar der Platzwart!"],
    "wild": ["Den Ball holt jetzt jemand vom Parkplatz.", "Der war wohl für die Leute in der letzten Reihe.", "Da hat einer auf das Flutlicht gezielt.", "Alle Vögel über dem Stadion bitte in Deckung!", "Das gibt drei Punkte. Leider nur beim Rugby."],
    "badpass": ["Was für ein schlechter Pass!", "Der Pass kam an. Nur leider beim Gegner.", "Wem wollte er den denn geben?", "Das war ein Geschenk. Mit Schleife!", "Ohne Brille wird das heute schwierig.", "So passt man in der Kreisliga. Nach dem dritten Bier.", "Da haben sich zwei überhaupt nicht verstanden."],
    "blowout": ["Das wird langsam peinlich für die anderen.", "Vielleicht sollte man den Gegner auch mal mitspielen lassen."],
    "bored": ["Falls Sie Kaffee holen wollen: Jetzt wäre der Moment.", "Der Rasen sieht heute übrigens hervorragend aus.", "Taktisch hochinteressant. Das sagt man, wenn nichts passiert.", "Meine Oma ist gerade eingeschlafen. Und die ist Fan!"],
}
SOUNDS = {  # Name: (Prompt, Sekunden, Modell, Seed, Art)
    "crowd": ("constant murmur of a large football stadium crowd during a match, tens of thousands of fans, steady ambience, live field recording, no music", 40, "sm-sfx", 21, "loop"),
    "chant": ("football ultras chanting and clapping rhythmically with a big drum in a stadium, distant, live field recording", 40, "sm-sfx", 5, "loop"),
    "roar": ("football stadium crowd erupts in a huge goal celebration cheer, 50000 fans roaring, live stadium recording", 8, "sm-sfx", 11, "shot"),
    "groan": ("large stadium crowd disappointed ooooh reaction after a near miss, live recording", 4, "sm-sfx", 8, "shot"),
    "applause": ("stadium crowd applauding and cheering a good save, live recording", 5, "sm-sfx", 3, "shot"),
    "kick": ("single powerful soccer ball kick, close microphone, one hit, dry", 2, "sm-sfx", 4, "hit"),
    "pass": ("single soft soccer ball pass with the foot, close microphone, one hit, dry", 2, "sm-sfx", 9, "hit"),
    "whistle": ("one short referee whistle blow, football match, outdoors", 2, "sm-sfx", 6, "hit"),
    "whistle_long": ("one long referee whistle blow, end of football match", 3, "sm-sfx", 6, "hit"),
    "post": ("football hitting the metal goal post, one loud metallic clang", 2, "sm-sfx", 7, "hit"),
    "menu": ("energetic modern electronic sports broadcast theme, driving drums, uplifting synth, instrumental, 124 bpm", 60, "medium", 27, "loop"),
}

def slug(s):
    s = s.lower().replace("ä", "ae").replace("ö", "oe").replace("ü", "ue").replace("ß", "ss")
    return re.sub(r"[^a-z0-9]+", "_", s).strip("_")

def post(url, body):
    r = urllib.request.Request(url, json.dumps(body).encode(), {"Content-Type": "application/json"})
    with urllib.request.urlopen(r, timeout=300) as f:
        return json.load(f)

def convert(data, out, af, extra=()):
    with tempfile.TemporaryDirectory() as d:
        src = Path(d) / "in.wav"; src.write_bytes(data)
        tmp = out.with_name("." + out.name)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(src), "-filter_complex", af, "-ar", "44100", *extra, str(tmp)], check=True)
        tmp.rename(out)

def speech():
    src = (ROOT / "Sources/MatchCore/Model.swift").read_text()
    teams = re.findall(r'\.init\(name: "([^"]+)"', src)
    names = [n for block in re.findall(r"players: \[(.+?)\]\)", src) for n in re.findall(r'"([^"]+)"', block)]
    assert len(teams) == 5 and len(names) == 55
    jobs = [(f"{k}_{i}", t, 1.1) for k, v in LINES.items() for i, t in enumerate(v)]
    for t in teams:
        said = t.replace("09", "null neun").replace("FC", "Eff Zeh").replace("SV", "Sportverein")
        jobs += [(f"home_{slug(t)}", f"Herzlich willkommen zum Flutlichtspiel! {said} empfängt heute", 1.05), (f"away_{slug(t)}", f"{said}!", 1.05)]
    jobs += [(f"scorer_{slug(n)}", f"Torschütze: {n}!", 1.05) for n in names]
    jobs += [(f"name_{slug(n)}", f"{n}.", 1.1) for n in names]
    for name, text, speed in jobs:
        out = OUT / f"{name}.m4a"
        if out.exists(): continue
        try:
            r = post(TTS, {"text": text, "voice": VOICE, "speed": speed, "json": True, "nbest": 2 if name.startswith(("name_", "scorer_")) else 3})
            convert(base64.b64decode(r["audio_base64"]), out, "silenceremove=start_periods=1:start_threshold=-45dB,loudnorm=I=-16:TP=-1.5", ["-ac", "1", "-c:a", "aac", "-b:a", "96k"])
            print("ok", name, r["seconds"], "WARNUNG " + json.dumps(r["warnings"], ensure_ascii=False) if r["warnings"] else "", flush=True)
        except Exception as e: print("FEHLER", name, e, flush=True)

def sounds():
    for name, (prompt, sec, model, seed, kind) in SOUNDS.items():
        out = OUT / f"{name}.{'caf' if kind == 'loop' else 'm4a'}"
        if out.exists(): continue
        try:
            r = post(SFX, {"prompt": prompt, "seconds": sec, "model": model, "seed": seed})
            if kind == "loop":   # Ende in den Anfang überblenden, damit die Schleife nahtlos ist
                x = 3
                af = (f"asplit[a][b];[a]atrim=0:{x},asetpts=PTS-STARTPTS[s];[b]atrim={x}:{sec - 0.5},asetpts=PTS-STARTPTS[r];"
                      f"[r][s]acrossfade=d={x}:c1=qsin:c2=qsin,loudnorm=I=-18:TP=-2")
                args = ["-c:a", "alac"]
            elif kind == "hit":
                af, args = "silenceremove=start_periods=1:start_threshold=-28dB,alimiter=limit=0.9", ["-ac", "1", "-c:a", "aac", "-b:a", "128k"]
            else:
                af, args = f"afade=t=out:st={sec * 0.65}:d={sec * 0.35},loudnorm=I=-14:TP=-1.5", ["-ac", "1", "-c:a", "aac", "-b:a", "128k"]
            convert(base64.b64decode(r["audio_base64"]), out, af, args)
            print("ok", name, flush=True)
        except Exception as e: print("FEHLER", name, e, flush=True)

a, b = threading.Thread(target=speech), threading.Thread(target=sounds)
a.start(); b.start(); a.join(); b.join()
print("fertig:", len([p for p in OUT.iterdir() if not p.name.startswith(".")]), "Dateien")
