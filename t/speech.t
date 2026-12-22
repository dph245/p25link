use strict;
use warnings;
use Test::More;
use lib 't/lib';
use FakeDVM;
use TalkgroupSpeech;
use Config::IniFiles;

my $ini = Config::IniFiles->new(-file=>'speech.ini') or die;
my $speech = TalkgroupSpeech->new($ini);
my @names = qw(Zero One Two Three Four Five Six Seven Eight Nine);
my @positions = (12,3,7,7,7,7,7,7,6);
for my $tg (925,8000,262,12345,6789,65534) {
    my @expected;
    for my $digit (split //, $tg) {
        my @lines = $ini->val($names[$digit],'byte');
        for my $i (2..$#lines-2) {
            my $raw = P25Link::HexString_2_Bytes($lines[$i]);
            push @expected, substr($raw,$positions[($i-2)%9],11);
        }
    }
    my @lines = $speech->announce($tg);
    is(scalar @lines, @expected+4, "$tg single envelope");
    FakeDVM::run(sub {
        my ($s) = @_;
        Serial::Play(\@lines);
        $s->step($_/1000) for 0..9000;
        my @sent = @{$s->{received}};
        is_deeply([map { ord $_ } @sent],
            [0x60,0x61,(map {0x62+$_%18} 0..$#expected),0,0],"$tg continuous LDUs");
        is_deeply([map {substr($sent[2+$_],$positions[$_%9]-2,11)} 0..$#expected],
                   \@expected,"$tg all IMBE bytes in digit order");
        is_deeply([map {ord substr($_,3,1)} @sent[-2,-1]], [37,37], "$tg final EndTx pair");
        is(Serial::Owner(),'',$tg.' released');
    });
}
for my $id (0,65535,0xffff11,'bad') {
    my @frames = $speech->announce($id);
    is(scalar @frames,0,"reserved/invalid $id");
}
$ini->delval('Three','byte');
ok(!eval { TalkgroupSpeech->new($ini); 1 },'reject incomplete clips');
done_testing;
