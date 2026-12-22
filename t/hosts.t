use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use lib 't/lib';
use FakeDVM;

my $dir = tempdir(CLEANUP=>1);
sub write_file {
    my ($file,$data) = @_;
    open my $fh, '>', "$dir/new" or die $!;
    print $fh $data;
    close $fh or die $!;
    rename "$dir/new","$dir/$file" or die $!;
}
my $one = "42\tMMDVM\tlocalhost\t41009\t0\n";
write_file('hosts.txt',$one);
write_file('config.ini',qq{[Settings]
HardwareMode=0
HotKeys=0
LocalHost=127.0.0.1
IPV6Addr=::1
PriorityTG=42
Hangtime=180
MuteTGTimeout=5
UseVoicePrompts=1
UseLocalCourtesyTone=1
UseRemoteCourtesyTone=1
SiteName=Test
SiteInfo=Test
Verbose=0
[P25Link]
SuperFrame=0
[TalkGroups]
HostsFile=$dir/hosts.txt
});
FakeDVM::run(sub {
    my ($s) = @_;
    Packets::Load_Settings("$dir/config.ini");
    $Packets::TG{42}{Linked} = 1;
    my $marker = "# P25Link managed v1\n";
    my $more = join '',map {"$_\tMMDVM\texample.org\t41000\t0\n"} 51..95;
    write_file('hosts.txt',$marker.$one.$more);
    Packets::RefreshHosts(0);
    Packets::RefreshHosts(3);
    ok(!exists $Packets::TG{51},'partial read not published');
    $s->step(4,FakeDVM::voice(0));
    Packets::RefreshHosts(4);
    ok(!exists $Packets::TG{51},'pre-roll prevents swap');
    $s->step(4.01,"\x80");
    $s->step(4.01+$_/1000) for 1..100;
    $Packets::Pending_CourtesyTone=0;
    Packets::RefreshHosts(5);
    Quantar::SetLocalRx(1);
    Packets::RefreshHosts(8);
    ok(!exists $Packets::TG{51},'local RX prevents swap');
    Quantar::SetLocalRx(0);
    Packets::RefreshHosts(9);
    Packets::RefreshHosts(12);
    is($Packets::TG{51}{Mode},'MMDVM','idle reload');
    is($Packets::TG{42}{Linked},1,'link retained');
    is($Packets::TG{42}{Scan},100,'priority retained');
    is($Packets::TG{65535}{Mode},'Local','system call retained');
    write_file('hosts.txt',$marker.$one."invalid\n");
    Packets::RefreshHosts(19);
    ok(exists $Packets::TG{51},'bad replacement rejected');
    write_file('hosts.txt',$marker.$one);
    Packets::RefreshHosts(25);
    ok(!exists $Packets::TG{51},'removal applied');
});
done_testing;
