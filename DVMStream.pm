package DVMStream;
use strict;
use warnings;
use Diagnostics;

my %minimum = (0x31=>5, 0x70=>4, 0x7f=>5, 0x01=>12);
sub new { bless {buffer=>''}, shift }

# Input chunks are at most 255 bytes. A pending short frame holds <=254.
sub feed {
    my ($self, $chunk, $now) = @_;
    my $buf = $self->{buffer};
    if (length($buf) && $now - $self->{since} >= 0.100) {
        substr($buf,0,1,'');
        Diagnostics::count('rx_timeout');
        $self->{since} = undef;
    }
    $buf .= $chunk;
    my @frames;
    while (length $buf) {
        my $start = index($buf, "\xfe");
        if ($start != 0) {
            Diagnostics::count('rx_resync');
            substr($buf,0,$start < 0 ? length($buf) : $start,'');
            $self->{since} = undef;
        }
        last if length($buf) < 2;
        my ($len, $cmd) = unpack('xCC', $buf);
        if ($len < 3 || (defined $cmd && $len < ($minimum{$cmd} // 3))) {
            Diagnostics::count('rx_invalid');
            substr($buf,0,1,'');
            $self->{since} = undef;
            next;
        }
        last if length($buf) < $len;
        push @frames, substr($buf,0,$len,'');
        $self->{since} = undef;
    }
    $self->{buffer} = $buf;
    $self->{since} //= $now if length $buf;
    return @frames;
}
1;
