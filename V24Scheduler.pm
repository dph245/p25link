package V24Scheduler;
use strict;
use warnings;
use Diagnostics;
use List::Util qw(max);

# The adapter adds address/control, reflected HDLC FCS and two flags.
# FD is the assumed peer address. Escapes occupy FIFO bytes, not wire bits.
my @crc;
for my $byte (0..255) {
    my $v = $byte;
    for (1..8) { $v = ($v >> 1) ^ (($v & 1) ? 0x8408 : 0) }
    push @crc, $v;
}
sub wire {
    my ($payload) = @_;
    my $hdlc = "\xfd\x03".$payload;
    my $fcs = 0xffff;
    for (unpack('C*',$hdlc)) { $fcs = ($fcs >> 8) ^ $crc[($fcs ^ $_) & 255] }
    $hdlc .= pack('v', $fcs ^ 0xffff);
    my $bits = unpack('b*',$hdlc);
    my $stuff = () = $bits =~ /11111/g;
    my $esc = $hdlc =~ tr/\x7d\x7e//;
    return (length($bits)+$stuff+16, length($hdlc)+$esc+2);
}

sub new {
    my ($class,$port) = @_;
    return bless {port=>$port, queue=>[], due=>0, earliest=>0, drain=>0},$class;
}
sub failed { $_[0]->{failed} }
sub empty { !@{$_[0]->{queue}} }
sub deadline { max($_[0]->{due}, $_[0]->{earliest}) }
sub ready { !$_[0]->failed && $_[0]->empty && $_[1]+1e-9 >= $_[0]->deadline }

sub enqueue {
    my ($s,$hdlc,$restart,$owner) = @_;
    return if $s->{failed};
    if (@{$s->{queue}} >= 32) {
        Diagnostics::count('serial_overflow');
        return;
    }
    if (length($hdlc) < 2 || length($hdlc) > 253) {
        Diagnostics::count('serial_invalid');
        return;
    }
    my $payload = substr($hdlc,2);
    my ($bits,$bytes) = wire($payload);
    my $op = length($payload) ? ord($payload) : 0;
    my $frame = pack('C4',0xfe,4+length($payload),0x31,0).$payload;
    push @{$s->{queue}}, {frame=>$frame, offset=>0, restart=>$restart,
        voice=>($op>=0x62 && $op<=0x73), bits=>$bits, bytes=>$bytes, owner=>$owner};
    return 1;
}

sub cancel {
    my ($s,$owner) = @_;
    # Finish a partial frame before any other data can use the byte stream.
    @{$s->{queue}} = grep { $_->{offset} || ($_->{owner}//'') ne $owner } @{$s->{queue}};
}

sub fail {
    my ($s) = @_;
    Diagnostics::count('write_error');
    $s->{failed} = 1;
    $s->{queue} = [];
    warn "DVM write failed; TX disabled until transport reinitialization\n";
    return;
}

sub service {
    my ($s,$now) = @_;
    my $item = $s->{queue}[0] or return;
    return if $now+1e-9 < $s->deadline;

    # Charge UART and 8 ms USB latency before the first drain. Even if
    # every outstanding octet is escaped, keep 128 of 1110 bytes reserved.
    my $uart = length($item->{frame}) * 10 / 115200;
    my $pending = max(0,$s->{drain}-$now);
    if ($pending*2400 + $item->{bytes} > 982) {
        Diagnostics::count('fifo_throttle');
        return;
    }
    $item->{since} //= $now;
    if ($now - $item->{since} >= 0.050) {
        Diagnostics::count('write_timeout');
        return $s->fail;
    }
    my $remaining = substr($item->{frame}, $item->{offset});
    local $! = 0;
    my $n = $s->{port}->write($remaining);
    if (!defined $n || $n < 0) {
        return if $!{EAGAIN} || $!{EWOULDBLOCK} || $!{EINTR};
        return $s->fail;
    }
    return $s->fail if $n > length($remaining);
    if ($n < length($remaining)) {
        $item->{offset} += $n;
        Diagnostics::count('partial_write');
        return;
    }
    shift @{$s->{queue}};
    my $wire = $item->{bits}/9600;
    $s->{drain} = max($s->{drain}, $now+$uart+0.008) + $wire;
    Diagnostics::level('fifo_bound_bytes', int(($s->{drain}-$now)*2400+1));
    my $period = $item->{voice} ? 0.020 : $wire;
    my $late = $now-$s->{due};
    if ($s->{due} && $late > 0.002 && $s->{voice} && $item->{voice}) {
        Diagnostics::count('deadline_miss');
    }
    # Keep absolute phase for ordinary scheduler jitter. Rebase after stalls.
    my $base = !$s->{due} || $late > 0.010 ? $now : $s->{due};
    $s->{due} = $base + $period;
    $s->{earliest} = $now + max($uart, $period*0.75);
    $s->{voice} = $item->{voice};
    Diagnostics::written($now, $item->{voice});
    Quantar::Start_RR_Timer() if $item->{restart};
    return 1;
}
1;
