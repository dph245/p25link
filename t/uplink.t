use strict;
use warnings;
use Test::More;
use MMDVM;
use Packets;
use P25NX;
use JSON::PP;
{
    package FakeUDP;
    sub send { return length $_[1] unless $main::fail; $! = 11; return undef }
}
our $fail;
no warnings 'redefine';
local *IO::Socket::IP::new = sub { bless {}, 'FakeUDP' };
local *IO::Select::new = sub { $_[1] };
local *P25Link::GetTickCount = sub { 1 };
local $Packets::TG{42} = {Mode=>'MMDVM', MMDVM_URL=>'127.0.0.2', MMDVM_Port=>1};
MMDVM::Init('t/host.ini');
Packets::Verbose(0);
Packets::SetLinkedTalkGroup(42);
Diagnostics::configure(1);
my $log = '';
{
    local *STDERR;
    open STDERR, '>', \$log or die;
    sub voice {
        my $data = "\x62" . ("A" x 21);
        local $Diagnostics::in_voice = Diagnostics::rf_frame("\xfe\x1a\x31\0".$data, shift);
        Packets::Tx_to_Network("\xfd\x03".$data);
    }
    Packets::SetValidNteworkTG(0);
    voice(1);
    Packets::SetValidNteworkTG(1);
    voice(1.02);
    Diagnostics::rf_frame("\xfe\x08\x31\0\0\x02\0\x25",1.04);
    MMDVM::Join(42);
    Diagnostics::written(1.05, 0);
    voice(1.1);
    $fail = 1;
    voice(1.12);
    Diagnostics::report(2);
}
my @rows = map { s/^P25Uplink //; decode_json($_) } split /\n/, $log;
is(scalar @rows,2,'stop separates rapid attempts');
is($rows[0]{invalid_tg},1,'blocked TG');
is($rows[0]{disconnected},1,'disconnected');
is($rows[1]{serial_voice},2,'voice only');
is($rows[1]{udp_sent},1,'excludes polls');
is($rows[1]{send_error},1,'send failed');
is($rows[1]{errno},11,'socket errno');
is($rows[1]{rf_gap_ms},80,'gap from previous observed voice');
is($rows[1]{since_tx_ms},50,'gap from last serial write');
ok($rows[1]{epoch_ms} > 1e12,'timestamp in milliseconds');
done_testing;
