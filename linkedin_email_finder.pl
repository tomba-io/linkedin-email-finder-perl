#!/usr/bin/env perl
# LinkedIn Email Finder — Perl (core HTTP::Tiny + JSON::PP, no CPAN needed).
# Resolves the email behind a LinkedIn URL via Tomba /linkedin, then MASKS it.
# Valid-only: prints a result ONLY when the email is verified `valid`.
#
#   perl linkedin_email_finder.pl https://www.linkedin.com/in/alex-maccaw-ab592978
#   cat examples/linkedin-urls.txt | perl linkedin_email_finder.pl
use strict;
use warnings;
use utf8;
use HTTP::Tiny;
use JSON::PP;
use File::Spec;
use File::Basename qw(dirname);
use Cwd qw(getcwd);

binmode(STDOUT, ':encoding(UTF-8)');
binmode(STDERR, ':encoding(UTF-8)');

my $API = 'https://api.tomba.io/v1/linkedin';
my $UA  = 'linkedin-email-finder/0.1.0 (+https://github.com/tomba-io)';

sub load_dotenv {
    my $dir = getcwd();
    while (1) {
        my $path = File::Spec->catfile($dir, '.env');
        if (-f $path) {
            open my $fh, '<', $path or return;
            while (my $raw = <$fh>) {
                $raw =~ s/^\s+|\s+$//g;
                next if $raw eq '' || $raw =~ /^#/ || index($raw, '=') < 0;
                my ($k, $v) = split /=/, $raw, 2;
                $k =~ s/^\s+|\s+$//g;
                $v =~ s/^\s+|\s+$//g;
                $v =~ s/^(["'])(.*)\1$/$2/;
                $ENV{$k} //= $v;    # env wins
            }
            close $fh;
            return;
        }
        my $up = dirname($dir);
        last if $up eq $dir;    # hit filesystem root
        $dir = $up;
    }
}

sub mask {
    my ($email) = @_;
    my $at = rindex($email, '@');
    return $email if $at < 0;
    my $local  = substr($email, 0, $at);
    my $domain = substr($email, $at + 1);
    my $n = length($local);
    return "$local\@$domain" if $n <= 2;
    return substr($local, 0, 1) . ('•' x ($n - 2)) . substr($local, -1) . '@' . $domain;
}

sub url_encode {
    my ($s) = @_;
    $s =~ s/([^A-Za-z0-9_.~-])/sprintf('%%%02X', ord($1))/ge;
    return $s;
}

sub find {
    my ($url, $key, $secret) = @_;
    my $http = HTTP::Tiny->new(timeout => 30);
    my $resp = $http->get($API . '?url=' . url_encode($url), {
        headers => {
            'X-Tomba-Key'    => $key,
            'X-Tomba-Secret' => $secret,
            'User-Agent'     => $UA,
            'Accept'         => 'application/json',
        },
    });
    die "$resp->{status} $resp->{reason}\n" unless $resp->{success};
    my $data = decode_json($resp->{content})->{data} || {};
    my $email = $data->{email} // '';
    my $name  = $data->{full_name} // '';
    if ($name eq '') {
        $name = join(' ', grep { defined && $_ ne '' } ($data->{first_name}, $data->{last_name}));
    }
    return {
        linkedin => $url,
        found    => ($email ne '' ? JSON::PP::true : JSON::PP::false),
        email    => ($email ne '' ? mask($email) : undef),
        name     => ($name ne '' ? $name : undef),
        company  => (($data->{company}  // '') ne '' ? $data->{company}  : undef),
        position => (($data->{position} // '') ne '' ? $data->{position} : undef),
        score    => $data->{score},
        status   => ($data->{verification} ? $data->{verification}{status} : undef),
    };
}

sub main {
    load_dotenv();
    my $key    = $ENV{TOMBA_KEY}    // '';  $key    =~ s/^\s+|\s+$//g;
    my $secret = $ENV{TOMBA_SECRET} // '';  $secret =~ s/^\s+|\s+$//g;
    if ($key eq '' || $secret eq '') {
        print STDERR "error: TOMBA_KEY and TOMBA_SECRET must be set (env or .env). Get a free key at https://app.tomba.io\n";
        return 1;
    }
    my @urls = @ARGV;
    if (!@urls && !-t STDIN) {
        while (my $line = <STDIN>) {
            $line =~ s/^\s+|\s+$//g;
            push @urls, $line if $line ne '';
        }
    }
    if (!@urls) {
        print STDERR "usage: perl linkedin_email_finder.pl <linkedin-url> [...]  (or pipe URLs on stdin)\n";
        return 1;
    }
    my $json = JSON::PP->new->utf8(0)->canonical(0);
    for my $url (@urls) {
        my $out = eval { find($url, $key, $secret) };
        if ($@) {
            my $err = $@; $err =~ s/\s+$//;
            print STDERR "# error $url: $err\n";
            next;
        }
        # Valid-only: surface a result ONLY when the email is verified `valid`.
        if (defined $out->{email} && ($out->{status} // '') eq 'valid') {
            print $json->encode($out), "\n";
        } else {
            print STDERR "# no valid email for $url\n";
        }
    }
    return 0;
}

exit(main());
