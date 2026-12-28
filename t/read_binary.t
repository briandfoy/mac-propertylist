#!/usr/bin/env perl

use strict;
use warnings;
use utf8;

BEGIN {
    # Silence 'wide character' warning in Unicode test
    binmode STDOUT, ':encoding(utf-8)';
}

use Test::More;

=encoding utf8

=head1 NAME

read_binary.t

=head1 SYNOPSIS

        # run all the tests
        % perl Makefile.PL
        % make test

        # run all the tests
        % prove

        # run a single test
        % perl -Ilib t/read_binary.t

        # run a single test
        % prove t/read_binary.t

=head1 AUTHORS

Original author: brian d foy C<< <briandfoy@pobox.com> >>

Contributors:

=over 4

=item Wim Lewis C<< <wiml@hhhh.org> >>

=item Tom Wyant C<< <wyant@cpan.org> >>

=back

=head1 SOURCE

This file was originally in https://github.com/briandfoy/mac-propertylist

=head1 COPYRIGHT

Copyright © 2002-2027, brian d foy

=head1 LICENSE

This file is licenses under the Artistic License 2.0. You should have
received a copy of this license with this distribution.

=cut

use File::Spec::Functions;
use File::Temp qw(tempfile);

my $class = 'Mac::PropertyList::ReadBinary';
( my $base_class = $class ) =~ s/(.+)::.*/$1/;
my @methods = qw( new plist );

my $dict_type  = join '::', $base_class, 'dict';
my $array_type = join '::', $base_class, 'array';
my $uid_type   = join '::', $base_class, 'uid';
my $data_type  = join '::', $base_class, 'data';
my $date_type  = join '::', $base_class, 'date';

use_ok( $class ) or BAIL_OUT( "$class did not compile\n" );
can_ok( $class, @methods );

