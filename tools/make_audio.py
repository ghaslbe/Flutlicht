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
    "halftime": ["Halbzeit. Durchatmen für beide Mannschaften.", "Und damit geht es in die Kabinen.", "Halbzeit. Zeit für eine Bratwurst.", "Halbzeit. In der Kabine wird es jetzt laut."],
    "fulltime": ["Schluss, aus, das Spiel ist vorbei!", "Und da ist der Abpfiff!"],
    "tackle": ["Sauber dazwischen gegangen.", "Starker Zweikampf!", "Ballgewinn.", "Da hat er ihm ganz höflich den Ball abgenommen.", "Ball weg, Laune weg."],
    "sitter": ["Den kriegt ja meine Oma rein!", "Den hätte meine Oma mit dem Rollator gemacht!", "Wie kann man den denn nicht machen?", "Kleiner Tipp: Das Tor ist das große Ding mit dem Netz.", "Aus der Entfernung trifft sogar der Platzwart!"],
    "wild": ["Den Ball holt jetzt jemand vom Parkplatz.", "Der war wohl für die Leute in der letzten Reihe.", "Da hat einer auf das Flutlicht gezielt.", "Alle Vögel über dem Stadion bitte in Deckung!", "Das gibt drei Punkte. Leider nur beim Rugby."],
    "badpass": ["Was für ein schlechter Pass!", "Der Pass kam an. Nur leider beim Gegner.", "Wem wollte er den denn geben?", "Das war ein Geschenk. Mit Schleife!", "Ohne Brille wird das heute schwierig.", "So passt man in der Kreisliga. Nach dem dritten Bier.", "Da haben sich zwei überhaupt nicht verstanden."],
    "blowout": ["Das wird langsam peinlich für die anderen.", "Vielleicht sollte man den Gegner auch mal mitspielen lassen."],
    "bored": ["Falls Sie Kaffee holen wollen: Jetzt wäre der Moment.", "Der Rasen sieht heute übrigens hervorragend aus.", "Taktisch hochinteressant. Das sagt man, wenn nichts passiert.", "Meine Oma ist gerade eingeschlafen. Und die ist Fan!", "Der Platzwart hat mir gerade gewunken. Das war bisher der Höhepunkt.",],
    "wisdom": [
        "Das Runde muss ins Eckige. Klingt einfach, ist es aber nicht.",
        "Der Ball ist rund. Wäre er eckig, wäre es ein Würfel.",
        "Nach dem Spiel ist vor dem Spiel. Und währenddessen ist mittendrin.",
        "Ein Spiel dauert neunzig Minuten. Manche fühlen sich länger an.",
        "Wer vorne keine macht, kriegt sie hinten rein. Alte Bauernregel.",
        "Tore sind im Fußball durchaus von Vorteil.",
        "Wer nicht schießt, der nicht trifft. Wer schießt, manchmal auch nicht.",
        "Fußball ist einfach. Schwierig wird es erst mit dem Ball.",
        "Abseits erklärt man am besten nie. Dann bleibt der Abend friedlich.",
        "Die Tabelle lügt nicht. Aber manchmal tut sie weh.",
        "Man muss auch mal dahin gehen, wo es weh tut. Außer in die Stadionkantine.",
        "Geld schießt keine Tore. Aber es kauft Leute, die das können.",
        "Die Wahrheit liegt auf dem Platz. Meistens irgendwo im Mittelkreis.", "Elf Freunde müsst ihr sein. Oder wenigstens elf Leute, die sich den Ball zuspielen.", "Auswärts ist man zu Gast. Man sollte aber trotzdem nichts dalassen, vor allem keine Punkte.",],
    "roast": [
        "Den habe ich schon schneller laufen sehen. Zum Buffet.",
        "Der hat einen Bewegungsradius wie ein Bierdeckel.",
        "Der hat zwei linke Füße. Und beide sind müde.",
        "Der stoppt den Ball weiter, als andere ihn schießen.",
        "Heute mit der Dynamik eines Gartenzwergs.",
        "Der Ball ist nicht giftig. Man darf ihn ruhig berühren.",
        "Frisur sitzt. Der Rest leider auch.",
        "Der läuft, als hätte er noch den Kleiderbügel im Trikot.",
        "Seine Schuhe sind wirklich schön. Das war das Positive.",
        "Ein Umzugswagen wendet schneller.",
        "Der spielt heute unauffällig. Man könnte auch sagen: unsichtbar.",
        "Technisch erinnert mich das an meinen Schwager. Der ist Buchhalter.", "Der sucht noch seine Position. Vielleicht hilft ein Navi.", "Sein Gegenspieler hat ihm gerade seine Visitenkarte dagelassen.", "Der hat heute mehr Zeit am Boden verbracht als der Rasenmäher.",],
    "pregame": [
        "Die Bratwurst ist heiß, der Rasen ist kurz. Wir sind bereit!",
        "Beide Trainer versprechen Offensivfußball. Das haben sie letzte Woche auch gesagt.",
        "Ich habe ein gutes Gefühl. Das hatte ich allerdings beim letzten Null zu Null auch.",
        "Flutlicht an, Handy aus. Es geht los!",
        "Die Stimmung ist prächtig, und noch hat keiner einen Fehler gemacht.",
        "Meine Oma tippt übrigens auf viele Tore. Hören wir auf die Frau.",
    ],
    "secondhalf": [
        "Weiter geht es! Die Bratwurst ist verdaut.",
        "Die Seiten sind gewechselt, die Ausreden bleiben gleich.",
        "Zweite Halbzeit! Jetzt zählt es.",
    ],
    "after_goalless": [
        "Null zu null. Wer hier Eintritt bezahlt hat, tut mir leid.",
        "Keine Tore. Dafür hatten beide Torhüter saubere Trikots.",
    ],
    "after_draw": [
        "Unentschieden. Ein Ergebnis, mit dem keiner leben will und alle müssen.",
        "Ein Punkt für jeden. Gerecht, aber geteilt schmeckt die Bratwurst nur halb so gut.",
    ],
    "after_close": [
        "Am Ende war es ein Tor Unterschied. Mein Puls hat es gemerkt.",
        "Knapp gewonnen ist auch gewonnen. Fragen Sie die Verlierer!",
    ],
    "after_clear": [
        "Ein verdienter Sieg. Da gibt es keine zwei Meinungen, nur eine schlechte Laune.",
        "Das war deutlich. Der Verlierer möchte bitte über das Wetter sprechen.",
    ],
    "after_blowout": [
        "Das war kein Spiel, das war eine Führung durchs Museum. Der Gegner hat nur zugeschaut.",
        "Der Mannschaftsbus der Verlierer fährt heute besonders leise nach Hause.",
    ],
    "outro": [
        "Ich verabschiede mich. Kommen Sie gut nach Hause!",
        "Das war es von hier. Meine Oma sagt: Tschüss!",
        "Danke fürs Zuhören. Und denken Sie daran: Nach dem Spiel ist vor dem Spiel.",
    ],
    "trivia": [
        "Wussten Sie, dass ein Feldspieler pro Partie im Schnitt etwa zehn Kilometer läuft?",
        "Wussten Sie, dass man beim Einwurf nicht im Abseits stehen kann?",
        "Wussten Sie, dass ein direkt ins gegnerische Tor geworfener Einwurf nicht zählt? Es gibt dann Abstoß.",
        "Wussten Sie, dass ein Tor sieben Meter zweiunddreißig breit ist? Und trotzdem schießen so viele daneben.",
        "Wussten Sie, dass Gelbe und Rote Karten erst seit der Weltmeisterschaft neunzehnhundertsiebzig gezeigt werden?",
        "Wussten Sie, dass ein scharf geschossener Elfmeter in weniger als einer halben Sekunde im Tor ist?",
        "Wussten Sie, dass Torhüter früher den Ball nach einem Rückpass in die Hand nehmen durften? Erst neunzehnhundertzweiundneunzig wurde das verboten.",
    ],
    "early": [
        "Beide Mannschaften tasten sich noch ab. Wichtig ist jetzt, hinten kompakt zu stehen.",
        "In der Anfangsphase geht es vor allem um Sicherheit und einfache Pässe.",
    ],
    "possession": [
        "Eine Mannschaft hat hier klar mehr vom Ball. Die andere lauert auf Konter.",
        "Viel Ballbesitz auf einer Seite. Jetzt müssen daraus aber auch Chancen entstehen.",
    ],
    "noluck": [
        "Chancen sind genug da. Es fehlt nur noch der letzte, saubere Abschluss.",
        "So viele Schüsse, und noch immer kein Tor. Heute stehen die Torhüter im Mittelpunkt.",
    ],
    "tired": [
        "Man sieht, die Beine werden schwer. Jetzt lieber den Ball laufen lassen.",
        "Er hat viel investiert. Ein paar Meter weniger Sprint würden ihm jetzt guttun.",
    ],
    "lateclose": [
        "Schlussphase, und es ist noch alles drin. Jetzt zählt jeder Ball.",
        "Jetzt bloß keinen leichten Ballverlust mehr. Ein Fehler kann hier alles entscheiden.",
    ],
    "latelead": [
        "Die Führung ist komfortabel. Jetzt heißt es: Ruhe bewahren und die Zeit herunterspielen.",
    ],
    "insight": [
        "Über die Flügel ist viel Platz. Eine gute Flanke könnte hier den Unterschied machen.",
        "Der Doppelpass ist gegen so eine enge Abwehr oft das beste Mittel.",
        "Wichtig ist der Blick vor der Ballannahme. Dann weiß man schon, wohin der nächste Pass geht.",
        "Gute Verteidiger grätschen selten. Sie stehen einfach vorher richtig.",
        "Wer hoch presst, braucht hinten Tempo. Sonst reicht ein einziger Steilpass.",
    ],
    "equalizer": [
        "Der Ausgleich! Jetzt geht alles wieder von vorne los.",
    ],
    "leadgoal": [
        "Die Führung! Jetzt muss der Gegner aufmachen.",
    ],
    "yellow": [
        "Gelb! Da gibt es nichts zu diskutieren.",
        "Der Schiedsrichter greift zur Brusttasche. Gelbe Karte!",
        "Gelb. Die Farbe passt gar nicht zum Trikot.",
        "Verwarnung! Jetzt muss er aufpassen, sonst ist er bald früher unter der Dusche.",
    ],
    "red": [
        "Rot! Glatt Rot! Der Arbeitstag ist beendet!",
        "Rote Karte! Jetzt wird es eng, einer weniger auf dem Platz!",
        "Platzverweis! Die gute Nachricht: Das warme Wasser reicht noch für alle.",
    ],
    "secondyellow": [
        "Gelb Rot! Er darf schon mal duschen gehen!",
        "Die zweite Gelbe! Damit ist das Spiel für ihn vorbei!",
    ],
    "spotwait": [
        "Jetzt wird es ganz still im Stadion. Nur er, der Ball und der Torwart.",
        "Elf Meter. Ein Schuss. Meine Oma schaut gerade weg.",
        "Der Torwart macht sich groß. Der Schütze atmet noch einmal durch.",
    ],
    "spotgoal": [
        "Verwandelt! Eiskalt vom Punkt!",
        "Drin! Nerven wie Drahtseile!",
        "Der Elfmeter sitzt! Der Torwart ist ohne Chance!",
    ],
    "spotsaved": [
        "Gehalten! Der Torwart hält den Elfmeter!",
        "Er hat ihn! Was für ein Teufelskerl im Tor!",
    ],
    "spotmiss": [
        "Verschossen! Das darf doch nicht wahr sein!",
        "Daneben! Den Ball sucht man morgen noch auf dem Parkplatz!",
    ],
}
FACTS = {  # frei erfundene Anekdoten zu erfundenen Spielern
    "hagedorn": "Wussten Sie, dass Hagedorn seine Tore in ein Tagebuch schreibt? Es ist ein sehr dünnes Tagebuch.",
    "reyes": "Wussten Sie, dass Reyes früher Pizza ausgefahren hat? Daher das Tempo auf dem Flügel.",
    "diallo": "Wussten Sie, dass Diallo vor jedem Spiel zwei verschiedene Socken anzieht? Aus Aberglaube.",
    "marek": "Wussten Sie, dass Marek gelernter Fliesenleger ist? Deshalb hält er den Laden hinten so dicht.",
    "brandl": "Wussten Sie, dass Torwart Brandl zu Hause keine Tür zumacht? Er kann Schlagen einfach nicht hören.",
    "santoro": "Wussten Sie, dass Santoro Schach spielt? Leider denkt er auf dem Platz genauso lange nach.",
    "lindqvist": "Wussten Sie, dass Lindqvist im Winter in Eis badet? Kalt vor dem Tor ist er trotzdem nicht immer.",
    "toledo": "Wussten Sie, dass Toledo seine Schuhe selbst putzt? Man sieht sein Spiegelbild darin. Er auch.",
    "kessel": "Wussten Sie, dass Torwart Kessel als Kind Stürmer war? Bis ihn jemand schießen sah.",
    "sorin": "Wussten Sie, dass Sorin drei Katzen hat? Alle drei haben bessere Reflexe.",
    "falk": "Wussten Sie, dass Falk jeden Freistoß im Garten übt? Der Nachbar hat inzwischen Panzerglas.",
    "amadi": "Wussten Sie, dass Amadi der Schnellste in der Mannschaft ist? Vor allem beim Mittagessen.",
    "quandt": "Wussten Sie, dass Quandt seinen Torjubel vor dem Spiegel übt? Das nenne ich Optimismus.",
    "castro": "Wussten Sie, dass Castro Gitarre spielt? Die Kabine hat ihn gebeten, damit aufzuhören.",
    "osei": "Wussten Sie, dass Osei noch nie einen Bus verpasst hat? Der Bus hatte keine Chance.",
    "rusk": "Wussten Sie, dass Rusk vier Schwestern hat? Zweikämpfe kennt er also von klein auf.",
    "stadler": "Wussten Sie, dass Torwart Stadler Handschuhe auch im Sommer trägt? Beim Grillen.",
    "zeller": "Wussten Sie, dass Zeller Mathematik studiert hat? Seine Torquote möchte er trotzdem nicht ausrechnen.",
    "moreau": "Wussten Sie, dass Moreau hervorragend kocht? Heute lässt er allerdings einiges anbrennen.",
    "adebar": "Wussten Sie, dass Adebar im selben Dorf wohnt wie sein Trainer? Schwänzen ist da schwierig.",
    "kovac": "Wussten Sie, dass Kovac seine Eintrittskarten sammelt? Auch die von Spielen, in denen er selbst spielt.",
    "pires": "Wussten Sie, dass Pires früher Tänzer werden wollte? Seine Gegenspieler wissen es inzwischen.",
    "wehner": "Wussten Sie, dass Wehner einen Traktorführerschein besitzt? Im Strafraum merkt man das.",
    "traore": "Wussten Sie, dass Traore jeden Morgen zehn Kilometer läuft? Meistens, weil er den Schlüssel vergessen hat.",
    "lund": "Wussten Sie, dass Lund nach jedem Spiel seine Mutter anruft? Sie hat immer Verbesserungsvorschläge.",
}
NONSENSE = {  # das Gleiche, nur komplett sinnlos
    "hagedorn": "Wussten Sie, dass die Oma von Hagedorn im Imbiss der gegnerischen Mannschaft arbeitet? Er bekommt trotzdem keinen Rabatt.",
    "reyes": "Wussten Sie, dass Reyes noch nie einen Regenschirm besessen hat? Heute regnet es auch nicht.",
    "diallo": "Wussten Sie, dass der Friseur von Diallo Angst vor Tauben hat? Ich wollte es nur gesagt haben.",
    "vasko": "Wussten Sie, dass Vasko einen Goldfisch namens Horst hat? Horst ist Fan der anderen Mannschaft.",
    "juhl": "Wussten Sie, dass Juhl seine Nudeln einzeln zählt? Gestern waren es zweihundertzwölf.",
    "tiemann": "Wussten Sie, dass Tiemann mit dem Mann verwandt ist, der hier die Eckfahnen aufstellt? Beide reden nicht darüber.",
    "santoro": "Wussten Sie, dass Santoro rückwärts einparken kann, aber nicht vorwärts?",
    "lindqvist": "Wussten Sie, dass Lindqvist einmal einen Toaster gewonnen hat? Er isst gar kein Brot.",
    "toledo": "Wussten Sie, dass der Onkel von Toledo die Parkplätze vor dem Stadion bewacht? Toledo parkt trotzdem im Halteverbot.",
    "niang": "Wussten Sie, dass Niang seinen Staubsauger Manfred nennt? Manfred hat heute frei.",
    "wiesner": "Wussten Sie, dass Wiesner allergisch auf Montage ist? Zum Glück wird montags nur trainiert.",
    "amadi": "Wussten Sie, dass Amadi denkt, der Mond sei nachts näher? Wir haben ihm noch nichts gesagt.",
    "pohl": "Wussten Sie, dass Pohl seine Gurken nach Größe sortiert? Die Gurken finden das übertrieben.",
    "quandt": "Wussten Sie, dass der Hund von Quandt eine eigene Dauerkarte hat? Er sitzt in Block sieben.",
    "castro": "Wussten Sie, dass Castro seit drei Jahren denselben Kaugummi kaut? Das ist nicht bestätigt.",
    "osei": "Wussten Sie, dass Osei Aufzüge nur dienstags benutzt? Heute nimmt er wohl die Treppe.",
    "ilic": "Wussten Sie, dass Ilic einmal zwei Stunden auf einen Zug gewartet hat? An einer Bushaltestelle.",
    "heinke": "Wussten Sie, dass Heinke seinem Rasenmäher zum Geburtstag gratuliert? Der Rasenmäher antwortet nie.",
    "zeller": "Wussten Sie, dass die Nachbarin von Zeller Trompete spielt? Darum ist er immer so früh im Stadion.",
    "moreau": "Wussten Sie, dass Moreau genau einen Löffel besitzt? Suppe gibt es bei ihm nur nacheinander.",
    "petz": "Wussten Sie, dass Petz im Urlaub immer ins Nachbardorf fährt? Mit dem Reisepass.",
    "rasch": "Wussten Sie, dass Rasch der Langsamste in seiner Familie ist? Seine Oma hat ihn neulich überholt. Rückwärts.",
    "balogun": "Wussten Sie, dass Balogun eine Zimmerpflanze trainiert? Sie spielt linker Verteidiger.",
    "wehner": "Wussten Sie, dass Wehner einmal gegen eine Drehtür verloren hat? Zwei zu eins.",
    "kunze": "Wussten Sie, dass Kunze seine Uhr eine Stunde vorstellt, damit er früher Feierabend hat? Es funktioniert nicht.",
    "pires": "Wussten Sie, dass der Trainer von Pires auch sein Zahnarzt ist? Darum beschwert er sich nie.",
    "ott": "Wussten Sie, dass Torwart Ott alles fängt, nur keinen Fisch? Dabei war er schon vierzig Mal angeln.",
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
    "scream_0": ("sudden loud excited shout of a huge football stadium crowd the moment a shot is taken, thousands of fans scream, live field recording", 3, "sm-sfx", 31, "shot"),
    "scream_1": ("stadium crowd yells aaaah in excitement as the striker shoots, short burst, live field recording", 3, "sm-sfx", 32, "shot"),
    "scream_2": ("football fans suddenly scream in excitement, short intense crowd reaction, stadium, live recording", 3, "sm-sfx", 33, "shot"),
    "rise_0": ("football stadium crowd noise swelling louder and louder with anticipation as the team attacks, live field recording", 5, "sm-sfx", 41, "shot"),
    "rise_1": ("large crowd in a stadium getting excited, rising cheers and shouts, building tension, live recording", 5, "sm-sfx", 42, "shot"),
    "groan_1": ("huge football crowd groans in disappointment, collective ohhh after a missed chance, live recording", 4, "sm-sfx", 43, "shot"),
    "groan_2": ("stadium crowd gasps and sighs after the ball goes just wide, live recording", 4, "sm-sfx", 44, "shot"),
    "boo_0": ("angry football stadium crowd booing and whistling loudly at the referee, live field recording", 5, "sm-sfx", 51, "shot"),
    "boo_1": ("thousands of football fans whistling shrill in protest, stadium, live field recording", 5, "sm-sfx", 52, "shot"),
    "applause_1": ("football stadium crowd clapping and cheering in appreciation, live recording", 5, "sm-sfx", 53, "shot"),
    "roar_1": ("explosive goal celebration, entire football stadium screaming with joy, horns and drums, live recording", 8, "sm-sfx", 54, "shot"),
    "away_roar": ("a smaller group of away football fans cheering wildly in the distance in a large stadium, live recording", 6, "sm-sfx", 55, "shot"),
    "clap": ("football fans in a stadium clapping rhythmically together, getting faster, live field recording", 20, "sm-sfx", 61, "loop"),
    "chant_1": ("football supporters singing a melodic wordless ole ole stadium chant together, thousands of voices, live field recording", 40, "sm-sfx", 62, "loop"),
    "chant_2": ("ultras in a football stadium with big drums and call and response shouting, live field recording", 40, "sm-sfx", 63, "loop"),
    "hush": ("very quiet tense football stadium, hushed crowd murmuring nervously before a penalty kick, field recording", 20, "sm-sfx", 64, "loop"),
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
    assert set(FACTS) | set(NONSENSE) <= {slug(n) for n in names}
    jobs += [(f"fact_{k}_0", v, 1.08) for k, v in FACTS.items()]
    jobs += [(f"fact_{k}_1", v, 1.08) for k, v in NONSENSE.items()]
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
