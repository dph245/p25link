# Reflektorliste automatisch pflegen

Die Instanz unter /opt/p25link-test verwendet die [Pi-Star-Liste](https://www.pistar.uk/downloads/P25_Hosts.txt)
mit [DVRef-Daten](https://dvref.com/aup/). Der Quellenkopf bleibt erhalten.
Für diesen Standort läuft der Timer täglich zwischen 05:30 und 06:00 UTC.
Persistent=true holt verpasste Läufe nach. Der Download läuft separat als
p25link ohne Zugriff auf den Adapter. Der Funkdienst benötigt für den Start nur
die gespeicherte Liste und die Namensauflösung des Prioritätsziels.

## Dateien im Instanzverzeichnis

* hosts.txt ist die generierte Tabelle. Direkte Änderungen gehen verloren.
* hosts.local.txt enthält pro Zeile TG, Modus, Host, UDP-Port und Scanwert.
  Leerzeichen und Tabs sind erlaubt. Eine lokale Zeile überschreibt Pi-Star.
  Das optionale erste Wort fallback gibt der öffentlichen Quelle Vorrang.
  Für einen festen Eintrag die vorhandene Zeile ändern, keine zweite anlegen.
* hosts.blacklist.txt enthält eine gesperrte TG pro Zeile. Sperren haben
  Vorrang vor allen Quellen. Fehlt die Prioritätsgruppe danach, wird die
  gesamte Aktualisierung verworfen. Kommentare beginnen mit #.
* hosts.txt.previous ist der Stand vor der letzten inhaltlichen Änderung.

Beispiel für hosts.local.txt

```text
12344 MMDVM primary.example.org 41009 0
fallback 12345 MMDVM reflector.example.org 41000 0
```

## Betrieb

```sh
cd /opt/p25link-test
python3 -I hosts_update.py --preview
sudo systemctl start p25link-hosts.service
journalctl -u p25link-hosts.service -n 10
systemctl list-timers p25link-hosts.timer
grep 'P25Hosts ' diagnostics.log | tail
```

Der Dienst lädt auch bei lokalen Änderungen die Quelle neu. Bei Abruf-
oder Prüffehlern bleibt der letzte Stand erhalten. Der nächste reguläre
Versuch folgt am nächsten Tag. Kriterien sind HTTPS, maximal 256 KiB,
300 bis 3000 eindeutige öffentliche TGs, gültige Felder, Quellenvermerk,
höchstens sieben Tage alte Zeitangabe und maximal 20 Prozent Rückgang
gegenüber der letzten veröffentlichten Quelle. Eine reine Änderung der
Zeitangabe löst keine Veröffentlichung aus. Der Zeitstempel im Dateikopf
bezieht sich deshalb auf die letzte inhaltlich übernommene Version.

Der Updater schreibt zunächst die Vorgängerkopie und ersetzt hosts.txt
atomar. P25Link prüft in Mode 0 nach zwei ruhigen Sekunden im Abstand
von fünf Sekunden auf eine neue Datei und liest bis zu 32 Zeilen pro
Wartungsrunde. Bei Aktivität pausiert das Einlesen. Erst die vollständig
eingelesene Tabelle ersetzt den Live-Bestand. Ein bereits verbundener
Reflektor mit geänderter Adresse bleibt bis zur nächsten Verknüpfung am
alten Socket. Entfernte oder im Modus geänderte Links werden im Leerlauf
getrennt. Der Start der Scanverbindungen erfolgt wie bisher bei InitScanList.
Weder der Timer noch der Updater starten P25Link neu.

## Ersteinrichtung auf einer weiteren Instanz

Nur nach Sicherung. Die deploy-Dateien setzen p25link und /opt/p25link-test
voraus. Python 3, curl, Systemzeit und HTTPS-Vertrauensspeicher prüfen.
hosts_update.py ins Instanzverzeichnis kopieren. Die unveränderte
hosts.txt derselben Distribution als getrennte Referenz bereitstellen.
Die erste Migration vergleicht aktive Einträge, übernimmt eigene Ziele,
Scanprioritäten, andere Netzmodi und die Prioritätsgruppe als feste Regeln.
Fehlende bisherige Standardziele werden Rückfalleinträge. Aus der Referenz
entfernte Gruppen werden gesperrt. Doppelte identische Zeilen und bekannte
Formfehler des DEB 2.40-8 werden normalisiert. Konflikte manuell prüfen.

```sh
cd /opt/p25link-test
python3 -I hosts_update.py --init-from /path/to/distribution.txt --preview
python3 -I hosts_update.py --init-from /path/to/distribution.txt
```

Danach beide p25link-hosts-Units unter /etc/systemd/system installieren,
systemctl daemon-reload und systemctl enable --now p25link-hosts.timer
ausführen. Keine automatische Migration beim täglichen Abruf. Bei Rückkehr
zur alten Software zuerst den Timer deaktivieren und den gesicherten
Stand wiederherstellen. Der private Stand des Pi gehört nicht in Git.
