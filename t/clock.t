use strict;
use warnings;
use Test::More;
use P25Link;
use Diagnostics;
my $a = P25Link::GetTickCount();
{
    no warnings 'redefine';
    local *Time::HiRes::gettimeofday = sub { die 'wall clock accessed' };
    cmp_ok(P25Link::GetTickCount(), '>=', $a, 'monotonic independent of wall clock');
}
Diagnostics::configure(0);
Diagnostics::count('off');
is_deeply(Diagnostics::snapshot(), {}, 'disabled');
Diagnostics::configure(1);
Diagnostics::written(3.99);
Diagnostics::written(4.01);
is(Diagnostics::snapshot()->{tx_us_max},20000,'second boundary');
{
    no warnings 'redefine';
    my $now = 10.9;
    local *P25Link::GetTickCount = sub { $now };
    local $Packets::Mode = 0;
    Quantar::Init('t/host.ini');
    Quantar::HDLC_SABM_Timer();
    $now = 22;
    Quantar::HDLC_Connection_WD_Timer();
    ok(Quantar::GetHDLC_Handshake(),'DVM handles keepalive');
    local $Packets::Mode = 1;
    Quantar::Start_Connection_WD_Timer();
    $now = 31.9;
    Quantar::HDLC_Connection_WD_Timer();
    ok(Quantar::GetHDLC_Handshake(),'watchdog before expiry');
    $now = 32;
    Quantar::HDLC_Connection_WD_Timer();
    ok(!Quantar::GetHDLC_Handshake(),'watchdog expires despite polling');
}
done_testing;
