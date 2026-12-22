use strict;
use warnings;
use Test::More;
use JSON::PP;
use Diagnostics;
use DVMStream;
my $parser = DVMStream->new;
sub debug_frame {
    my ($cmd, $text, @words) = @_;
    my $body = $text . pack('n*', @words);
    my $data = pack('CCC', 254, length($body)+3, $cmd) . $body;
    for my $byte (split //, $data) {
        Diagnostics::dvm_debug($_) for $parser->feed($byte, 1);
    }
}
my $log = '';
my $status = 'V24 peer connected. Frames RX/TX/ER:';
{
    local *STDERR;
    open STDERR, '>', \$log or die;
    Diagnostics::configure(0);
    debug_frame(241,'disabled');
    Diagnostics::configure(1);
    debug_frame(241,'HDLC frame sync lost');
    debug_frame(241,'HDLC RX now synced');
    debug_frame(242,'Connected to HDLC peer',253);
    debug_frame(243,'test',65535,256);
    debug_frame(244,$status,65534,33000,4);
    debug_frame(244,$status,3,33100,6);
    debug_frame(241,'HDLC reset');
    debug_frame(244,$status,1,1,1);
    debug_frame(245,'four',1,2,3,4);
    debug_frame(244,'bad');
    debug_frame(241,"unsafe\n");
}
my @rows = map { s/^P25DVM //; decode_json($_) } split /\n/, $log;
is(scalar @rows,9,'only valid enabled frames');
is($rows[0]{event},'lost','loss');
is($rows[1]{event},'synced','recovery');
ok($rows[0]{epoch_ms} > 1e12,'milliseconds');
is_deeply($rows[2]{values},[253],'peer');
is_deeply($rows[3]{values},[-1,256],'signed');
is_deeply([@{$rows[4]}{qw(rx tx errors)}],[65534,33000,4],'unsigned counters');
is_deeply([@{$rows[5]}{qw(rx_delta tx_delta errors_delta)}],[5,100,2],'wrap');
ok(!exists $rows[7]{rx_delta},'reset clears baseline');
is_deeply($rows[8]{values},[1,2,3,4],'four values');
is(Diagnostics::snapshot()->{debug_invalid},2,'corrupt frames');
done_testing;
