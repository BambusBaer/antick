#!/usr/bin/env bash
# Startet mehrere Ameisen auf diesem Rechner und vergleicht am Ende das Erdreich.
# Aufruf: tools/netztest.sh [Spielerzahl]   (GODOT=Pfad, falls nicht im PATH)
set -u
cd "$(dirname "$0")/.."
godot=${GODOT:-godot}
players=${1:-2}
out=$(mktemp -d)
args=(--headless --path . -- --selftest "--players=$players")
timeout 50 "$godot" "${args[@]}" --role=host >"$out/1.log" 2>&1 &
for ((i = 2; i <= players; i++)); do
	# Die letzte Ameise kommt spaeter und muss den schon veraenderten Bau bekommen.
	timeout 50 "$godot" "${args[@]}" --role=join "--delay=$((i == players ? 5 : 2))" >"$out/$i.log" 2>&1 &
done
wait
# Diese Meldung kommt nur aus dem bildlosen Betrieb von Godot und ist harmlos.
sed -i '/Parameter "material" is null/d' "$out"/*.log
cat "$out"/*.log | grep -E 'bereit|ERGEBNIS|ERROR|FEHLER|WARNING'
results=$(cat "$out"/*.log | grep -c 'ERGEBNIS.*veraendert=true')
different=$(cat "$out"/*.log | grep -o 'erde=[0-9a-f]*' | sort -u | wc -l)
if [[ $results == "$players" && $different == 1 ]] && ! grep -qE 'ERROR|FEHLER' "$out"/*.log; then
	echo "OK: $players Ameisen, gleiches Erdreich"
else
	echo "FEHLGESCHLAGEN, Protokolle in $out"
	exit 1
fi
