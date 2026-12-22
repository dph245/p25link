use strict;
use warnings;
use Test::More;
use lib 't/lib';
use FakeDVM;
sub rss {
    open my $fh,'<','/proc/self/status' or return;
    while (<$fh>) { return $1 if /^VmRSS:\s+(\d+)/ }
    return;
}
FakeDVM::run(sub {
    my ($s) = @_;
    my ($count,$ends,$first,$last,$warm) = (0,0);
    $s->{sink} = sub {
        my ($data,$t) = @_;
        if (ord($data)==0) {
            die 'early end' unless $count == 100000;
            $ends++;
            return;
        }
        die "wrong frame $count" unless $data eq FakeDVM::voice($count);
        $first //= $t;
        $last = $t;
        $count++;
    };
    for my $i (0..99999) {
        $s->step($i/50, FakeDVM::voice($i));
        $warm = rss() if $i == 10000;
    }
    $s->step(2000,"\x80");
    $s->step(2000+$_/1000) for 1..400;
    my $end = rss();
    my $stats = Diagnostics::snapshot();
    is($count,100000,'all voice frames in order');
    is($ends,2,'two final writes');
    cmp_ok(abs($last-$first-1999.98),'<',0.00001,'50/s without drift');
    is($stats->{depth},0,'drained');
    is($stats->{depth_max},10,'bounded queue');
    is($stats->{$_}//0,0,$_) for qw(overflow underrun missing late deadline_miss fifo_throttle);
    cmp_ok($s->{peak},'<',1110,'FIFO within bounds');
    if (defined $end && defined $warm) {
        cmp_ok($end-$warm,'<',4096,'RSS growth under 4 MiB after warm-up');
        note "RSS $warm -> $end KiB";
    }
    note "FIFO $s->{peak} bytes, elapsed ".($last-$first)." s";
});
done_testing;
