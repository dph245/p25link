use strict;
use warnings;
use Test::More;
use V24Scheduler;
use Diagnostics;
use Errno qw(EAGAIN EINTR EIO);
Diagnostics::configure(1);
{
    package Writer;
    sub write {
        my ($self,$data) = @_;
        my $n = shift @{$self->{plan}} // length $data;
        if ($n < 0) { $! = -$n; return undef }
        $self->{bytes} .= substr($data,0,$n);
        return $n;
    }
}
my $port = bless {plan=>[2,-EAGAIN,-EINTR,1]}, 'Writer';
my $s = V24Scheduler->new($port);
my $payload = "\x62".("a"x21);
$s->enqueue("\xfd\x03".$payload);
$s->service($_/1000) for 0..4;
is($port->{bytes},"\xfe\x1a\x31\x00".$payload,'resume offset');
is(Diagnostics::snapshot()->{partial_write},2,'two partial writes');
$s->enqueue("\xfd\x03".$payload) for 1..2;
ok(!$s->service(.010),'not due');
ok($s->service(.105),'late frame');
ok(!$s->service(.106),'no catch-up burst');
is(Diagnostics::snapshot()->{deadline_miss},1,'deadline counted');
for my $plan ([0],[-EIO]) {
    my $bad = V24Scheduler->new(bless {plan=>$plan},'Writer');
    $bad->enqueue('abc');
    local $SIG{__WARN__} = sub {};
    $bad->service(0);
    $bad->service(.051);
    ok($bad->failed,'hard error or timeout locks transport');
}
done_testing;
