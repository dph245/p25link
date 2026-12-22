# Quantar V2 – aktueller Stand

Die [README](README.md) beschreibt den geprüften Betrieb mit dem [Firmware-Fork](https://github.com/dph245/dvmv24), die Startsequenz für geschlossene Lötbrücken und die Diagnose. Die folgenden Notizen dokumentieren frühere Entwicklungsstände. Branches und Prüfreferenzen beziehen sich auf die lokale Entwicklung.

## P25Link · Hoststand AP1–AP6

**AP0–AP6 auf dem Host bestanden. AP7 am Dummy in beiden Richtungen vom Betreiber bestätigt. Dauerprüfung offen.**
Keine Aussage zur Aussetzerfreiheit auf HF.

## Identität und Grenzen

* Lokaler Ausgangsbranch ap0-baseline
  auf [Wodie/p25link](https://github.com/Wodie/p25link/tree/95af61ec766956fbb54d24df51bf394609db14b8).
  Laut README ist 2.40.8 in Arbeit. Die separate 2.34.4 ist kein Vergleichsstand.
* Lesender SSH-Abgleich unter /opt/p25link auf aarch64 mit sha256sum gegen
  das per dpkg-deb -x entpackte installer/p25link_2.40-8.deb ergab 15/15 Treffer
  (Executable, p25link.pl, 13 Module). dpkg-query führt kein Paket p25link.
  Das belegt Dateiidentität, keine Installationshistorie oder laufende Prozessversion.
  SHA-256 des ARM64-Programms ist
  `a4bbf23d0b22b74cbcb869170755d9d16370d0da7b4abf585bbd89f96757fe80`.
* Gegen Git sind zwölf installierte Module identisch, einschließlich MMDVM,
  P25Link, Serial, Quantar und Packets. p25link.pl unterscheidet sich im Banner,
  FAP.pm ebenfalls im Dateivergleich. Bridge.pm fehlt im DEB.
* P25Link enthält GPLv3 (LICENSE.txt). DEBIAN/control nennt Amateurfunkbetrieb.
  Abhängigkeiten siehe [Hosttest](docs/TEST_PLAN.md). Für
  [DVM-V24](https://github.com/DVMProject/dvmv24/tree/063f645207ae95ad9c5788e42717f96e45286dcf)
  keine übergreifende Lizenzdatei im Stamm gefunden. Nur Quellprüfung,
  keine Übernahme. Der damalige Firmwarestand war zu diesem Zeitpunkt noch ungeprüft.

## Ergebnis

Branch ap1-6-host auf AP0. Keine Änderung an Installation oder Firmware.
Die DEB-Referenz bleibt unverändert. Der separate Testdienst startet dauerhaft per systemd. Der Neustart wurde geprüft.
Mit **bash tools/check.sh** bestanden 118 Prüfungen in sieben Dateien
und sechs separate DEB-Prüfungen. Für alle folgenden AP gilt dieses
Testkommando. **python3 tools/metrics.py** reproduziert die AP0-Messwerte.

|AP|Ausgangslage und Umsetzung|Ergebnis im Hosttest|Offen|
|---|---|---|---|
|0|Git, DEB und Pi abgeglichen, t/baseline.t und tools/metadata.py|15/15 Dateien, 6/6 DEB-Tests|Geflashter Stand unbekannt|
|1|Fehlerhafte Zeitverkettung und Rundung in P25Link.pm und Packets.pm korrigiert, Quantar.pm Watchdog und Diagnostics.pm integriert|Sekundenwechsel 20.000 µs, Watchdog bei 10 s, Ausgabe ohne Diagnose identisch|Loopkosten auf ARM|
|2|MMDVM.pm Events begrenzt, Wartezeiten in DMR.pm, P25Link.pm, P25NX.pm und p25link.pl reduziert|16 von 20 Polls in einer Runde, Rest und leeres Paket in nächster Runde|Kernel-Drops und CPU|
|3|MMDVMJitter.pm statt Direktweitergabe in Mode 0, config.ini mit Vorlauf und Grenze|PCAP-Spitze 21 von 50 Records, keine Unterläufe bei vollständigen Vektoren|Zyklische IDs und unbekannte Recordvarianten|
|4|V24Scheduler.pm, Quantar.pm, Serial.pm und p25link.pl ersetzen Sleeps durch Deadlines|50/s, 1999,98 s zwischen 100000 Frames, Überlast gedrosselt|Realer Takt und FIFO|
|5|DVMStream.pm und Serial.pm puffern Fragmente, V24Scheduler.pm führt Teilwrites fort|18 Trennstellen, ACK/NAK, Timeout, Teilwrite und harte Fehler geprüft|CP2102 und Wiederanlauf nach Fehler|
|6|t/lib/FakeDVM.pm, t/long.t und t/replay.t simulieren Port und Leitung|FIFO maximal 62 Bytes im Langzeittest, 444 unter absichtlicher Überlast|Keine Aussage über HF-Audio|

Details in [Architektur](docs/ARCHITECTURE.md), [Timinganalyse](docs/TIMING_ANALYSIS.md)
und [Testplan](docs/TEST_PLAN.md). Der [A/B-Plan](docs/HARDWARE_ACCEPTANCE.md)
ist in Durchführung. Keine Produktivempfehlung.

## Pi-Star-Aktualisierung

Vor dem Einbau wurde der Pi-Stand einschließlich Autostart separat gesichert.
Am 21.12.2026 wurden 539 Quellgruppen zu 678 Zielen zusammengeführt
(671 MMDVM, vier P25Link, drei P25NX). 136 bestehende MMDVM-Einträge
dienen als Rückfallziele. TG 925 ist fest vorgegeben. Der Testdienst
bestätigte das Nachladen im Leerlauf. Der zweite Abruf über systemd meldete
keine Änderungen. Der Timer ist aktiviert. Ein regulärer Tageslauf und
Funkbetrieb nach dem Wechsel wurden noch nicht bewertet.

bash tools/check.sh bestand mit 127 Perl-Prüfungen im Arbeitsbaum,
sechs DEB-Referenzprüfungen und vier Python-Tests. Auf dem Pi bestanden
zusätzlich die neun Reload-Prüfungen und vier Python-Tests.
Siehe [Betriebsanleitung](docs/HOSTS.md).
