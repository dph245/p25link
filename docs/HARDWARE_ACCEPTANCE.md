# AP7 · A/B-Abnahme

Keine Durchführung im Rahmen von AP0. Voraussetzung sind bestandene
Hosttests, Betreiberfreigabe für Wartungsfenster, Dienstwechsel, Adapter
und HF sowie geklärte Rückkehr zum Original.

1. A ist das verifizierte DEB-Programm, B der freigegebene Perl-Commit
   unter /opt/p25link-test/. Version, Firmware, Parameter und Testaufbau
   festhalten. Getrennte Arbeitsverzeichnisse und Logs prüfen, insbesondere
   absolute Pfade. Vor jedem Wechsel Autostart und Neustartmechanismen
   berücksichtigen. Ausgehenden Prozess beenden lassen. Mit ss -lunp und
   fuser /dev/ttyUSB0 exklusiven Zugriff prüfen. Bei Unklarheit abbrechen.
2. Je Variante unter gleichen Bedingungen dieselbe Testfolge durchführen.
   Zehn kurze Netzrufe, schnelle Rufwechsel, mehrere lange Rufe innerhalb
   der zulässigen Sendezeit, Poll im Ruf, lokale Ansagen und Courtesy-Tones,
   HF-Empfang zum Netz. Danach vereinbarter Dauertest mit Sendepausen.
3. Je Ruf Audio, Trägerabfälle, Beginn, Ende und Nachlauf protokollieren.
   CPU mit pidstat, Socket-Drops mit ss -u -a -m und UDP-Systemzähler
   vor/nach erfassen. Bei B zusätzlich Loop-Maximum, TX-Abstände,
   Füllstände, Deadlinefehler, Underruns, Überläufe und EndTx auslesen.
   Bei A nicht verfügbare interne Werte als unbekannt markieren.
   Tatsächlichen FIFO nur mit gesondert zugelassener Messmethode bewerten.
4. Bei hängendem Sender, Fehlrouting, unerwarteten Abfällen oder
   Schnittstellenfehlern Versuch stoppen, Anlage sichern, B vollständig
   beenden und nach Exklusivitätsprüfung A gemäß Betreiberplan wiederherstellen.
5. Nur bei störungsfreier Sprache, korrektem EndTx, unveränderter Gegenrichtung
   und lokalen Funktionen, ohne vermeidbare Drops oder unkontrollierte
   Überläufe abnehmen. Offene Messlücken benennen. Keine Produktivempfehlung
   vor dokumentierter Hardwareabnahme.

## Erster freigegebener Teststart am Dummy

Version 3773763 unter /opt/p25link-test/, private ARM64-Perl-Abhängigkeiten,
eigene Konfiguration und Ausgabepfade, HotKeys aus, HardwareMode explizit 0,
Ansage aktiv, Diagnosen in diagnostics.log. Keine Produktionskonfiguration
ins Repository übernommen. Auf dem Pi waren Syntax und 54 isolierte
Tests erfolgreich. Die deaktivierten Module DMR und APRS melden beim Start
einen undefinierten Wert bzw. ungültigen Passcode.

Der Originaldienst wurde nach Freigabe gestoppt. Erst nach Freiprüfung
von Adapter und Port startete die temporäre p25link-test.service unter
p25link mit Conflicts und After für p25link.service, ohne automatischen Neustart.
Nach Boot gilt die bisherige Startkonfiguration. Testcode und Konfiguration
bleiben auf dem Pi. Vor Rückkehr zuerst den Testdienst stoppen, Adapter
und UDP-Port auf Freigabe prüfen, dann den Originaldienst starten und die
exklusive Belegung erneut kontrollieren.

Beim Start 157 Writes, 152 Sprachintervalle von 19,983 bis 20,017 ms,
Loopmaximum 3,295 ms und 0 Socket-Drops in der ersten Stichprobe.
Bis dahin kein MMDVM-Sprachruf. Audio, HF, echte TX-FIFO-Belegung und
Dauertest bleiben offen.

## Gesicherter Zwischenstand vom 21.12.2026

Der Betreiber bestätigt eine einwandfreie Startansage, einen Durchgang
ohne hörbare Aussetzer am Rückempfänger und erfolgreichen Betrieb in
beiden Richtungen. Der lokale Tag `quantar-ap7-20261221` markiert
den geprüften Code 3773763. Systemkonfiguration und Abhängigkeiten
bleiben separat in der privaten Sicherung auf dem Pi.

Stichprobe nach rund 420 s mit sechs StartTx und sechs EndTx, fünf
Deadline-Überschreitungen und neun als verspätet gewerteten Records.
Keine gezählten Jitter-Unterläufe, Überläufe, Schreibfehler oder
Deadline-Abbrüche. Größter Sprachabstand 21,884 ms. Wegen zyklischer
IDs ist der Zähler für verspätete Records kein Nachweis für Paketverlust.
Dauerbetrieb und tatsächlicher synchroner FIFO bleiben offen.

## Dauerhafter Autostart und Neustartprüfung

Nach Betreiberfreigabe ersetzt /etc/systemd/system/p25link-test.service
den temporären Dienst. Die Original-Unit bleibt installiert und deaktiviert.
Die Dateien in deploy entsprechen den geprüften Startdateien. Der Dienst
setzt den Benutzer p25link, die separate Installation /opt/p25link-test mit
env.sh und die dort entpackten ARM64-Abhängigkeiten voraus. Die frühere
private Sicherung enthält noch die temporäre Dienstdefinition. Bei einer
Wiederherstellung zusätzlich check-ready und run-test ins Testverzeichnis
legen, run-test ausführbar machen und die dauerhafte Unit installieren.

Beim Boot wartet systemd auf network-online.target. Vor jedem Start prüft
check-ready den Port des Adapters und die Auflösung des MMDVM-Ziels der
Prioritätsgruppe. run-test prüft Dienstkonflikt, UDP-Port und Adapter.
Restart=always mit 10 s Abstand gilt auch bei fehlgeschlagener Vorprüfung.
Ein absichtlicher systemctl stop bleibt wirksam. Die Startansage bleibt
aktiv. Bei laufendem, aber blockiertem Prozess greift Restart allein nicht.

Der freigegebene Neustart erzeugte eine neue Boot-ID. p25link-test war
enabled und active, p25link disabled und inactive. Dieselbe PID hielt
ttyUSB0 und UDP 41020. Kein zusätzlicher Dienstneustart, 157 Writes der
Startansage, 152 Sprachintervalle und fünf UDP-Eingänge im ersten Bericht.
Kein harter Stromausfall simuliert. Für eine dauerhafte Rückkehr zuerst
p25link-test stoppen und deaktivieren, Ressourcen prüfen, erst danach
p25link wieder aktivieren und starten.
