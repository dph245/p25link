package MMDVMJitter;
use strict;
use warnings;
use Diagnostics;

my @lengths = (22,14,(17)x6,16);

sub new {
    my ($class, $start, $max) = @_;
    for ($start, $max) {
        die "Jitter settings must be multiples of 20 ms (20..5000)"
            unless defined && /^\d+$/ && $_ >= 20 && $_ <= 5000 && $_ % 20 == 0;
    }
    die "JitterStartMs exceeds JitterMaxMs" if $start > $max;
    return bless { start=>$start/20, limit=>$max/20, calls=>[], depth=>0 }, $class;
}

sub depth { $_[0]->{depth} }
sub busy { scalar @{$_[0]->{calls}} }
sub aborted { $_[0]->{aborted} }
sub active { $_[0]->busy && $_[0]->{calls}[0]{started} }

sub reset {
    my ($self) = @_;
    $self->{calls} = [];
    $self->{depth} = 0;
    $self->{blocked} = 0;
    $self->{aborted} = 0;
    Diagnostics::level('depth', 0);
}

sub _drop {
    my ($self, $call, $reason) = @_;
    my $count = $reason eq 'missing'
        ? $call->{high}+1-$call->{next}-scalar(keys %{$call->{slots}}) : 1;
    Diagnostics::count($reason, $count);
    $self->{depth} -= scalar keys %{$call->{slots}};
    $call->{slots} = {};
    $call->{headers} = [];
    $self->{blocked} = 1 if !$call->{closed} && $call == $self->{calls}[-1];
    $call->{closed} = 1;
    $call->{aborted} = 1;
    Diagnostics::level('depth', $self->{depth});
}

sub receive {
    my ($self, $tg, $data, $now) = @_;
    return Diagnostics::count('invalid') unless length $data;
    my $op = ord $data;
    my $voice = $op >= 0x62 && $op <= 0x73;
    my $header = $op == 0x60 || $op == 0x61;
    return if $op == 0xf0 || $op == 0xf2;
    unless (($voice && length($data) == $lengths[($op-0x62)%9])
        || ($op == 0x60 && length($data) =~ /^(28|30)$/)
        || ($op == 0x61 && length($data) =~ /^(20|22)$/)
        || ($op == 0x80 && length($data) =~ /^(1|16|17)$/)) {
        Diagnostics::count('invalid');
        return;
    }
    my $calls = $self->{calls};
    my $c = $calls->[-1];
    if ($c && $c->{tg} != $tg) {
        Diagnostics::count('wrong_tg');
        return;
    }
    if ($op == 0x80) {
        $self->{blocked} = 0;
    $self->{aborted} = 0;
        $c->{closed} = 1 if $c;
        return;
    }
    $self->{blocked} = 0 if $op == 0x60;
    return if $self->{blocked};
    if ($c && !$c->{closed} && $header && $c->{high} >= 0) {
        return Diagnostics::count('late') if $op == 0x61;
        $c->{closed} = 1;
    }
    if (!$c || $c->{closed}) {
        return Diagnostics::count('late') unless $header || $op == 0x62;
        if (@$calls >= 2) {
            $self->{blocked} = 1;
            return Diagnostics::count('overflow');
        }
        $c = {tg=>$tg, headers=>[], slots=>{}, high=>-1, next=>0, last=>$now};
        push @$calls, $c;
    }
    if ($header) {
        return Diagnostics::count('duplicate') if $op <= ($c->{header_op} // 0);
        $c->{header_op} = $op;
        push @{$c->{headers}}, $data;
        return;
    }

    # Map a cyclic id to the nearest position around the receive frontier.
    # Only two positions behind the frontier are eligible for gap repair.
    my $ahead = ($op-0x62-($c->{high}+1)) % 18;
    my $index = $c->{high}+1 + ($ahead >= 9 ? $ahead-18 : $ahead);
    return Diagnostics::count('late') if $index < $c->{next};
    return Diagnostics::count('duplicate') if exists $c->{slots}{$index};
    return Diagnostics::count('late') if $index < $c->{high}-2;
    return $self->_drop($c,'overflow') if $self->{depth} >= $self->{limit};
    $c->{slots}{$index} = $data;
    $c->{last} = $now;
    $c->{high} = $index if $index > $c->{high};
    Diagnostics::level('depth', ++$self->{depth});
}

# Called only when an output slot is due. A terminal event belongs to the
# head call, even when a following call is already collecting its pre-roll.
sub take {
    my ($self, $now) = @_;
    my $c = $self->{calls}[0] or return;
    if (!$c->{closed} && $now - $c->{last} >= 0.5) {
        Diagnostics::count('call_timeout');
        $c->{closed} = 1;
    }
    unless ($c->{started}) {
        return if !$c->{closed} && keys(%{$c->{slots}}) < $self->{start};
        if (!keys %{$c->{slots}}) {
            shift @{$self->{calls}};
            return;
        }
        $c->{started} = 1;
        Diagnostics::count('start_tx');
    }
    return shift @{$c->{headers}} if @{$c->{headers}};
    if (exists $c->{slots}{$c->{next}}) {
        Diagnostics::level('depth', --$self->{depth});
        return delete $c->{slots}{$c->{next}++};
    }
    if (!$c->{aborted} && $c->{next} <= $c->{high}) {
        $self->_drop($c,'missing');
    } elsif (!$c->{closed}) {
        $self->_drop($c,'underrun');
    }
    $self->{aborted} = $c->{aborted} // 0;
    shift @{$self->{calls}};
    return "\x80";
}
1;
