package PVE::Q8B::Metrics;

use strict;
use warnings;

sub read_trim {
    my ($path) = @_;
    open(my $fh, '<', $path) or return undef;
    local $/;
    my $v = <$fh>;
    close($fh);
    return undef if !defined($v);
    $v =~ s/^\s+|\s+$//g;
    return $v;
}

sub read_num {
    my ($path) = @_;
    my $v = read_trim($path);
    return undef if !defined($v) || $v !~ /^-?\d+/;
    return $v + 0;
}

# GPU activity estimate: sample devfreq trans_stat time(ms) per OPP and
# compute the fraction of the interval spent above the minimum frequency.
sub gpu_usage_estimate {
    my ($df) = @_;
    my $raw = read_trim("$df/trans_stat");
    return undef if !defined($raw);
    my %time;
    for my $line (split(/\n/, $raw)) {
        if ($line =~ /^\s*\*?\s*(\d+):\s+.*\s(\d+)\s*$/) {
            $time{$1} = $2 + 0;
        }
    }
    return undef if !keys(%time);
    my @freqs = sort { $a <=> $b } keys(%time);
    my $min = $freqs[0];
    my $total = 0;
    $total += $time{$_} for @freqs;

    my $state = '/run/q8b-metrics-gpu.json';
    my $prev_total;
    my $prev_active;
    if (open(my $sfh, '<', $state)) {
        my $line = <$sfh>;
        close($sfh);
        if (defined($line) && $line =~ /^(\d+)\s+(\d+)/) {
            ($prev_total, $prev_active) = ($1, $2);
        }
    }
    my $active = 0;
    for my $f (@freqs) {
        $active += $time{$f} if $f > $min;
    }
    my $usage;
    if (defined($prev_total) && $total >= $prev_total && ($total - $prev_total) > 0) {
        $usage = 100.0 * ($active - $prev_active) / ($total - $prev_total);
        $usage = 0 if $usage < 0;
        $usage = 100 if $usage > 100;
    } else {
        $usage = 0;
    }
    if (open(my $sfh, '>', $state)) {
        print $sfh "$total $active\n";
        close($sfh);
    }
    return int($usage * 10 + 0.5) / 10;
}

sub get_metrics {
    my $res = {};

    # CPU frequency (average across all CPUs), kHz -> MHz
    my @freqs;
    for my $f (glob('/sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq')) {
        my $v = read_num($f);
        push(@freqs, $v) if defined($v);
    }
    if (@freqs) {
        my $sum = 0;
        $sum += $_ for @freqs;
        $res->{cpu_freq_mhz} = int(($sum / @freqs) / 1000 + 0.5);
        my $fmax = 0;
        for my $f (glob('/sys/devices/system/cpu/cpu[0-9]*/cpufreq/cpuinfo_max_freq')) {
            my $v = read_num($f);
            $fmax = $v if defined($v) && $v > $fmax;
        }
        $res->{cpu_freq_max_mhz} = int($fmax / 1000 + 0.5) if $fmax > 0;
    }

    # Q8B SoC / CPU identification (official name: Radxa Dragon Q8B, Snapdragon 8cx Gen 3 / SC8280XP)
    $res->{cpu_model} = 'Qualcomm Snapdragon 8cx Gen 3 (SC8280XP)';
    my $f0 = read_num('/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq');
    my $f4 = read_num('/sys/devices/system/cpu/cpu4/cpufreq/cpuinfo_max_freq');
    if (defined $f0 && defined $f4) {
        $res->{cpu_clusters} = '4x Cortex-A78C + 4x Cortex-X1C';
        $res->{cpu_clusters_freq} = sprintf('4x Cortex-A78C @%.2f GHz + 4x Cortex-X1C @%.2f GHz', $f0 / 1e6, $f4 / 1e6);
    }

    # temperatures (hwmon, millidegrees C) -> decide by sensor name
    my ($cpu_t, $gpu_t);
    for my $hw (glob('/sys/class/hwmon/hwmon*')) {
        my $name = read_trim("$hw/name");
        next if !defined($name);
        my $t = read_num("$hw/temp1_input");
        next if !defined($t);
        if ($name =~ /^(?:cpu\d+_\d+_thermal|cpuss\d+_thermal)$/) {
            $cpu_t = $t if !defined($cpu_t) || $t > $cpu_t;
        } elsif ($name =~ /^gpuss(?:_\d+)?_thermal$/) {
            $gpu_t = $t if !defined($gpu_t) || $t > $gpu_t;
        }
    }
    $res->{cpu_temp_c} = int($cpu_t / 100 + 0.5) / 10 if defined($cpu_t);
    $res->{gpu_temp_c} = int($gpu_t / 100 + 0.5) / 10 if defined($gpu_t);

    # GPU devfreq
    my $df = '/sys/class/devfreq/3d00000.gpu';
    if (-d $df) {
        my $cur = read_num("$df/cur_freq");
        my $max = read_num("$df/max_freq");
        $res->{gpu_freq_mhz} = int($cur / 1000000 + 0.5) if defined($cur);
        $res->{gpu_freq_max_mhz} = int($max / 1000000 + 0.5) if defined($max);
        my $usage = gpu_usage_estimate($df);
        $res->{gpu_usage} = $usage if defined($usage);
    }

    return $res;
}

1;
