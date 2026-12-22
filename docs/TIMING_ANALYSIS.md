# AP0 · Zeitverhalten

Reproduktion mit `python3 tools/metrics.py`. Alle Abstände in ms, nur Sprache.
Sequenzfehler zählen unerwartete Übergänge, keine geschätzten Verlustmengen.

|Quelle|Records|Median|Mittel|Maximum|Sequenzfehler|
|---|---:|---:|---:|---:|---:|
|PCAP kurz|36|1,868|15,542|233,615|0|
|PCAP lang|300|5,852|19,753|83,997|0|
|Strace reduziert Netz|195|22,134|22,511|74,395|0|
|Strace reduziert lokal|45|19,765|19,888|23,939|0|
|Strace ausführlich|236|36,238|35,853|131,672|12|

Die PCAP-Datei enthält 361 Datagramme an 41020, davon 336 Sprachrecords,
23 Polls und zwei Terminatoren. Die Auswahl weicht von den 305 Paketen
im Auftrag ab. Der lange Call enthält einen Poll. Im kurzen Call liegt
die längste Lücke nach vier Records. Entscheidend für eine hypothetische
Ausgabe ab erstem Empfang plus Vorlauf ist max(t[i] − t[0] − i × 20 ms).
Das ergibt 153,970 bzw. 23,938 ms. Eine einzelne Lücke über 200 ms
beweist daher keinen Unterlauf. Zehn verfügbare Frames als Startkriterium
können den Start zusätzlich verschieben.

Die reduzierten write-Aufrufzeiten ergeben 44,42 bzw. 50,28 Records/s.
Die maximale Abweichung vom Soll beträgt im Netz 487,130 ms.
Tracing beeinflusst die Messung. Die Werte zeigen weder den synchronen
FIFO-Stand noch einen kausalen Zusammenhang mit dem Senderabfall.

## Quellbefunde am identischen Übertragungspfad

1. MMDVM.pm Events liest pro bereitem Socket einmal (can_read bis 3 ms).
   Rx leitet synchron weiter. Kein Vorlauf. Weitere MainLoop-Aufgaben
   und Socket-Wartezeiten verbrauchen dasselbe Zeitbudget.
2. Serial.pm Tx ignoriert write-Rückgabe und schläft nach jedem Paket.
   Die Test-LDU umfasst 154 Nutzbytes plus 9 × 6 kalkulierte Bytes.
   208 × 8 / 9600 s ergeben 173,333 ms, nur 6,667 ms Rest für neun
   Schleifendurchläufe. Der Test misst die angeforderten Sleeps, keine Laufzeit.
3. P25Link.pm GetTickCount verkettet gettimeofday. Bei 99 999 → 100 000 µs
   wird aus dem Nachkommateil .99999 plötzlich .100000. Zusätzlich kann
   die Systemzeit springen.
4. Serial.pm Read verlangt FE und exakte Übereinstimmung von read-Länge
   und Längenbyte. Es fehlen Restpuffer und Schleife. Nur 31 wird weitergeleitet.
5. MMDVM.pm Rx überschreibt Prev_UI und OldBuffer bei F0. Der Vergleich
   unterhalb 73 überspringt auch die Wrap-Prüfung. Nur unmittelbar identische
   Daten werden unterdrückt. Eine Warnung verhindert keine falsche Ausgabe.
6. Firmware fw/v24 unter src/vcp.c, hdlc.c, sync.c und inc/config.h,
   hdlc.h, sync.h. CMD_P25_DATA → HDLCSendUI ergänzt zwei Bytes,
   FCS zwei weitere und FRAME_SPACING zwei Flags. Sync fügt Bits ein,
   bei leerem FIFO kommt ein Flag. SYNC_TX_BUF_LEN beträgt 3 × 370 = 1110
   Bytes inklusive interner Escape-Darstellung. SYNC_TX_DELAY ist mit 32 ms
   definiert, keine Verwendung im geprüften src gefunden. Status berechnet
   freie Frames aus vcpRxFifo und kann diesen bei niedrigem Freiraum löschen.
   Keine aktiven Statusabfragen.