my $test_file = catfile( qw( plists the_perl_review.abcdp ) );
ok( -e $test_file, "Test file for binary plist is there" );

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Use it directly
{
my $parser = $class->new( $test_file );
isa_ok( $parser, $class );

my $plist = $parser->plist;
isa_ok( $plist, "${base_class}::dict" );

my %keys_hash = map { $_, 1 } $plist->keys;

foreach my $key ( qw(UID URLs Address Organization) )
        {
        ok( exists $keys_hash{$key}, "$key exists" );
        }

is(
        $plist->value( 'Organization' ),
        'The Perl Review',
        'Organization returns the right value'
        );

isa_ok( $plist->{'Creation'}, $date_type );
is( $plist->{'Creation'}->value, '2007-11-14T02:19:03Z', 'Creation date has the right value' );

is_deeply(
        $plist->{'Phone'}->as_perl,
        {
                'identifiers' => [
                    'DCBE4C18-EC2E-457F-A594-99A10257AB37',
                    'CBE21CFF-0EF2-4975-98E6-84FCA75202BA'
                ],
                'labels' => [
                    '_$!<Mobile>!$_',
                    '_$!<WorkFAX>!$_'
                ],
                'primary' => 'DCBE4C18-EC2E-457F-A594-99A10257AB37',
                'values' => [
                    '(312) 492-4632',
                    '866 750-7099'
                ]
        },
        'nested arrays and dicts return the right value'
        );

}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Use it indirectly
{
use_ok( $base_class, qw(parse_plist_file) );

my $plist = parse_plist_file( $test_file );
isa_ok( $plist, $dict_type );

my %keys_hash = map { $_, 1 } $plist->keys;

foreach my $key ( qw(UID URLs Address Organization) )
        {
        ok( exists $keys_hash{$key}, "$key exists" );
        }

is(
        $plist->value( 'Organization' ),
        'The Perl Review',
        'Organization returns the right value'
        );

}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Test with real and data
{
use_ok( 'Mac::PropertyList', qw(parse_plist_file) );

my $test_file = catfile( qw( plists binary.plist ) );
my $plist = parse_plist_file( $test_file );
isa_ok( $plist, $dict_type );

is(
        $plist->value( 'PositiveInteger' ),
        '135',
        'PositiveInteger returns the right value'
        );

is(
        $plist->value( 'NegativeInteger' ),
        '-246',
        'NegativeInteger returns the right value'
        );

my $π = $plist->value( 'Pi' );
my $Δ = abs( 3.14159 - $π ); # possible floating point error
my $ε = 1e-4;

ok(
        $Δ < $ε,
        'π returns the right value, within ε'
        );

isa_ok( $plist->{'Data'}, $data_type );
is( $plist->value( 'Data' ), "\x01\x50\x01\x15", "Data returns the right value" );

}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Test with various width integers, booleans, unusual strings
{
my $test_file_2 = catfile( qw( plists binary2.plist ) );
my $plist = parse_plist_file( $test_file_2 );

isa_ok( $plist, $array_type );
my(@values) = $plist->value;
my(@want) = (
    [ integer   => 1280 ],
    [ integer   => 2752512 ],
    [ integer   => 2147483649 ],
    [ integer   => 4294967295 ],
    [ integer   => bigint('4294967296') ],
    [ integer   => bigint('9223372036854775807') ],
    [ integer   => -1 ],
    [ integer   => -255 ],
    [ integer   => -256 ],
    [ integer   => -65536 ],
    [ integer   => bigint('-4294967296') ],
    [ integer   => bigint('-9223372036854775808') ],
    [ true      => 'true' ],
    [ false     => 'false' ],
    [ string    => 'Entities: & and &amp;' ],
    [ ustring   => 'Unicode: π≠2 Entities: & and &amp;' ],
    [ ustring   => "Unicode Supplementary: \x{1203C}, \x{1F06B}." ],
);
is( scalar @values, scalar @want, 'right number of elements in array' );

# The characters in the Supplementary string are CUNEIFORM SIGN ASH
# OVER ASH OVER ASH and DOMINO TILE VERICAL 1 1.  They were entered
# in utf8 into an xml plist, then converted to bplist format by plutil
# on MacOSX10.6.8.

for my $index (0 .. $#want) {
    my ( $type, $expect ) = @{ $want[$index] };
    my $value = $values[$index];
    isa_ok( $value, "${base_class}::$type" );
    is( scalar $value->value, $expect,
        "$type at index $index has right value" );
}
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Test 128-bit integers. The first three are from real preference files
# (GitHub #10).
{
	foreach my $row (
		[ '000000000000000000000000000007D0', '2000'                                     ],
		[ '00000000000000008000000000000000', '9223372036854775808'                      ],
		[ '00000000000000008000000000000007', '9223372036854775815'                      ],
		[ '7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF', '170141183460469231731687303715884105727'  ],
		[ '80000000000000000000000000000000', '-170141183460469231731687303715884105728' ],
		[ 'FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF', '-1'                                       ],
		) {
		my( $hex, $expect ) = @$row;
		my $bplist = 'bplist00' . pack( 'C H32', 0x14, $hex ) . "\x08"
			. pack( 'x6 CC x4N x4N x4N', 1, 1, 1, 0, 25 );
		is( $class->new( \ $bplist )->plist->value, $expect, "reads $expect from 128 bits" );
		}
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Test UIDs
{
    note 'Testing UID input';

    my $test_file = catfile( qw{ plists binary_uids.plist } );
    my $plist = parse_plist_file( $test_file );

    isa_ok( $plist, $array_type );

    my @expect = qw{ 01 2a 04d2 0074cbb1 };
    my @values = $plist->value();
    is( scalar @values, scalar @expect, 'Right number of elements in array' );

    for my $index ( 0 .. $#expect ) {
        isa_ok( $values[$index], $uid_type );
        is( $values[$index]->value, $expect[$index],
            "uid at index $index has right value" );
    }
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Test the sizes of the references to other objects. Like plutil, read
# any size except 0.
{
	# An array of two strings
	my $bplist = sub {
		my( $size ) = @_;
		my @objects = (
			"\xA2" . join( '', map { substr pack( 'x5 N', $_ ), 9 - $size } 1, 2 ),
			"\x51x", "\x51y"
			);
		my( $string, @offsets ) = ( 'bplist00' );
		foreach my $object ( @objects ) {
			push @offsets, length $string;
			$string .= $object;
			}
		return $string . pack( 'C*', @offsets )
			. pack( 'x6 CC x4N x4N x4N', 1, $size, scalar @objects, 0, length $string );
		};

	# With the wrong references, this can recurse and perl warns about that.
	local $SIG{__WARN__} = sub { warn @_ unless $_[0] =~ /\ADeep recursion/ };

	foreach my $size ( 1 .. 9 ) {
		my $plist = eval { $class->new( \ $bplist->( $size ) )->plist };
		is_deeply( $plist && $plist->as_perl, [ qw(x y) ], "reads references of $size bytes" );
		}

	ok( ! eval { $class->new( \ $bplist->( 0 ) ); 1 }, 'refuses references of 0 bytes' );
	like( $@, qr/\AThe object references have no size/, '... and says why' );
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Test more than 65,535 objects, which need references of 4 bytes
{
	require Mac::PropertyList::WriteBinary;

	# is_deeply is slow for big structures
	my $array = [ 1 .. 70_000 ];
	my $plist = $class->new( \ Mac::PropertyList::WriteBinary::as_string( $array ) )->plist;
	is( $plist->count, scalar @$array, 'a big array has all of its elements' );
	is( join( ',', @{ $plist->as_perl } ), join( ',', @$array ), '... with the right values' );

	my %hash = map { ( "key$_" => "value$_" ) } 1 .. 35_000;
	$plist = $class->new( \ Mac::PropertyList::WriteBinary::as_string( \%hash ) )->plist;
	is( $plist->count, scalar keys %hash, 'a big dictionary has all of its keys' );
	my $perl = $plist->as_perl;
	is( scalar( grep { ( $perl->{$_} // '' ) ne $hash{$_} } keys %hash ), 0, '... with the right values' );
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Test lengths that are larger than the file. Perl makes room for all of
# the bytes before it reads any, so these ended the program with "Out of
# memory", and eval can't catch that.
{
	# A plist with one object, and maybe the wrong number of objects
	my $bplist = sub {
		my( $object, $count ) = @_;
		return 'bplist00' . $object . "\x08"
			. pack( 'x6 CC x4N x4N x4N', 1, 1, $count || 1, 0, 8 + length $object );
		};

	is( $class->new( \ $bplist->( "\x43abc" ) )->plist->value, 'abc', 'reads a length that just fits' );

	my $huge  = "\x13" . pack 'NN', 0x4000_0000, 0;
	my $minus = "\x13" . "\xFF" x 8;
	my $left  = qr/\AExpected \S+ more bytes in the binary plist, but there are \d+ /;
	my $bad   = qr/\AInvalid length \[.*\] in the binary plist/;

	foreach my $row (
		[ 'huge data',               "\x4F$huge",      $left ],
		[ 'huge ASCII string',       "\x5F$huge",      $left ],
		[ 'huge UTF-16 string',      "\x6F$huge",      $left ],
		[ 'huge array',              "\xAF$huge",      $left ],
		[ 'huge dictionary',         "\xDF$huge",      $left ],
		[ 'data one byte too long',  "\x44abc",        $left ],
		[ 'string past the end',     "\x5Eabc",        $left ],
		[ 'integer past the end',    "\x13\x00",       $left ],
		[ 'real past the end',       "\x23\x00",       $left ],
		[ 'date past the end',       "\x33\x00",       $left ],
		[ 'UID past the end',        "\x87\x00",       $left ],
		[ 'negative length',         "\x4F$minus",     $bad  ],
		[ 'length that is a string', "\x4F\x51x",      $bad  ],
		) {
		my( $label, $object, $error ) = @$row;
		ok( ! eval { $class->new( \ $bplist->( $object ) ); 1 }, "$label is refused" );
		like( $@, $error, '... and says why' );
		}

	ok( ! eval { $class->new( \ $bplist->( "\x43abc", 0xFFFF_FFFF ) ); 1 }, 'too many objects are refused' );
	like( $@, $left, '... and says why' );

	# These are 64-bit numbers
	my $outside = qr/\AThe binary plist refers to something outside of its data/;
	foreach my $row (
		[ 'object count',              -24, $left    ],
		[ 'number for the top object', -16, $outside ],
		[ 'table offset',              -8,  $outside ],
		) {
		my( $label, $position, $error ) = @$row;
		my $string = $bplist->( "\x43abc" );
		substr( $string, $position, 4 ) = "\x00\x00\x01\x00";
		ok( ! eval { $class->new( \ $string ); 1 }, "a huge $label is refused" );
		like( $@, $error, '... and says why' );
		}

	# The one offset in the table is just before the trailer
	foreach my $offset ( 0, 200 ) {
		my $string = $bplist->( "\x43abc" );
		substr( $string, -33, 1 ) = chr $offset;
		ok( ! eval { $class->new( \ $string ); 1 }, "an object at $offset is refused" );
		like( $@, $outside, '... and says why' );
		}

	ok( ! eval { $class->new( \ $bplist->( "\xA1\x07" ) ); 1 }, 'an object that is not there is refused' );
	like( $@, $outside, '... and says why' );

	ok( ! eval { $class->new( \ 'bplist00' ); 1 }, 'a plist without a trailer is refused' );
	like( $@, qr/\AThe binary plist is too short/, '... and says why' );
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Test dates
{
	my $bplist = sub {
		return 'bplist00' . "\x33" . pack( 'd>', $_[0] ) . "\x08"
			. pack( 'x6 CC x4N x4N x4N', 1, 1, 1, 0, 17 );
		};

	# These are seconds since the start of 2001. The dates are the ones that
	# plutil gives.
	foreach my $row (
		[ 0,            '2001-01-01T00:00:00Z'  ],
		[ -0.5,         '2000-12-31T23:59:59Z'  ],
		[ 252423993600, '10000-01-01T00:00:00Z' ],
		[ -63113904000, '0001-01-01T00:00:00Z'  ],
		[ -63140342400, '0000-03-01T00:00:00Z'  ],
		[ -63140428800, '0000-02-29T00:00:00Z'  ],
		[ -63145526400, '0000-01-01T00:00:00Z'  ],
		[ -64000000000, '-028-12-03T06:13:20Z'  ],
		) {
		my( $seconds, $expect ) = @$row;
		is( $class->new( \ $bplist->( $seconds ) )->plist->value, $expect, "reads the date $expect" );
		}

	local $SIG{__WARN__} = sub { }; # gmtime warns about these
	my $infinity = 9**9**9;
	foreach my $seconds ( 1e17, 1e19, -1e19, $infinity, -$infinity, $infinity - $infinity ) {
		ok( ! eval { $class->new( \ $bplist->( $seconds ) ); 1 }, "a date of $seconds seconds is refused" );
		like( $@, qr/\AInvalid date \[.+\] in the binary plist/, '... and says why' );
		}
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Read the bytes in a file as they are. Windows would change these. To see
# that somewhere else, run this with the environment variable PERLIO=crlf.
{
	my $bytes = "a\r\nb\x1Ac";
	my( $fh, $filename ) = tempfile( UNLINK => 1 );
	binmode $fh;
	print $fh 'bplist00', "\x46", $bytes, "\x08", pack( 'x6 CC x4N x4N x4N', 1, 1, 1, 0, 15 );
	close $fh;

	my $plist = eval { $class->new( $filename )->plist };
	is( $plist && $plist->value, $bytes, 'line endings in data stay the same' );
}

done_testing();

sub bigint { return Math::BigInt->new( $_[0] ) };
