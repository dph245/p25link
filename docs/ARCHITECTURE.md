# Architektur AP1–AP6

## Zeitbasis und Hauptschleife

P25Link::GetTickCount liefert monotone Sekunden mit Nachkommastellen.
Geprüfte Benutzer sind p25link.pl (Zyklus), MMDVM (5 s Poll), Packets
(Scan, Hangtime, lokales RX mit vollen 2 s), DMR (Retry/Timeout),
RDAC (Intervall in Sekunden), APRS_IS (Minuten × 60) und Quantar
(SABM 0,5 s, RR 4 s, Watchdog 10 s). Die interne Zeit ist kein Unix-Datum.
Der STUN-Watchdog wird bei Aktivität und Ablauf neu gesetzt. Vorher
verschob jeder Schleifendurchlauf seine Frist. Im seriellen Modus
übernimmt die Firmware RR. Der dort schon vorhandene angenommene
Handshake liefert keinen Nachweis einer physischen Verbindung.

MainLoop bleibt single-threaded. Mode 0 liest den Port, bedient die
Netze, prüft nach MMDVM::Events die Ausgabe und vor der Schleifenpause
nochmals wartende Writes. Die Pause per select ist höchstens 1 ms und
berücksichtigt die nächste TX-Frist. Die Einzelabfragen für DMR,
P25Link und P25NX warten in Mode 0 nicht mehr je Socket. Die komplette
TG-Liste und die RDAC/APRS-Timer werden alle 100 ms geprüft. Ein
APRS-Reconnect über den Refresh-Timer wartet bis nach der Aussendung.
Andere synchrone Funktionen, Betriebssystemlast und USB-Latenzen bleiben
mögliche Störquellen.

## Empfang und Rufzustand

Der verbundene UDP-Socket bindet den Peer. Events liest bis zu 16
Datagramme in höchstens einem angestrebten Millisekundenbudget und
prüft zwischen Datagrammen die aktive TX-Frist. Nur die verknüpfte
TG liefert Sprache. Poll und Disconnect werden separat behandelt.
Ein Wechsel beendet den alten Kontext. Für andere Transportmodi bleibt
die direkte Umsetzung über MMDVM_to_HDLC bestehen.

MMDVMJitter hält zwei Rufkontexte in Eingangsreihenfolge und eine
gemeinsame Grenze für Sprachrecords. Ein Kontext hat höchstens zwei
Header, eine absolute Positionsnummer, begrenzte Record-Slots und
Abschlussflags. Metadaten bleiben im unveränderten Record. Header 60/61
werden mit 28/30 bzw. 20/22 Bytes akzeptiert, 80 mit 1, 16 oder 17 Bytes.
Die neun Sprachlängen sind 22, 14, sechsmal 17 und 16 Bytes je LDU.
Andere Varianten vor Betrieb prüfen. F0 und F2 verändern die Sequenz nicht.

* Sammeln ab Header oder 62. Bei zehn Records beginnt die Ausgabe mit
  den Headern. 200 ms bezeichnen Sprachinhalt, keine feste Wartezeit.
  Ein geschlossener Kurzruf startet mit seinem vorhandenen Inhalt.
* IDs 62–73 werden relativ zur nächsten erwarteten Position modulo 18
  zugeordnet. Belegte Slots werden ignoriert. Lücken bis zwei Positionen
  hinter dem höchsten Index sind bis zur Ausgabe reparierbar. Ältere
  Records werden verworfen. Ganze Zyklen und stark umgeordnete oder
  fehlende Rufgrenzen sind prinzipiell mehrdeutig.
* Ein Terminator schließt die Aufnahme. Der nächste Ruf kann parallel
  sammeln. Nach 500 ms ohne neue Sprache wird ein offener Kontext beim
  nächsten Ausgabeversuch geschlossen. Eine vorher leer laufende aktive
  Queue führt sofort zum Abbruch. Fehlende Records werden nicht ersetzt.
* Bei fehlendem fälligem Record, Unterlauf oder Überlauf wird der Rest
  des betroffenen Rufs verworfen. Ohne bekannte Grenze bleibt der Eingang
  bis 80, neuem 60 oder Reset gesperrt. Ein dritter gleichzeitig wartender
  Ruf wird abgewiesen. Bereits abgesendete Daten sind nicht rückholbar.
* Nach normalem Abschluss werden zwei EndTx nacheinander geschrieben.
  Erst danach wird der Courtesy-Tone vorgemerkt. Ein Abbruch wegen Lücke
  oder Überlauf erzeugt keinen Courtesy-Tone. Lokaler HF-Empfang oder
  Handshakeverlust verwirft wartende Netzsprache ohne weitere Aussendung.

## Ausgabe und Port

MMDVM::Service und Serial::Play liefern schrittweise an Quantar::HDLC_Tx.
Lokale Ansagen und Töne besitzen den Port exklusiv bis zum letzten Write.
Konkurrierende Ausgaben werden während der Reservierung verworfen.
Serial::Tx übergibt an V24Scheduler. Die separate Transportqueue ist auf
32 Einträge begrenzt. Netzwerk und Ansagen stellen erst bei freier Queue
den nächsten Frame ein. Andere Ausgaben wie Paging nutzen dieselbe
Begrenzung. Der RR-Timer startet nach abgeschlossenem Write.

Für Sprache steigt die absolute Deadline um 20 ms, sonst um die geschätzte
Leitungsdauer. Über 2 ms Verspätung zwischen Sprachframes wird gezählt.
Über 10 ms wird neu angesetzt. Mindestabstand ist das Maximum aus
UART-Dauer und 75 Prozent der jeweiligen Periode. Bei über 80 ms
Fristüberschreitung wird der aktive Netzruf beendet. Kein Aufholburst.

Das Modell rechnet mit FD 03, FCS, LSB-first-Bitstuffing, zwei Flags,
9600 Bit/s, UART 115200 8N1 und 8 ms angenommener USB-Latenz.
Die Zeit bis zum geschätzten Leerlauf wird mit maximal 2400 FIFO-Bytes/s
bei doppeltem Escape-Bedarf bewertet. Ab 982 Bytes inklusive neuem Frame
wird gedrosselt. 128 Bytes bleiben im Modell reserviert. Es gibt keine
Messung des echten TX-Füllstands. Ein anderer Peer-Adresswert, externe
Kontrollframes oder fehlender V.24-Takt können das Modell verfälschen.

Ein Teilwrite behält seinen Offset. EINTR, EAGAIN und EWOULDBLOCK
werden beim nächsten Service erneut versucht. Nach 50 ms oder bei hartem
Fehler sperrt der Scheduler TX bis zur Transport-Neuinitialisierung.
Kein automatischer Reset. DVMStream erkennt kurze FE-Frames bis 255 Bytes,
hält maximal 254 Restbytes und synchronisiert bei ungültiger Länge oder
100 ms Timeout neu. Serial::Read rekonstruiert FD 03 für CMD 31.
ACK, NAK und passive Statuswerte werden diagnostiziert, weitere Antworten
nach Kommando gezählt. Keine Statusabfragen. Der Firmwarestand sendet
bei Status 15 Bytes mit Längenfeld 12. Restnullen werden übersprungen.
