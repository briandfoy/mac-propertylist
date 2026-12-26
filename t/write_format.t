#!/usr/bin/env perl

use strict;
use warnings;

use Test::More;

=encoding utf8

=head1 NAME

write_format.t - choose the format for plist_as_string

=head1 SYNOPSIS

	# run all the tests
	% perl Makefile.PL
	% make test

	# run a single test
	% prove t/write_format.t

=head1 DESCRIPTION

C<plist_as_string> loads the writer for the format and gives back what
that writer's C<as_string> does. The tests for each writer check the
output itself.

=head1 COPYRIGHT

Copyright © 2026-2027, brian d foy, C<< <briandfoy@pobox.com> >>

=head1 LICENSE

This file is licenses under the Artistic License 2.0. You should have
received a copy of this license with this distribution.

=cut

my $class = 'Mac::PropertyList';
use_ok( $class, qw(parse_plist plist_as_string) )
	or BAIL_OUT( "$class did not compile\n" );

my $plist = parse_plist( '{ name = Snoopy; tags = ( a, "b c" ); }' );

my %writers = (
	ascii  => 'Mac::PropertyList::WriteASCII',
	binary => 'Mac::PropertyList::WriteBinary',
	json   => 'Mac::PropertyList::WriteJSON',
	);

foreach my $format ( sort keys %writers ) {
	subtest $format => sub {
		ok( ! $writers{$format}->can( 'as_string' ), 'the writer is not loaded yet' );

		my $string = eval { plist_as_string( $plist, $format ) };
		is( $@, '', 'no error' );
		ok( $writers{$format}->can( 'as_string' ), 'the writer is loaded now' ) or return;
		is( $string, $writers{$format}->can( 'as_string' )->( $plist ), 'same as the writer' );
		is( plist_as_string( $plist, uc $format ), $string, 'the case does not matter' );
		is( plist_as_string( parse_plist( $string ) ), plist_as_string( $plist ), 'reads back the same' );
		};
	}

subtest 'xml' => sub {
	my $xml = plist_as_string( $plist );
	like( $xml, qr/\A<\?xml/, 'XML is the default' );
	is( plist_as_string( $plist, 'xml' ), $xml, 'XML by name' );
	is( plist_as_string( $plist, undef ), $xml, 'undef is the default too' );
	};

subtest 'unknown format' => sub {
	ok( ! eval { plist_as_string( $plist, 'yaml' ); 1 }, 'dies' );
	like( $@, qr/Unknown plist format \[yaml\]: use ascii, binary, json, or xml at \Q$0\E line \d+/,
		'names the formats and gives the caller\'s line' );
	};

subtest 'a value that does not fit' => sub {
	my $date = parse_plist( Mac::PropertyList::XML_head()
		. '<array><date>2001-01-01T00:00:00Z</date></array>'
		. Mac::PropertyList::XML_foot() );

	foreach my $format ( qw(ascii json) ) {
		my @warnings;
		local $SIG{__WARN__} = sub { push @warnings, @_ };
		my $line = __LINE__ + 1;
		my @got = eval { plist_as_string( $date, $format ) };
		is( scalar @got, 0, "$format returns nothing" );
		is( scalar @warnings, 1, "$format warns once" );
		like( $warnings[0] // '', qr/\A<date> items cannot be represented in .* \(found at \[0\]\) at \Q$0\E line $line\b/,
			"$format gives the caller's line" );
		}

	my $line = __LINE__ + 1;
	eval { plist_as_string( [ sub { 1 } ], 'binary' ) };
	like( $@, qr/Cannot serialize type 'CODE' at \[0\] at \Q$0\E line $line\b/,
		'binary dies with the caller\'s line' );
	};

subtest 'a null does not fit in XML' => sub {
	foreach my $json ( '[null]', '{"a":[null]}', '{"a":null}' ) {
		my $null = parse_plist( $json );
		my $line = __LINE__ + 1;
		ok( ! eval { plist_as_string( $null ); 1 }, "$json dies" );
		like( $@, qr/\Aundefined \(null\) values cannot be represented in XML at \Q$0\E line $line\b/,
			'says why, with the caller\'s line' );
		}
	ok( ! eval { plist_as_string( undef ); 1 }, 'undef dies' );
	like( $@, qr/\Aundefined \(null\) values cannot be represented in XML at \Q$0\E line/, 'says why' );
	};

subtest 'a string from a binary plist is a string in XML' => sub {
	my $binary = plist_as_string( Mac::PropertyList::string->new( "caf\x{e9} & \x{2200}" ), 'binary' );
	like( plist_as_string( parse_plist( $binary ) ), qr|^<string>caf\xC3\xA9 &amp; \xE2\x88\x80</string>$|m );
	};

done_testing();
