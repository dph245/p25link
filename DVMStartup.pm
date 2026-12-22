package DVMStartup;
use strict;
use warnings;
use Time::HiRes qw(clock_gettime CLOCK_MONOTONIC sleep);

sub now { clock_gettime(CLOCK_MONOTONIC) }
sub pause { sleep($_[0]) }

# The CP2102N asserts both lines when the tty opens. Keep this same descriptor
# for the entire session. RTS inactive selects application flash on the V2.
sub normal_boot {
    my ($port, $parser, $enabled) = @_;
    return () unless $enabled;
    $port->write_settings or die "DVM startup: serial setup failed\n";
    $port->dtr_active(0) or die "DVM startup: release DTR failed\n";
    $port->rts_active(0) or die "DVM startup: release RTS failed\n";
    pause(0.100);
    $port->purge_rx or die "DVM startup: flush failed\n";
    $port->dtr_active(1) or die "DVM startup: reset failed\n";
    pause(0.250);
    $port->rts_active(0) or die "DVM startup: BOOT0 failed\n";

    my $deadline = now() + 4;
    my $probe = 0;
    my @pending;
    while (now() < $deadline) {
        if (now() >= $probe) {
            # DVM GET_VERSION only. Never change flash or enter the loader.
            ($port->write("\xfe\x03\x00") // 0) == 3
                or die "DVM startup: version request failed\n";
            $probe = now() + 0.75;
        }
        my ($n, $bytes) = $port->read(255);
        die "DVM startup: serial read failed\n" unless defined $n;
        my $version;
        for my $frame ($parser->feed($bytes // '', now())) {
            if (ord(substr($frame, 2, 1)) == 0) {
                # Two protocol bytes and 16 bytes of private device ID.
                die "DVM startup: unexpected version reply\n"
                    unless $frame =~ /\A\xfe.\x00\x04\x02.{16}(DVM-V24-V2 FW V[ -~]+)\x00?\z/s;
                $version = $1;
            } else {
                die "DVM startup: pending frame limit\n" if @pending >= 256;
                push @pending, $frame;
            }
        }
        if (defined $version) {
            print STDERR "P25Boot normal mode confirmed: $version\n";
            return @pending;
        }
        pause(0.010) unless $n;
    }
    die "DVM startup: no V2 version response within 4 seconds\n";
}
1;
