# Antick

Koop-Spiel für bis zu vier Ameisen: Bau graben, Zeckenwellen überstehen.
Dieser Stand ist eine **frühe Testversion** mit drei Nächten.

## So läuft eine Runde

1. Ihr schlüpft aus dem Kokon und habt kurz Zeit zum Graben.
2. Ein Heulschrei verrät, aus welcher Richtung die Zecken nachts kommen.
3. Mit den Zangen haltet ihr die erste Welle von der Brut fern. Besiegte Zecken
   lassen Chitin und Blut fallen.
4. Tagsüber schürft ihr draußen Blatt, Harz und Kiesel. Wer am Lager vorbeiläuft,
   lädt alles ab.
5. In einer selbst gegrabenen Kammer baut ihr Waffenbank und Kochstelle.
6. Große Zecken saugen sich fest: Mitspieler beißen sie los, oder du triffst im
   Kreis-Minispiel den grünen Bereich.

Oben zeigt ein Kompass, wohin du schaust. Krabbelnde Zecken kannst du hören.

Blut ist Leben und Körpergröße. Ohne Blut schlüpfst du nach ein paar Sekunden neu.
Ist die Brut zerstört, ist die Runde verloren. Nach der letzten Nacht geht es mit
demselben Bau in einer härteren Staffel weiter.

Noch nicht dabei: Spielstand, weitere Bänke, Verteidigungsanlagen, Mindestabstand
zwischen Tunneln, einstellbare Wellenzahl.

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
| Linke Maustaste | beißen, graben, schürfen |
| Rechte Maustaste | mit dem Speer stechen |
| 1, 2 | bauen und herstellen, was unten rechts steht |
| Q, E, F | im Kreis-Minispiel die angezeigte Taste |
| Enter | nach Sieg oder Niederlage weiter (Gastgeber) |
| Esc | Menü |

## Aufbau

| Ordner | Inhalt |
| --- | --- |
| `scripts/round.gd` | Regeln: Tag und Nacht, Blut, Rohstoffe, Bänke |
| `scripts/swarm.gd`, `paths.gd` | Zecken und ihre Wegsuche |
| `scripts/soil.gd` | grabbares Erdreich |
| `scripts/ant.gd`, `hud.gd` | Ameise, Steuerung und Anzeige |
| `scripts/main.gd` | Menü, Verbindung, Licht |
| `tools/build_*.py` | bauen Modelle (Blender 5.3) und Geräusche |
| `tools/spieltest.gd` | spielt die Regeln automatisch durch |
| `tools/netztest.sh` | prüft, ob alle Ameisen denselben Bau haben |
| `tools/bilder.gd` | macht Kontrollbilder |

## Lizenz

Jeder darf das Spiel herunterladen, ändern und weitergeben, **aber nicht
kommerziell nutzen**.

- Code: [PolyForm Noncommercial 1.0.0](LICENSE)
- Modelle, Grafik, Ton und Texte: [CC BY-NC 4.0](licenses/CC-BY-NC-4.0.txt)

Copyright (c) 2026 BambusBaer. Godot selbst steht unter der
[MIT-Lizenz](https://godotengine.org/license/).
