# Antick

Koop-Spiel für bis zu vier Ameisen: Bau graben, Zeckenwellen überstehen.
Dieser Stand ist ein **Techniktest**. Es gibt noch keine Zecken, keine Bänke
und keinen Spielstand.

## Was schon geht

- Eine Ameise eröffnet das Spiel, bis zu drei weitere treten bei.
- Alle graben frei im selben Erdreich. Wer später kommt, bekommt den aktuellen Bau.
- Ameise mit Animationen für Laufen, Warten und Zubeißen.

## Ausprobieren

1. [Godot 4.8](https://godotengine.org/download/) (Standard, nicht .NET) öffnen
   und den Projektordner importieren.
2. Mit F5 starten und „Neues Spiel eröffnen“ wählen.
3. Die anderen geben die IP-Adresse des Gastgebers ein und wählen „Beitreten“.

Zum Alleintesten das Spiel zweimal starten und mit `127.0.0.1` beitreten.
Im Heimnetz reicht die lokale IP-Adresse. Über das Internet muss beim Gastgeber
der UDP-Port 24270 weitergeleitet sein.

| Taste | Wirkung |
| --- | --- |
| WASD, Maus | laufen, umsehen; gegen eine Wand laufen heißt klettern |
| Leertaste | springen |
| Linke Maustaste | graben |
| Esc | Menü |

## Aufbau

| Ordner | Inhalt |
| --- | --- |
| `scripts/soil.gd` | grabbares Erdreich |
| `scripts/ant.gd` | Ameise und Steuerung |
| `scripts/main.gd` | Menü, Verbindung, Verteilen der Grabungen |
| `tools/build_ant.py` | baut die Modelle in `models/` mit Blender 5.3 |
| `tools/netztest.sh` | prüft mit mehreren Ameisen, ob alle denselben Bau haben |

## Lizenz

Jeder darf das Spiel herunterladen, ändern und weitergeben, **aber nicht
kommerziell nutzen**.

- Code: [PolyForm Noncommercial 1.0.0](LICENSE)
- Modelle, Grafik, Ton und Texte: [CC BY-NC 4.0](licenses/CC-BY-NC-4.0.txt)

Copyright (c) 2026 BambusBaer. Godot selbst steht unter der
[MIT-Lizenz](https://godotengine.org/license/).