Eine LDU hat 1728 Leitungstakte, davon rechnerisch 1664 vor Bitstuffing.
Die übrigen 64 Bits sind keine garantierte Reserve. Der USB-Header gehört
nur zur UART-Rechnung (10 Bits/Byte bei 8N1). Dauerhaft über 1728 Bits
pro LDU ist 50/s ohne Rückstau physikalisch unmöglich.

## AP6 · Messergebnisse der Simulation

|Eingang|Sprachrecords|Maximale Queue|FIFO-Spitze|Jitter-Unterläufe|
|---|---:|---:|---:|---:|
|20-ms-Raster|100000|10|62 Bytes|0|
|Dreiergruppen|180|12|58 Bytes|0|
|Dreiergruppen mit 84 ms Lücke|180|12|58 Bytes|0|
|Beide PCAP-Rufe|336|21|50 Bytes|0|

Langzeittest auf x86-64 mit virtueller Uhr. Erster bis letzter Record
1999,98 s für 99999 Intervalle, entsprechend 50/s oder 180 ms je LDU.
Keine erkannten Verluste, Überläufe oder Deadlineverletzungen. RSS nach
10000 Records 26372 KiB, am Ende 26376 KiB im protokollierten Lauf.
Die Werte schwanken je Prozess. Der absichtliche Überlastfall mit 2000
Records und FF-Füllung erzwingt Bitstuffing, löst die Drosselung aus
und erreicht 444 von 1110 Bytes. Hier ist ein Abbruch zulässig.

Die Queue-Unterläufe werden im Host gemessen. Frei werdende synchrone
FIFO-Zeit kann die Firmware mit Flags füllen. Die Simulation beweist
weder eine dauerhaft gefüllte Leitung noch einen ununterbrochenen Träger.

## Kurze Ziffernansagen

Die IMBE-Daten der zehn Ziffern in Git und im DEB sind identisch.
Für die Offline-Analyse wurden die 88 Bits je Record mit mbelib
(9a04ed5, mbe_processImbe4400Dataf) dekodiert. Die mittlere Leistung
je 160 Samples wurde mit dem lautesten Frame der jeweiligen Ziffer
verglichen. Die entfernten Abschnitte lagen mindestens 45 dB darunter.
Der Decoder wird zur Laufzeit nicht benötigt.

| Ziffer | Frames vorn entfernt | Frames hinten entfernt |
|---|---:|---:|
| 0, 1, 4, 5, 8, 9 | 18 | 0 |
| 2, 3 | 14 | 4 |
| 6 | 12 | 6 |
| 7 | 9 | 9 |

Die verbleibenden IMBE-Blöcke werden in die passende LDU-Position
eingesetzt. Die Kürzung um 18 Frames lässt die Phasenfolge an jeder
Zifferngrenze erhalten. t/short-prompts.t vergleicht die Sprachbytes
und Zeitabstände mit der Originalaufnahme. Die akustische Beurteilung
der verkürzten Variante am Empfänger steht noch aus.

### RF to MMDVM diagnostics (local preparation)

With Diagnostics enabled, P25Uplink summarizes serial bursts by Unix start
time (epoch_ms). rf_gap_ms measures from the previous observed serial voice,
header or start to the new burst. since_tx_ms measures from the most recent
serial write, including announcements. Neither measures physical PTT release. Start/stop controls or a 500 ms gap separate bursts. Missing controls
can merge fast retries or split a call. No serial start, header or voice means
no row, so compare against independently noted PTT times. Only voice opcodes
0x62–0x73 contribute to serial_voice, routing, mmdvm and UDP counters.
tg_decoded counts group selections. local_only and invalid_tg explain early
returns. For MMDVM v1, compare mmdvm with udp_sent, disconnected, short_send
and send_error (errno is the last error). A successful send means the local
socket accepted the datagram. Confirm egress independently on UDP port 41020.
No audio, radio IDs or destination addresses are logged by this diagnostic.

### DVM debug stream

P25DVM records the host reception time (epoch_ms), command and printable
firmware text for F1 through F5. Sync events are also counted in P25Stats.
F4 RX/TX/ER reports contain the low 16 bits of valid HDLC frames received,
transmitted frames and total minus valid received frames. Deltas are modulo
65536 between status reports, not per PTT. A board reboot can invalidate a
delta. Reset messages clear the comparison baseline. Use the timestamps
alongside P25Uplink and separately noted PTT attempts.
