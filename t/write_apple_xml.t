#!/usr/bin/env perl

use strict;
use warnings;

use File::Spec::Functions qw(catfile);
use Test::More;

=encoding utf8

=head1 NAME

write_apple_xml.t - parse Apple's XML and write the same bytes

=head1 SYNOPSIS

	# run all the tests
	% perl Makefile.PL
	% make test

	# run a single test
	% prove t/write_apple_xml.t

=head1 DESCRIPTION

Each F<plists/ascii/*.xml> file is what Apple's C<plutil -convert xml1>
made from the ASCII plist next to it. Reading one with C<parse_plist>
and writing it with C<plist_as_string> should give back the same bytes.

=head1 COPYRIGHT

Copyright © 2026, brian d foy, C<< <briandfoy@pobox.com> >>

=head1 LICENSE

This file is licenses under the Artistic License 2.0. You should have
received a copy of this license with this distribution.

=cut

my $class = 'Mac::PropertyList';
use_ok( $class, qw(parse_plist plist_as_string) )
	or BAIL_OUT( "$class did not compile\n" );

# The XML reader trims whitespace, including U+00A0, from both ends of
# a <string>, so a string that is only whitespace comes back empty.
my %todo = map { $_ => 'XML reader trims whitespace in <string>' } qw(
	14-accept-escape-letters.xml
	17-accept-escape-octal.xml
	19-accept-escape-octal-nextstep.xml
	);

my $dir = catfile( qw(plists ascii) );
opendir my $dh, $dir or BAIL_OUT( "Could not open $dir: $!" );
my @files = sort grep { /\.xml\z/ } readdir $dh;
closedir $dh;

ok( scalar @files, 'found the Apple XML fixtures' );

foreach my $name ( @files ) {
	my $file  = catfile( $dir, $name );
	my $apple = do {
		open my $fh, '<:raw', $file or BAIL_OUT( "Could not read $file: $!" );
		local $/; <$fh>;
		};

	TODO: {
		local $TODO = $todo{$name};
		my $ours = eval { plist_as_string( parse_plist( $apple ) ) };
		is( $ours, $apple, "$name round-trips byte for byte" )
			or diag( $@ );
		}
	}

done_testing();
