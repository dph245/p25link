use strict;
use warnings;
use Test::More;
use DVMStartup;
use DVMStream;
my ($clock, @calls, @chunks, $fail);
{
    package Port;
    sub write_settings { push @calls,'settings'; 1 }
    sub dtr_active { push @calls,"DTR $_[1]"; 1 }
    sub rts_active { push @calls,"RTS $_[1]"; !$fail }
    sub purge_rx { push @calls,'flush'; 1 }
    sub write { push @calls,unpack('H*',$_[1]); length $_[1] }
    sub read { my $s = shift(@chunks) // ''; (length $s,$s) }
}
no warnings 'redefine';
local *DVMStartup::now = sub { $clock };
local *DVMStartup::pause = sub { $clock += $_[0] };
my $port = bless {},'Port';
sub boot { DVMStartup::normal_boot($port,DVMStream->new,$_[0]) }
$clock=0;
boot(0);
is_deeply(\@calls,[],'disabled leaves lines alone');
my $desc="DVM-V24-V2 FW V2.2.0-quantar.1 (4153573b)\0";
my $reply=pack('C5',254,21+length($desc),0,4,2).('X'x16).$desc;
my $event="\xfe\x05\xf1ok";
@chunks=($event.substr($reply,0,10),substr($reply,10).$event);
my @pending=boot(1);
is_deeply(\@pending,[$event,$event],'preserve frames on both sides of split reply');
is_deeply(\@calls,[qw(settings),'DTR 0','RTS 0','flush','DTR 1','RTS 0','fe0300'],'normal boot and read-only probe');
is($clock,0.35,'reset and boot delay');
@calls=();
eval {boot(1)};
like($@,qr/no V2 version/,'silent device fails closed');
is(scalar(grep {$_ eq 'fe0300'} @calls),6,'bounded version retries');
$reply =~ s/V24-V2/V24-V1/;
@chunks=($reply);
eval {boot(1)};
like($@,qr/unexpected version/,'wrong device rejected');
$fail=1;
@calls=();
eval {boot(1)};
like($@,qr/release RTS/,'line control failure');
is_deeply(\@calls,['settings','DTR 0','RTS 0'],'no reset when boot mode unknown');
done_testing;
