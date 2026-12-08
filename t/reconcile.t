use v5.26;
use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use IPC::Open3;
use Symbol qw(gensym);
use JSON::PP qw(decode_json);
use FindBin;
my $dir=tempdir(CLEANUP=>1);
my $project="$FindBin::Bin/..";
my $head="cable\tendpoint\n";
my $plan=$head."A\tPP:1\nA\tSW:1\nB\tPP:2\nB\tSW:2\n";
sub write_file {
    my ($name,$data)=@_;
    open my $f,'>:raw',"$dir/$name" or die $!;
    print {$f} $data;
    close $f or die $!;
    return "$dir/$name";
}
sub run {
    my ($plan,$seen)=@_;
    my $err=gensym;
    my $pid=open3(my $in,my $out,$err,$^X,"$project/reconcile.pl",$plan,$seen);
    close $in;
    local $/;
    my $raw=<$out> // '';
    my $stderr=<$err> // '';
    waitpid $pid,0;
    return ($? >> 8, $raw eq '' ? undef : decode_json($raw), $stderr);
}
my $plan_path=write_file('plan',$plan);
my ($status,$report)=run($plan_path,write_file('same',$head."B\tSW:2\nA\tSW:1\nB\tPP:2\nA\tPP:1\n"));
is $status,0,'reordered clean readings pass';
is $report->{problem_findings},0,'clean coverage';
is_deeply [map { $_->{code} } @{$report->{findings}}], [qw(matches_plan matches_plan)], 'both pairs match';

($status,$report)=run("$project/examples/plan.tsv","$project/examples/observed.tsv");
is $status,1,'demo reports findings';
is $report->{planned_cables},6,'six planned cables';
is $report->{observed_labels},6,'six distinct observed labels';
my @f=@{$report->{findings}};
my %n; ++$n{$_->{code}} for @f;
is_deeply \%n,{
    port_collision=>1, endpoint_mismatch=>2, duplicate_sighting=>1, dangling_cable=>1,
    missing_cable=>1, matches_plan=>1, ambiguous_cable=>2, unplanned_label=>1,
    reciprocal_label_swap=>1,
},'demo distinguishes all finding types';
is $report->{problem_findings},10,'positive confirmations excluded from problem count';
is_deeply +(grep { $_->{code} eq 'reciprocal_label_swap' } @f)[0]{cables}, [qw(A B)], 'swap is reciprocal';
is +(grep { $_->{code} eq 'duplicate_sighting' } @f)[0]{count},2,'repeat row counted';
is +(grep { $_->{code} eq 'dangling_cable' } @f)[0]{cable},'C','duplicate not invented as second endpoint';
is +(grep { $_->{code} eq 'missing_cable' } @f)[0]{cable},'D','no sightings are missing';

($status,$report)=run($plan_path,write_file('three',$head."A\tPP:1\nA\tSW:1\nA\tPP:9\n"));
is $status,1,'overclaimed cable not matched';
is $report->{findings}[0]{code},'ambiguous_cable','overclaimed label is ambiguous';

my $err;
($status,$report,$err)=run(write_file('conflict',$head."A\tPP:1\nA\tSW:1\nB\tPP:2\nB\tSW:1\n"),$plan_path);
is $status,2,'invalid plan fails rather than inferring';
ok !defined($report),'invalid input emits no partial JSON';
like $err,qr/claimed by multiple/,'clear invalid-plan reason';
($status,$report,$err)=run($plan_path,write_file('bad',$head."A\tunqualified\n"));
is $status,2,'malformed endpoint fails';
like $err,qr/:2: invalid/,'bad record includes line number';
done_testing;
