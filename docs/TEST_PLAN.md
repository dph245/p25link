# Hosttest und Abnahmematrix

## Hosttests reproduzieren

Ubuntu 24.04 amd64, Perl 5.38.2, Bash, apt mit Universe und aktuellen
Paketlisten, dpkg-dev, curl, tar, Python 3. Im Repository ohne sudo ausführen.

```sh
bash tools/deps.sh
bash tools/check.sh
python3 tools/metrics.py
```

deps.sh lädt die in den lokalen Ubuntu-Indizes aufgelösten Pakete
(Switch, Config::IniFiles, Date::Calc, Carp::Clan, Bit::Vector,
Device::SerialPort, Digest::CRC, Term::ReadKey, IO::Socket::Multicast,
IO::Interface) mit SHA512-Prüfung sowie Ham::APRS::IS aus Ham-APRS-FAP
1.21 mit SHA256-Prüfung nach .baseline/deps. Date::Calc und Ham::APRS::IS
sind in DEBIAN/control nicht direkt aufgeführt. Paketstände können mit
dem Ubuntu-Index wechseln. Keine Installation oder DEB-Skripte.

check.sh prüft das Archiv, entpackt es und prüft beide Hauptskripte mit
perl -c. t/baseline.t nutzt t/host.ini, simuliert Socket, Select,
Handshake und Port und protokolliert nanosleep. Echte Events, Rx,
MMDVM_to_HDLC, HDLC_Tx und Serial::Tx laufen. Im DEB-Lauf 6/6 bestanden, darunter
22 Writes für zwei Testheader, 18 Sprachrecords und zwei EndTx sowie
340 Writes für beide PCAP-Calls. Keine Echtzeit-, Audio- oder HF-Prüfung.

tools/metadata.py liest am Aufnahmeort Linux-SLL2-PCAP (IPv4 UDP Ziel
41020) bzw. diese speziellen hexadezimalen strace-Logs (write FD 8).
Aufruf mit python3 tools/metadata.py DATEI. In t/fixtures stehen nur
relative µs, Opcode hex und Länge dezimal (UDP-Nutzlast bzw. DVM-Write).
Keine absoluten Zeiten, Adressen, Rufzeichen oder Sprachbytes. Replay
ersetzt Inhalte durch Nullen und prüft Reihenfolge und Länge. metrics.py
trennt die bekannten Segmente nach 36 bzw. 195 Sprachrecords.

## AP1–AP6 · ausgeführte Tests

tools/check.sh trennt den geänderten Arbeitsbaum von der DEB-Referenz.
Mit denselben PERL5LIB-Pfaden lassen sich einzelne Dateien per prove -v
ausführen. Keine Produktionskonfiguration laden.

|Datei|Testfälle und Abnahme|
|---|---|
|t/clock.t|Monotone Uhr ohne gettimeofday, Sekundenwechsel, Diagnose aus, RR-Watchdog in beiden Modi|
|t/ingress.t|Nicht wartendes Select, begrenzte Poll-Serie, leeres Datagramm und TG-Reset|
|t/jitter.t|Header, Vorlauf, 6A→6B, 73→62, Poll, Duplikat, Umordnung, fehlende und verspätete Records, Rufgrenzen, ungültige Längen, Überlauf, Unterlauf und Timeout|
|t/pacing.t|Teilwrites inklusive EAGAIN/EINTR, Verzögerung ohne Aufholburst, Fehler und 50-ms-Timeout|
|t/serial.t|Jede Trennstelle einer Folge aus Daten, ACK und NAK, FE im Payload, falsche Länge und Wiederanlauf|
|t/replay.t|Dreierbursts, 84 ms, PCAP, TG-Wechsel, lokaler Vorrang, EndTx und Courtesy, Deadlineabbruch, Überlast, passive Antworten, Rückrichtung und ausgeschaltete Diagnose|
|t/long.t|100000 synthetische Records mit vollständigem Bytevergleich, 50/s, zwei EndTx, FIFO, Queue, RSS und Fehlerzähler|

FakeDVM ersetzt die Socket- und Portkonstruktoren und die Uhr im Testprozess.
Die Tests durchlaufen Events, Rx, Service und die echte Serialisierung.
Das FIFO-Modell rechnet FCS und Stuffing unabhängig vom Scheduler und gibt
die belegten Bytes erst nach dem letzten Bit eines Frames wieder frei.
Die simulierte UART- und USB-Ankunft verwendet 8 ms USB im Langzeittest
und 2–10 ms im Replay. PCAP-Ereignisse werden auf den nächsten 1-ms-Tick
gelegt. Der Langzeittest springt direkt zwischen den 20-ms-Ereignissen.
Die RSS-Prüfung unter Linux erlaubt weniger als 4 MiB Wachstum nach 10000
Frames. Sie ist eine Stichprobe und ersetzt keinen Langzeitbetrieb auf ARM.

Die Tests verwenden keine echte Netzverbindung und führen keine vollständige
MainLoop mit sämtlichen Zusatzdiensten aus. Der lokale Test liest Local und
QuindarToneEnd aus speech.ini. Der Empfangstest prüft einen synthetischen
63-Record von Serial::Read bis zum simulierten MMDVM-Socket.
