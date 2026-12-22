use strict;
use warnings;
use Test::More;
use DVMStream;
my $a = "\xfe\x08\x31\x00\x62\xfe\x01\x02";
my $b = "\xfe\x04\x70\x31";
my $c = "\xfe\x05\x7f\x31\x01";
my $all = $a.$b.$c;
for my $n (0..length $all) {
    my $p = DVMStream->new;
    my @got = $p->feed(substr($all,0,$n),0);
    push @got,$p->feed(substr($all,$n),0.01);
    is_deeply(\@got,[$a,$b,$c],"split $n");
}
my $p = DVMStream->new;
is_deeply([$p->feed("noise\xfe\x02\xfe\x04\x31\x00".$b,0)],[$b],'resync invalid lengths');
$p->feed("\xfe\xf0\x31".$a,0);
is_deeply([$p->feed('',0.11)],[$a],'timeout recovers nested valid frame');
done_testing;
