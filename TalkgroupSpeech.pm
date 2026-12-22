package TalkgroupSpeech;
use strict;
use warnings;
use P25Link ();
use Digest::SHA qw(sha256_hex);

# IMBE positions in FD 03 UI frames (Quantar::HDLC_Rx). LDU1 and
# LDU2 carry different signalling but share these nine voice positions.
my @offset = (12,3,(7)x6,6);
my @length = (24,16,(19)x6,18);

# Only shorten the measured IMBE recordings. The remaining 18 - lead
# frames are removed at the end, preserving the number of frames modulo 18.
my @lead = (18,18,14,14,18,18,12,9,18,18);
my $stock = '3e8408efa3cb2edf593b768120c1f241595ac24d51b9ab523c4dacac947df767';

sub new {
    my ($class, $ini, $short) = @_;
    my @audio;
    my $self = bless {}, $class;
    my @template;
    my $digit = 0;
    for my $name (qw(Zero One Two Three Four Five Six Seven Eight Nine)) {
        my @clip = $ini->val($name, 'byte');
        die "Missing or incomplete $name clip\n" unless @clip >= 22
            && @clip <= 364 && (@clip-4) % 9 == 0;
        my @header = splice @clip, 0, 2;
        my @tail = splice @clip, -2;
        for my $i (0,1) {
            my $h = P25Link::HexString_2_Bytes($header[$i]);
            my $t = P25Link::HexString_2_Bytes($tail[$i]);
            die "Invalid $name header or EndTx\n"
                unless substr($h,0,3) eq pack('C3',253,3,0x60+$i)
                && substr($t,0,4) eq "\xfd\x03\x00\x02" && substr($t,5,2) eq "\x25\x0b";
        }
        $self->{header}[$digit] = \@header;
        $self->{tail}[$digit] = \@tail;
        my @frames = map { P25Link::HexString_2_Bytes($_) } @clip;
        my $start = ord(substr($frames[0],2,1)) - 0x62;
        die "Invalid $name LDU start\n" unless $start == 0 || $start == 9;
        for my $i (0..$#frames) {
            my $slot = ($start+$i) % 18;
            die "Invalid $name voice frame $i\n"
                unless length($frames[$i]) == $length[$i%9]
                && substr($frames[$i],0,3) eq pack('C3',253,3,0x62+$slot);
            $template[$slot] //= $frames[$i];
            push @{$audio[$digit]}, substr($frames[$i], $offset[$i%9], 11);
        }
        ++$digit;
    }
    if ($short && sha256_hex(map { @$_ } @audio) ne $stock) {
        warn "ShortVoicePrompts: unfamiliar recordings, using full digits\n";
        $short = 0;
    }
    for my $digit (0..9) {
        my @payload = @{$audio[$digit]};
        if ($short) {
            my $first = $lead[$digit];
            @payload = @payload[$first .. $first + $#payload - 18];
        }
        # Prepare both entry phases once, outside the real-time loop.
        for my $phase (0,9) {
            my @voice;
            for my $i (0..$#payload) {
                my $frame = $template[($phase+$i)%18];
                my $pos = $offset[$i%9];
                substr($frame,$pos,11) = $payload[$i];
                push @voice, join(', ', map { sprintf '0x%02x', $_ } unpack('C*',$frame));
            }
            $self->{voice}[$digit]{$phase} = \@voice;
        }
    }
    return $self;
}

sub announce {
    my ($self, $tg) = @_;
    return unless defined $tg && $tg =~ /\A[1-9][0-9]{0,4}\z/ && $tg <= 65534;
    my @digits = split //, $tg;
    my @out = @{$self->{header}[$digits[0]]};
    my $phase = 0;
    for my $digit (@digits) {
        my $clip = $self->{voice}[$digit]{$phase};
        push @out, @$clip;
        $phase = ($phase + @$clip) % 18;
    }
    return (@out, @{$self->{tail}[$digits[-1]]});
}
1;
