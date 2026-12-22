use strict;
use warnings;
use Test::More;
use MMDVM;
use Packets;
my @queue = ("\xf0TEST") x 20;
{
    package SocketDouble;
    sub can_read { die if $_[1]; @queue ? ($_[0]) : () }
    sub recv { $_[1] = shift @queue; return 'peer' }
    sub send {}
    sub peerhost { '127.0.0.2' }
}
no warnings 'redefine';
local *IO::Socket::IP::new = sub { bless {}, 'SocketDouble' };
local *IO::Select::new = sub { $_[1] };
local *P25Link::GetTickCount = sub { 1 };
local $Packets::TG{42} = {MMDVM_URL=>'127.0.0.2', MMDVM_Port=>1};
local $Packets::Mode = 0;
MMDVM::Init('t/host.ini');
MMDVM::Join(42);
Diagnostics::configure(1);
MMDVM::Events();
is(scalar @queue,4,'bounded burst');
push @queue, '';
MMDVM::Events();
is(Diagnostics::snapshot()->{invalid},1,'empty UDP');
is(Diagnostics::snapshot()->{udp_rx},21,'all datagrams counted');
MMDVM::SetLinkedTG(0);
is(MMDVM::GetLinkedTG(),0,'unlink resets TG');
done_testing;
