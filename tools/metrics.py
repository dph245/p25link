from pathlib import Path
from statistics import median, mean

def voice(name):
    with (Path('t/fixtures') / (name + '.txt')).open() as data:
        return [(int(t), int(o, 16)) for t, o, size in map(str.split, data)
                if '62' <= o <= '73']

def report(label, rows):
    pairs = list(zip(rows, rows[1:]))
    gaps = [b-a for (a,_),(b,_) in pairs]
    errors = sum(q != 0x62+(p-0x61)%18 for (_,p),(_,q) in pairs)
    lag = max(t-rows[0][0]-20000*i for i,(t,_) in enumerate(rows))
    print(label, len(rows), median(gaps), round(mean(gaps),2), max(gaps), errors, lag)

print('source records median_us mean_us max_us sequence_errors max_lag_us')
udp = voice('p25-test.pcap')
light = voice('p25-strace-light.log')
# Boundaries in these specific captures (terminator and local header).
report('UDP-short',udp[:36])
report('UDP-long',udp[36:])
report('network',light[:195])
report('local',light[195:])
report('full',voice('p25-strace.log'))
