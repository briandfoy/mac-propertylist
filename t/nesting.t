#!/usr/bin/env perl

use strict;
use warnings;

use Test::More;

=encoding utf8

=head1 NAME

nesting.t - refuse property lists that are nested too deeply, like plutil

=head1 SYNOPSIS

	# run all the tests
	% perl Makefile.PL
	% make test

	# run a single test
	% prove t/nesting.t

=head1 DESCRIPTION

Apple's B<plutil> refuses anything nested more than about 512 levels. The
exact limits here are the ones it had for each format.

=head1 COPYRIGHT

Copyright © 2026-2027, brian d foy, C<< <briandfoy@pobox.com> >>

=head1 LICENSE

This file is licenses under the Artistic License 2.0. You should have
received a copy of this license with this distribution.

=cut

my $class = 'Mac::PropertyList';
use_ok( $class, qw(parse_plist) ) or BAIL_OUT( "$class did not compile\n" );
use_ok( 'Mac::PropertyList::ReadASCII' );
use_ok( 'Mac::PropertyList::WriteBinary' );

my $message = qr/\AToo many nested arrays or dictionaries \(the maximum depth is 512\) at /;

# The binary reader and writer recurse, and perl warns about that.
local $SIG{__WARN__} = sub { warn @_ unless $_[0] =~ /\ADeep recursion/ };

my @ascii = ( [ '(', ')' ], [ '{ a = ', '; }' ] );
my @json  = ( [ '[', ']' ], [ '{"a":', '}' ] );
my @xml   = ( [ '<array>', '</array>' ], [ '<dict><key>a</key>', '</dict>' ] );

# Put LEVELS arrays and dictionaries around some text, taking turns.
sub nest {
	my( $levels, $inside, @containers ) = @_;
	my @around = map { $containers[ $_ % @containers ] } 1 .. $levels;
	return join '', map( { $_->[0] } @around ), $inside, map( { $_->[1] } reverse @around );
	}

sub binary {
	my( $levels, $inside ) = @_;
	foreach my $level ( 1 .. $levels ) {
		$inside = $level % 2 ? [ $inside ] : { a => $inside };
		}
	return Mac::PropertyList::WriteBinary::as_string( $inside );
	}

sub strings_file { Mac::PropertyList::ReadASCII->new( \ $_[0] )->plist }

# The text for a number of levels, and the most levels that are allowed.
my @table = (
	[ 'ASCII, a string inside',         sub { nest( $_[0], 'x', @ascii ) },                      512 ],
	[ 'ASCII, an empty array inside',   sub { nest( $_[0], '()', @ascii ) },                     512 ],
	[ 'ASCII, a .strings file',         sub { 'a = ' . nest( $_[0], 'x', @ascii ) . ';' },       511, \&strings_file ],
	[ 'JSON, a string inside',          sub { nest( $_[0], '"x"', @json ) },                     512 ],
	[ 'JSON, an empty array inside',    sub { nest( $_[0], '[]', @json ) },                      512 ],
	[ 'XML, a string inside',           sub { nest( $_[0], '<string>x</string>', @xml ) },       512 ],
	[ 'XML, <array/> inside',           sub { nest( $_[0], '<array/>', @xml ) },                 512 ],
	[ 'XML, <array></array> inside',    sub { nest( $_[0], '<array></array>', @xml ) },          511 ],
	[ 'XML with <plist>',               sub { '<plist>' . nest( $_[0], '<true/>', @xml ) . '</plist>' }, 511 ],
	[ 'binary, a string inside',        sub { binary( $_[0], 'x' ) },                            512 ],
	[ 'binary, an empty array inside',  sub { binary( $_[0], [] ) },                             512 ],
	);

foreach my $row ( @table ) {
	my( $label, $text, $most, $parse ) = @$row;
	$parse ||= \&parse_plist;

	subtest $label => sub {
		ok( defined eval { $parse->( $text->( $most ) ) }, "reads $most levels" ) or diag( $@ );
		ok( ! eval { $parse->( $text->( $most + 1 ) ); 1 }, 'refuses one more' );
		like( $@, $message, '... and says why' );
		cmp_ok( length $@, '<', 500, '... once' );
		};
	}

subtest 'a binary plist that contains itself' => sub {
	my $loop = "bplist00\xA1\x00"                   # an array of object 0, which is the array
		. "\x08"                                    # the offset of object 0
		. "\x00" x 6 . "\x01\x01"                   # the sizes of offsets and references
		. pack( 'N6', 0, 1, 0, 0, 0, 10 );          # one object, the top one, and the offset table
	ok( ! eval { parse_plist( $loop ); 1 }, 'is refused' );
	like( $@, $message, '... and says why' );
	};

subtest 'siblings are not nested' => sub {
	my $count = 600;
	is( scalar @{ parse_plist( '(' . '(x),' x $count . ')' ) }, $count, 'ASCII' );
	is( scalar @{ parse_plist( '[' . join( ',', ( '[1]' ) x $count ) . ']' ) }, $count, 'JSON' );
	is( scalar @{ parse_plist( '<array>' . '<array><true/></array>' x $count . '</array>' ) }, $count, 'XML' );
	is( scalar @{ parse_plist( Mac::PropertyList::WriteBinary::as_string( [ map { [ $_ ] } 1 .. $count ] ) ) },
		$count, 'binary' );
	};

subtest 'a failure does not count against the next one' => sub {
	eval { parse_plist( nest( 600, 'x', @xml ) ) };
	ok( defined eval { parse_plist( nest( 512, '<true/>', @xml ) ) }, 'XML' ) or diag( $@ );
	};

done_testing();
