use strict;
use warnings;
use Test::More;
use IO::Select;
use Serial;
use MMDVM;
use Packets;
plan skip_all => 'run against the DEB via tools/check.sh' if Serial->can('Service');

my (@udp, @writes, @waits, @polls);
{
    package HostPort;
    sub baudrate { die unless $_[1] == 115200 }
    sub databits {}
    sub parity {}
    sub stopbits {}
    sub handshake {}
    sub buffers {}
    sub datatype {}
    sub write { push @writes, $_[1]; return length $_[1] }
    sub send { push @polls, $_[1] }
    sub can_read { @udp ? ($_[0]) : () }
    sub recv { $_[1] = shift @udp }
    sub peerhost { '127.0.0.2' }
}

no warnings 'redefine';
local *Device::SerialPort::new = sub { bless {}, 'HostPort' };
local *IO::Socket::IP::new = sub { bless {}, 'HostPort' };
local *IO::Select::new = sub { $_[1] };
local *Quantar::GetHDLC_Handshake = sub () { 1 };
local *Serial::nanosleep = sub { push @waits, $_[0] };
local $Packets::Mode = 0;
local $Packets::TG{42} = {Scan=>1, MMDVM_URL=>'127.0.0.2', MMDVM_Port=>1};
Packets::SetLinkedTalkGroup(42);
{
    local *STDOUT;
    open STDOUT, '>', \my $log or die $!;
    Serial::Init('t/host.ini');
    Quantar::Init('t/host.ini');
    MMDVM::Init('t/host.ini');
    MMDVM::Join(42);
}
is(scalar @polls, 3, 'Join polls');
my @sizes = (22,14,(17)x6,16);
my @voice = map { chr($_) . ("\0" x ($sizes[($_-0x62)%9]-1)) } 0x62..0x73;
my @data = ("\x60TEST", "\x61TEST", @voice);
@udp = (@data, "\x80");
splice @udp, 6, 0, "\xf0TEST";
MMDVM::Events() for 1..scalar @udp;
is(scalar @udp, 0, 'all datagrams consumed');
my $end = pack 'C*', 0,2,4,0x25,11,(0)x5;
my @expected = map { pack('C4',254,4+length,49,0).$_ } @data,$end,$end;
is_deeply(\@writes, \@expected, 'headers, two LDUs and two EndTx frames in order');
is(scalar @waits, scalar @expected, 'blocking wait per write');
my $ns = 0;
$ns += $_ for @waits[2..10];
is(int($ns/1000),173333,'requested sleep in microseconds per LDU');

# Replay only order and frame lengths. The original timing remains in the fixture.
@writes = ();
@expected = ();
open my $pcap, '<', 't/fixtures/p25-test.pcap.txt' or die $!;
while (<$pcap>) {
    my ($us, $hex, $size) = split;
    my $op = hex $hex;
    my $data = chr($op) . ("\0" x ($size-1));
    push @udp, $data;
    next if $op == 0xf0;
    if ($op == 0x80) {
        push @expected, (pack('C4',254,14,49,0).$end) x 2;
        next;
    }
    push @expected, pack('C4',254,4+$size,49,0).$data;
}
MMDVM::Events() for 1..scalar @udp;
is_deeply(\@writes, \@expected, 'PCAP order, synthetic payloads and both call endings');
done_testing;
