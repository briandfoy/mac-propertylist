#!/usr/bin/env perl

use strict;
use warnings;

use File::Find;
use Test::More;

=encoding utf8

=head1 NAME

corpus.t - check that the sample files are the format they should be

=head1 SYNOPSIS

	# run all the tests
	% perl Makefile.PL
	% make test

	# run a single test
	% prove t/corpus.t

=head1 DESCRIPTION

Check that the XML and JSON files in F<plists> are well formed, using
parsers that have nothing to do with this module. This skips the XML
files without C<XML::Parser>, and the JSON files without C<JSON::PP>.

Some files are broken on purpose. List them in C<%broken>, and this
checks that those parsers refuse them instead.

=head1 COPYRIGHT

Copyright © 2026-2027, brian d foy, C<< <briandfoy@pobox.com> >>

=head1 LICENSE

This file is licenses under the Artistic License 2.0. You should have
received a copy of this license with this distribution.

=cut

# XML doesn't allow most control characters, but plutil writes them anyway.
my %broken = map { ( "plists/$_" => 1 ) } qw(
	ascii/14-accept-escape-letters.xml
	ascii/17-accept-escape-octal.xml
	ascii/22-accept-escape-unicode-nodigits.xml
	);

# Each of these dies if the text isn't a property list in that format.
my %parsers = (
	xml  => [ 'XML::Parser', sub {
		my $tree = XML::Parser->new( Style => 'Tree' )->parse( $_[0] );
		die "The root element is <$tree->[0]>\n" unless $tree->[0] eq 'plist';
		} ],
	json => [ 'JSON::PP', sub {
		die "Not an array or an object\n" unless ref JSON::PP->new->utf8->decode( $_[0] );
		} ],
	);

my %files;
find( { no_chdir => 1, wanted => sub {
	push @{ $files{ format_of( $_ ) } }, $_ if -f and ! m{/\.[^/]*\z};
	} }, 'plists' );

is_deeply( $files{'unknown'} || [], [], 'every file has a known format' );

my %checked = map { $_ => 1 } map { @{ $files{$_} || [] } } keys %parsers;
is_deeply( [ grep { ! $checked{$_} } sort keys %broken ], [],
	'every file in the broken list is an XML or JSON file' );

# The old-style ASCII samples include ones that are broken on purpose, and
# t/read_ascii.t checks those. The other property lists can be anything, so
# look at how they start.
sub format_of {
	my( $file ) = @_;

	return $1 if $file =~ /\.(xml|json)\z/;
	return 'ascii' if $file =~ m{/ascii/.*\.plist\z};

	my $start = contents( $file );
	return 'binary' if $start =~ /\Abplist/;
	return 'xml'    if $start =~ /\A\s*</;
	return 'json'   if $start =~ /\A\s*[\[\{]/;
	return 'unknown';
	}

sub contents {
	my( $file ) = @_;
	open my $fh, '<:raw', $file or die "Could not open $file: $!";
	local $/;
	return scalar <$fh>;
	}

foreach my $format ( sort keys %parsers ) {
	my( $module, $parse ) = @{ $parsers{$format} };
	my $has_module = eval "require $module; 1";
	my @files = sort @{ $files{$format} || [] };

	subtest "good $format" => sub {
		plan skip_all => "$module required to check the $format files" unless $has_module;

		my @good = grep { ! $broken{$_} } @files;
		ok( scalar @good, "there are good $format files" );
		foreach my $file ( @good ) {
			my $text = contents( $file );
			ok( eval { $parse->( $text ); 1 }, "$file is good" ) or diag( $@ );
			}
		};

	subtest "broken $format" => sub {
		plan skip_all => "$module required to check the $format files" unless $has_module;

		my @bad = grep { $broken{$_} } @files;
		plan skip_all => "there are no broken $format files" unless @bad;
		foreach my $file ( @bad ) {
			my $text = contents( $file );
			ok( ! eval { $parse->( $text ); 1 }, "$file is broken" );
			}
		};
	}

done_testing();
