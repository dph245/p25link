"""Extract relative microseconds, opcode and length only. Run at capture site."""
import re
import struct
import sys

def pcap(stream):
    header = stream.read(24)
    assert header[:4] == b'\xd4\xc3\xb2\xa1' and int.from_bytes(header[20:], 'little') == 276
    while record := stream.read(16):
        sec, us, size, _ = struct.unpack('<4I', record)
        packet = stream.read(size)
        if packet[:2] != b'\x08\x00':
            continue
        ip = packet[20:]
        if ip[9] != 17 or int.from_bytes(ip[6:8], 'big') & 0x3fff:
            continue
        udp = ip[(ip[0] & 15)*4:]
        _, port, length = struct.unpack('!3H', udp[:6])
        if port == 41020 and 8 < length <= len(udp):
            yield sec*1000000+us, udp[8], length-8

def trace(stream):
    for line in stream:
        match = re.match(rb'(\d+)\.(\d{6}) write\(8(?:<.*?>)?, "([^"]+)", (\d+)\) = (\d+)', line)
        if match:
            sec, us, data, size, written = match.groups()
            if size == written and data.startswith(b'\\xfe') and len(data) >= 20:
                yield int(sec)*1000000+int(us), int(data[18:20],16), int(size)

start = None
with open(sys.argv[1], 'rb') as stream:
    for timestamp, op, size in (pcap if sys.argv[1].endswith('.pcap') else trace)(stream):
        if 0x60 <= op <= 0x73 or op in (0x80,0xf0):
            if start is None:
                start = timestamp
            print(timestamp-start, '%02x' % op, size)
