#!/usr/bin/env perl
use v5.26;
use strict;
use warnings;
use JSON::PP;

# Two independent endpoint sightings are required before inferring a cable.
sub input {
    my ($path) = @_;
    open my $fh, '<:raw', $path or die "Cannot open $path: $!\n";
    my $header = <$fh> // '';
    $header =~ s/\r?\n\z//;
    die "$path: expected cable<TAB>endpoint header\n" if $header ne "cable\tendpoint";
    my (%by_cable,%by_port);
    my $line = 1;
    while (my $row = <$fh>) {
        ++$line;
        $row =~ s/\r?\n\z//;
        next if $row eq '';
        my @fields = split /\t/, $row, -1;
        die "$path:$line: invalid cable/endpoint record\n"
            unless @fields == 2 && $fields[0] =~ /\A[A-Za-z0-9_.-]+\z/
                && $fields[1] =~ /\A[A-Za-z0-9_.-]+:[A-Za-z0-9_.\/-]+\z/;
        my ($c,$p) = @fields;
        ++$by_cable{$c}{$p};
        $by_port{$p}{$c} = 1;
    }
    return (\%by_cable, \%by_port);
}
sub pair { join "\t", sort keys %{$_[0]} }
sub audit {
    my ($plan,$planned_port,$seen,$seen_port) = @_;
    my @findings;
    my $add = sub { push @findings, { code => shift, @_ } };
    my %bad_port;
    for my $p (sort keys %$seen_port) {
        my @cables = sort keys %{$seen_port->{$p}};
        if (@cables > 1) {
            $bad_port{$p}=1;
            $add->('port_collision', endpoint=>$p, cables=>\@cables);
        }
    }

    my (%pair_to_plan,%mismatch);
    for my $c (sort keys %$plan) {
        my @ports = sort keys %{$plan->{$c}};
        die "Plan cable $c needs exactly two distinct rows\n"
            if @ports != 2 || grep { $plan->{$c}{$_} != 1 } @ports;
        die "Plan endpoint claimed by multiple cables in $c\n"
            if grep { keys(%{$planned_port->{$_}}) > 1 } @ports;
        $pair_to_plan{pair($plan->{$c})}=$c;
    }
    my %all = map { $_ => 1 } (keys %$plan, keys %$seen);
    for my $c (sort keys %all) {
        my @obs = sort keys %{$seen->{$c} // {}};
        my @expected = sort keys %{$plan->{$c} // {}};
        my $details = {cable=>$c, expected=>\@expected, observed=>\@obs};
        $add->('unplanned_label', %$details) unless exists $plan->{$c};
        for my $p (@obs) {
            my $count = $seen->{$c}{$p};
            $add->('duplicate_sighting', cable=>$c, endpoint=>$p, count=>$count) if $count > 1;
        }
        if (@obs == 0) {
            $add->('missing_cable', %$details);
        } elsif (@obs > 2 || grep { $bad_port{$_} } @obs) {
            $add->('ambiguous_cable', %$details);
        } elsif (@obs == 1) {
            $add->('dangling_cable', %$details);
        } elsif (@expected && pair($plan->{$c}) eq pair($seen->{$c})) {
            $add->('matches_plan', %$details);
        } elsif (@expected) {
            my $other = $pair_to_plan{pair($seen->{$c})};
            $mismatch{$c} = defined $other ? $other : '';
            $add->('endpoint_mismatch', %$details,
                (defined $other ? (observed_pair_matches_plan_for=>$other) : ()));
        }
    }
    for my $c (sort keys %mismatch) {
        my $other = $mismatch{$c};
        if ($other ne '' && $c lt $other && ($mismatch{$other} // '') eq $c) {
            $add->('reciprocal_label_swap', cables=>[$c,$other]);
        }
    }
    return \@findings;
}
sub run {
    if (@ARGV == 1 && $ARGV[0] eq '--help') {
        print "Usage: perl reconcile.pl PLAN.tsv OBSERVED.tsv\n";
        return 0;
    }
    die "Usage: perl reconcile.pl PLAN.tsv OBSERVED.tsv\n" if @ARGV != 2;
    my ($plan,$planned_port) = input($ARGV[0]);
    my ($seen,$seen_port) = input($ARGV[1]);
    my $findings = audit($plan,$planned_port,$seen,$seen_port);
    my $problems = scalar grep { $_->{code} ne 'matches_plan' } @$findings;
    print JSON::PP->new->canonical->pretty->encode({
        planned_cables=>scalar(keys %$plan), observed_labels=>scalar(keys %$seen),
        problem_findings=>$problems, findings=>$findings
    });
    return $problems ? 1 : 0;
}
my $exit = eval { run() };
if ($@) { print STDERR $@; exit 2 }
exit $exit;
