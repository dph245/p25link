package Diagnostics;
use strict;
use warnings;
use JSON::PP ();
use Time::HiRes ();

my ($enabled, $next, $last, $voice);
my %stats;
my ($burst, $last_rf);
our $in_voice;

sub finish_rf {
    return unless $burst;
    print STDERR "P25Uplink ", JSON::PP::encode_json($burst), "\n";
    $burst = undef;
}

# Group serial voice by observed start/stop, or by gap if control is missing.
sub rf_frame {
    my ($frame, $now) = @_;
    my $op = ord substr($frame, 4, 1);
    my $speech = $op >= 0x62 && $op <= 0x73;
    return $speech unless $enabled;
    my $control = !$op && length($frame) >= 8 ? ord substr($frame,7,1) : -1;
    finish_rf() if $burst && ($now - $last_rf >= 0.5 || $control == 0x25
        || ($control == 0x0c && $burst->{serial_voice}));
    if ($speech || $control == 0x0c || $op == 0x60 || $op == 0x61) {
        unless ($burst) {
            $burst = {epoch_ms => int(Time::HiRes::time() * 1000), serial_voice => 0};
            $burst->{rf_gap_ms} = int(($now - $last_rf) * 1000 + 0.5) if defined $last_rf;
            $burst->{since_tx_ms} = int(($now - $last) * 1000 + 0.5) if defined $last;
        }
        $last_rf = $now;
        $burst->{$speech ? 'serial_voice' : 'start_or_header'}++;
    }
    return $speech;
}

sub uplink {
    return unless $in_voice && $burst;
    $burst->{$_[0]}++;
    $burst->{errno} = $_[1] if defined $_[1];
}

my @previous_hdlc;
my %sync_events = (
    'HDLC reset' => 'reset',
    'Reset Sync TX/RX' => 'reset',
    'HDLC RX timeout, dropping sync!' => 'timeout',
    'HDLC frame sync lost' => 'lost',
    'Sync RX starting' => 'starting',
    'HDLC RX now synced' => 'synced',
    'Connected to HDLC peer' => 'connected',
    'Failed to parse RX HDLC message' => 'parse_error',
);

# VCPWriteDebug1..5: printable ASCII followed by 0..4 big-endian words.
sub dvm_debug {
    return unless $enabled;
    my ($frame) = @_;
    my $cmd = ord substr($frame, 2, 1);
    return if $cmd < 0xf1 || $cmd > 0xf5;
    my $len = length($frame) - 3 - 2 * ($cmd - 0xf1);
    return count('debug_invalid') if $len < 1;
    my $text = substr($frame, 3, $len);
    return count('debug_invalid') if $text =~ /[^ -~]/;
    my $tail = substr($frame, 3 + $len);
    my %row = (epoch_ms => int(Time::HiRes::time() * 1000),
               cmd => sprintf('%02x', $cmd), text => $text);
    if (my $event = $sync_events{$text}) {
        $row{event} = $event;
        count("hdlc_$event");
        @previous_hdlc = () if $event eq 'reset';
    }
    if ($cmd == 0xf4 && $text =~ m{RX/TX/ER:$}) {
        my @current = unpack('n3', $tail);
        @row{qw(rx tx errors)} = @current;
        if (@previous_hdlc) {
            @row{qw(rx_delta tx_delta errors_delta)} =
                map { ($current[$_] - $previous_hdlc[$_]) & 65535 } 0..2;
        }
        @previous_hdlc = @current;
    } elsif (length $tail) {
        $row{values} = [unpack('s>*', $tail)];
    }
    print STDERR "P25DVM ", JSON::PP::encode_json(\%row), "\n";
}

sub configure {
    @previous_hdlc = ();
    ($enabled) = @_;
    $burst = undef;
    %stats = ();
    $next = $last = $voice = $last_rf = undef;
}

sub count {
    return unless $enabled;
    $stats{$_[0]} += $_[1] // 1;
}

sub level {
    return unless $enabled;
    my ($key, $value) = @_;
    $stats{$key} = $value;
    for my $suffix (qw(min max)) {
        my $name = "${key}_$suffix";
        $stats{$name} = $value if !defined $stats{$name}
            || ($suffix eq 'min' ? $value < $stats{$name} : $value > $stats{$name});
    }
}

sub interval {
    return unless $enabled;
    my ($key, $seconds) = @_;
    my $us = int($seconds * 1e6 + 0.5);
    level($key.'_us', $us);
    count($key.'_count');
    count($key.'_total_us', $us);
    my ($bin) = grep { $us <= $_ } (1000,5000,15000,20000,25000,40000,80000);
    count($key.'_bucket_'.($bin // 'above'));
}

sub written {
    return unless $enabled;
    my ($now, $is_voice) = @_;
    interval('voice', $now-$voice) if $is_voice && defined $voice;
    $voice = $is_voice ? $now : undef;
    interval('tx', $now-$last) if defined $last;
    $last = $now;
    count('writes');
}

sub snapshot { return { %stats } }

sub report {
    return unless $enabled;
    my ($now) = @_;
    finish_rf() if $burst && $now - $last_rf >= 0.5;
    $next //= $now + 10;
    return if $now < $next;
    $next = $now + 10;
    print STDERR "P25Stats ", JSON::PP::encode_json(snapshot()), "\n";
}
1;
