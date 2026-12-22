use strict;
use warnings;
use Test::More;
use lib 't/lib';
use FakeDVM;
use TalkgroupSpeech;
use Config::IniFiles;

my $ini = Config::IniFiles->new(-file=>'speech.ini') or die;
my $full = TalkgroupSpeech->new($ini);
my $off = TalkgroupSpeech->new($ini,0);
my $short = TalkgroupSpeech->new($ini,1);
my @names = qw(Zero One Two Three Four Five Six Seven Eight Nine);
my @positions = (12,3,7,7,7,7,7,7,6);
my @cuts = ([18,0],[18,0],[14,4],[14,4],[18,0],[18,0],[12,6],[9,9],[18,0],[18,0]);
for my $tg (925,8000,262,12345,6789,65534) {
    my @raw;
    for my $d (split //, $tg) {
        my @lines = $ini->val($names[$d],'byte');
        for my $i (2+$cuts[$d][0]..$#lines-2-$cuts[$d][1]) {
            my $bytes = P25Link::HexString_2_Bytes($lines[$i]);
            push @raw,substr($bytes,$positions[($i-2)%9],11);
        }
    }
    my @original = $full->announce($tg);
    is_deeply([$off->announce($tg)],\@original,"$tg switch off");
    my @lines = $short->announce($tg);
    is(@original-@lines,18*length($tg),"$tg saves 360 ms per digit");
    is_deeply([@lines[0,1,-2,-1]],[@original[0,1,-2,-1]],"$tg unchanged envelope");
    FakeDVM::run(sub {
        my ($s) = @_;
        Serial::Play(\@lines);
        $s->step($_/1000) for 0..8000;
        my @sent = @{$s->{received}};
        is_deeply([map { ord $_ } @sent],
          [0x60,0x61,(map {0x62+$_%18} 0..$#raw),0,0],"$tg continuous LDUs");
        is_deeply([map {substr($sent[2+$_],$positions[$_%9]-2,11)} 0..$#raw],
                  \@raw,"$tg original audio in order");
        is(Diagnostics::snapshot()->{voice_count},scalar(@raw)-1,"$tg voice intervals");
        is(Diagnostics::snapshot()->{voice_total_us},(@raw-1)*20000,"$tg unchanged pacing");
        is(Serial::Owner(),'','port released');
    });
}
my @zero = $ini->val('Zero','byte');
$zero[2] = $zero[20];
$ini->setval('Zero','byte',@zero);
my $warning = '';
local $SIG{__WARN__} = sub { $warning .= shift };
my $custom = TalkgroupSpeech->new($ini,1);
like($warning,qr/unfamiliar recordings/,'detect custom recording');
is_deeply([$custom->announce(8000)],[TalkgroupSpeech->new($ini)->announce(8000)],
          'custom set keeps full digits');
done_testing;
