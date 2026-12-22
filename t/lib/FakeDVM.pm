package FakeDVM;
use strict;
use warnings;
use Serial;
use MMDVM;
use Packets;
use List::Util qw(max);

sub run {
    my ($code) = @_;
    my $self = bless {now=>0, udp=>[], fifo=>[], used=>0, peak=>0, drain=>0,
                      writes=>0, rx=>[], received=>[], latency=>0.008}, __PACKAGE__;
    no warnings 'redefine';
    local *P25Link::GetTickCount = sub { $self->{now} };
    local *Device::SerialPort::new = sub { $self };
    local *IO::Socket::IP::new = sub { $self };
    local *IO::Select::new = sub { $self };
    local $Packets::Mode = 0;
    local $Packets::TG{42} = {Scan=>1,MMDVM_URL=>'127.0.0.2',MMDVM_Port=>1};
    local $Packets::UseRemoteCourtesyTone = 1;
    local $Packets::Pending_CourtesyTone = 0;
    Packets::SetLinkedTalkGroup(42);
    Packets::Verbose(0);
    {
        local *STDOUT;
        open STDOUT,'>',\my $log or die $!;
        Serial::Init('t/host.ini');
        Quantar::Init('t/host.ini');
        Quantar::HDLC_SABM_Timer();
        MMDVM::Init('t/host.ini');
        MMDVM::Join(42);
    }
    Diagnostics::configure(1);
    $code->($self);
}

sub baudrate { die unless $_[1]==115200 }
sub databits {}
sub parity {}
sub stopbits {}
sub handshake {}
sub buffers {}
sub datatype {}
sub send { push @{$_[0]{sent}}, $_[1] }
sub close {}
sub can_read { @{$_[0]{udp}} ? ($_[0]) : () }
sub peerhost { '127.0.0.2' }
sub recv { $_[1] = shift @{$_[0]{udp}}; return 'peer' }
sub read {
    my $chunk = shift @{$_[0]{rx}} // '';
    return (length($chunk),$chunk);
}
sub step {
    my ($s,$now,@data) = @_;
    die "clock reversed" if $now < $s->{now};
    $s->{now} = $now;
    push @{$s->{udp}}, @data;
    MMDVM::Events();
    MMDVM::Service();
    Serial::Service();
}

# Independent bitwise FCS and stuffing calculation. Charge the full escaped
# frame until its last bit drains, conservatively rounding FIFO use upward.
sub write {
    my ($s,$data) = @_;
    my $payload = substr($data,4);
    die 'DVM framing' unless substr($data,0,4) eq pack('C4',254,length($data),49,0);
    my $hdlc = "\xfd\x03".$payload;
    my $crc = 65535;
    for my $byte (unpack('C*',$hdlc)) {
        $crc ^= $byte;
        for (1..8) { $crc = ($crc >> 1) ^ ($crc & 1 ? 0x8408 : 0) }
    }
    $hdlc .= pack('v',65535 ^ $crc);
    my $stuffed = unpack('b*',$hdlc);
    $stuffed =~ s/11111/111110/g;
    my $cost = length($hdlc)+2+($hdlc =~ tr/\x7d\x7e//);
    my $arrival = $s->{now}+length($data)*10/115200+$s->{latency};
    my $fifo = $s->{fifo};
    while (@$fifo && $fifo->[0][0] <= $arrival) {
        $s->{used} -= shift(@$fifo)->[1];
    }
    $s->{used} += $cost;
    $s->{peak} = max($s->{peak},$s->{used});
    die "FIFO overflow" if $s->{used} > 1110;
    $s->{drain} = max($arrival,$s->{drain}) + (length($stuffed)+16)/9600;
    push @$fifo, [$s->{drain},$cost];
    $s->{writes}++;
    if ($s->{sink}) { $s->{sink}->($payload,$s->{now}) }
    else { push @{$s->{received}}, $payload }
    return length $data;
}

sub voice {
    my ($i) = @_;
    my @sizes = (22,14,(17)x6,16);
    return chr(0x62+$i%18) . substr(pack('N', $i) x 6,0,$sizes[$i%9]-1);
}
1;
