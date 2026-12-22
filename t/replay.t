use strict;
use warnings;
use Test::More;
use lib 't/lib';
use FakeDVM;
use Config::IniFiles;
use P25NX;
use Recorder;
my $end = pack('C*',0,2,4,0x25,11,(0)x5);

sub replay {
    my ($label, $events, $expected) = @_;
    FakeDVM::run(sub {
        my ($s) = @_;
        my $last = $events->[-1][0];
        my $i = 0;
        for my $tick (0..int($last*1000)+1500) {
            my $t = $tick/1000;
            my @packets;
            while ($i < @$events && $events->[$i][0] <= $t) {
                push @packets, $events->[$i++][1];
            }
            $s->{latency} = (2+($tick%9))/1000;
            $s->step($t,@packets);
        }
        is_deeply($s->{received},$expected,"$label exact output");
        my $stats = Diagnostics::snapshot();
        is($stats->{$_}//0,0,"$label $_") for qw(overflow underrun missing invalid deadline_abort);
        ok(!MMDVM::Busy() && Serial::Empty(),"$label drained");
        is($Packets::Pending_CourtesyTone,2,"$label courtesy");
        note "$label max depth $stats->{depth_max}, FIFO $s->{peak} bytes";
    });
}

for my $jitter (0,24) {
    my (@events,@expected);
    for my $i (0..179) {
        my $t = (int($i/3)*60 + ($i>=45 && $i<48 ? $jitter : 0))/1000;
        push @events,[$t,FakeDVM::voice($i)];
        push @expected,FakeDVM::voice($i);
        push @events,[$t,"\xf0TEST"] if $i==80;
    }
    push @events,[3.6,"\x80"];
    push @expected,$end,$end;
    replay($jitter ? '84 ms' : 'triples',\@events,\@expected);
}

open my $f,'<','t/fixtures/p25-test.pcap.txt' or die $!;
my (@events,@expected);
while (<$f>) {
    my ($us,$hex,$size) = split;
    my $op = hex $hex;
    my $data = chr($op).("\0"x($size-1));
    push @events,[$us/1e6,$data];
    next if $op==0xf0;
    if ($op==0x80) { push @expected,$end,$end }
    else { push @expected,$data }
}
replay('PCAP',\@events,\@expected);

my $ini = Config::IniFiles->new(-file=>'speech.ini') or die;
for my $section ('Local','QuindarToneEnd') {
    FakeDVM::run(sub {
        my ($s) = @_;
        my @speech = $ini->val($section,'byte');
        my @target = map { substr(P25Link::HexString_2_Bytes($_),2) } @speech;
        ok(@target>10,"$section present");
        Serial::Play(\@speech);
        $s->step($_/1000) for 0..4000;
        is_deeply($s->{received},\@target,"$section payloads");
        is(Serial::Owner(),'','local owner released');
    });
}

FakeDVM::run(sub {
    my ($s) = @_;
    $s->step(0,map { FakeDVM::voice($_) } 0..11);
    $s->step(.11);
    $s->step(.11+$_/1000) for 1..100;
    is_deeply($s->{received},[FakeDVM::voice(0),$end,$end],'deadline abort');
    is(Diagnostics::snapshot()->{deadline_abort},1,'deadline abort counted');
});
FakeDVM::run(sub {
    my ($s) = @_;
    $s->step(0,map { FakeDVM::voice($_) } 0..11);
    Packets::SetLinkedTalkGroup(43);
    $s->step($_/1000) for 1..200;
    is_deeply($s->{received},[FakeDVM::voice(0),$end,$end],'TG change cancels stale data');
});
FakeDVM::run(sub {
    my ($s) = @_;
    my @rx;
    no warnings 'redefine';
    local *Quantar::HDLC_Rx = sub { push @rx, $_[0] };
    $s->{rx} = ["\xfe\x05","\x31\x00\x62\xfe\x04\x70\x31\xfe\x05\x31\x00\x63"];
    Serial::Read() for 1..2;
    is_deeply(\@rx,["\xfd\x03\x62","\xfd\x03\x63"],'serial dispatch');
    is(Diagnostics::snapshot()->{response_70},1,'ACK counted');
});
FakeDVM::run(sub {
    my ($s) = @_;
    my @a = ("\x60".("a"x29),"\x61".("b"x21),FakeDVM::voice(0));
    my @b = (FakeDVM::voice(0),FakeDVM::voice(1));
    $s->step(0,@a,"\x80",@b,"\x80");
    $s->step($_/1000) for 1..300;
    is_deeply($s->{received},[@a,$end,$end,@b,$end,$end],'two calls with headers and queued tails');
    is(Diagnostics::snapshot()->{end_tx},2,'two completions');
});
FakeDVM::run(sub {
    my ($s) = @_;
    $s->step(0,map { FakeDVM::voice($_) } 0..11);
    Quantar::SetLocalRx(1);
    $s->step(.02);
    Quantar::SetLocalRx(0);
    $s->step(.04);
    is($s->{writes},1,'local RX takes priority, stale speech discarded');
});
FakeDVM::run(sub {
    my ($s) = @_;
    $s->step(0,FakeDVM::voice(0),FakeDVM::voice(2),"\x80");
    $s->step($_/1000) for 1..200;
    is_deeply($s->{received},[FakeDVM::voice(0),$end,$end],'no invented missing frame');
    is($Packets::Pending_CourtesyTone,0,'no courtesy after abort');
});
FakeDVM::run(sub {
    my ($s) = @_;
    $s->{rx} = ["\xfe\x0c\x01\x48".("\0"x6)."\x03\0".("\0"x3)."\xfe\x05\x7f\x31\x02"];
    Serial::Read();
    is(Diagnostics::snapshot()->{vcp_free_units},3,'passive VCP status only');
    is(Diagnostics::snapshot()->{nak_reason},2,'NAK after status padding');
    is($s->{writes},0,'no active status query');
});
FakeDVM::run(sub {
    my ($s) = @_;
    for my $i (0..1999) {
        my $data = FakeDVM::voice($i);
        substr($data,1) = "\xff" x (length($data)-1);
        $s->step($i/50,$data);
    }
    $s->step(40,"\x80");
    $s->step(40+$_/1000) for 1..1200;
    ok(Diagnostics::snapshot()->{fifo_throttle},'bit-stuffing overload throttled');
    cmp_ok($s->{peak},'<',1110,'overload remains bounded');
    ok(!MMDVM::Busy(),'overloaded call terminated');
    note "overload peak $s->{peak} bytes";
});

FakeDVM::run(sub {
    my ($s) = @_;
    no warnings 'redefine';
    local *Recorder::RecorderBytes_2_HexString = sub {};
    $Packets::TG{42}{Mode} = 'MMDVM';
    Packets::SetValidNteworkTG(1);
    $s->{sent} = [];
    my $voice = FakeDVM::voice(1);
    $s->{rx} = ["\xfe\x12\x31\x00".$voice];
    Serial::Read();
    is_deeply($s->{sent},[$voice],'DVM through Quantar and Packets to MMDVM');
    ok(Quantar::GetLocalRx(),'RF reception state');
    $s->{now} = 2.01;
    Packets::TxLossTimeout_Timer();
    ok(!Quantar::GetLocalRx(),'local timeout');
});
FakeDVM::run(sub {
    my ($s) = @_;
    Diagnostics::configure(0);
    $s->step(0,FakeDVM::voice(0),"\x80");
    $s->step($_/1000) for 1..100;
    is_deeply($s->{received},[FakeDVM::voice(0),$end,$end],'playout with diagnostics off');
    is_deeply(Diagnostics::snapshot(),{},'no disabled metrics');
});
done_testing;
