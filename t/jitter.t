use strict;
use warnings;
use Test::More;
use MMDVMJitter;
use Diagnostics;
Diagnostics::configure(1);
sub voice {
    my ($i) = @_;
    my @size = (22,14,(17)x6,16);
    chr(0x62+$i%18) . (chr($i) x ($size[$i%9]-1));
}
my $q = MMDVMJitter->new(200,1000);
sub feed { $q->receive(42, /^\d+$/ ? voice($_) : $_, 0) for @_ }
feed("\x60".("a"x29),"\x61".("b"x21),0,1,1,3,2,4,"\xf0",5..8);
ok(!defined $q->take(0),'pre-roll');
feed(9..20,"\x80",0,1,"\x80");
my @out;
while ($q->busy) { push @out,scalar $q->take(0) }
is_deeply(\@out,["\x60".("a"x29),"\x61".("b"x21),(map { voice($_) } 0..20),"\x80",voice(0),voice(1),"\x80"],'poll, reorder, LDUs, wrap and back-to-back calls');
is(Diagnostics::snapshot()->{duplicate},1,'duplicate');
feed(0,2,3,4,5,1,"\x80");
is($q->take(0),voice(0),'valid prefix');
is($q->take(0),"\x80",'missing abort');
is(Diagnostics::snapshot()->{late},1,'late rejected');
is(Diagnostics::snapshot()->{missing},1,'gap');
feed(0..50);
is($q->depth,0,'overflow discards call');
is(Diagnostics::snapshot()->{overflow},1,'overflow counted');
$q->reset;
feed(0..9);
$q->receive(43,voice(10),0);
is($q->depth,10,'other TG rejected');
$q->take(0) for 1..10;
is($q->take(0),"\x80",'controlled underrun');
feed(11,12);
is($q->depth,0,'quarantined until boundary');
feed("\x80",0);
is($q->take(0.6),voice(0),'short call timeout');
is($q->take(0.62),"\x80",'timeout terminates');
ok(!eval { MMDVMJitter->new(200,100); 1 },'invalid settings rejected');
feed("\x60bad","\x62","\x80bad");
is(Diagnostics::snapshot()->{invalid},3,'reject malformed headers, voice and terminator');
done_testing;
