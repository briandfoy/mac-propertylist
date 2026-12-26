#!/usr/bin/env perl

use strict;
use warnings;

use Test::More;

=encoding utf8

=head1 NAME

write_swift.t - write property lists as Swift source code

=head1 SYNOPSIS

	# run all the tests
	% perl Makefile.PL
	% make test

	# run a single test
	% prove t/write_swift.t

=head1 DESCRIPTION

The expected output comes from what Apple's C<plutil -convert swift>
did with the same values on macOS 15.7.9, including the mistakes that it
makes. C<plutil> doesn't warn about them, but C<as_string> does.

=head1 COPYRIGHT

Copyright © 2026-2027, brian d foy, C<< <briandfoy@pobox.com> >>

=head1 LICENSE

This file is licenses under the Artistic License 2.0. You should have
received a copy of this license with this distribution.

=cut

my $class = 'Mac::PropertyList::WriteSwift';
use_ok( $class, qw(as_string) ) or BAIL_OUT( "$class did not compile\n" );
use_ok( 'Mac::PropertyList', qw(parse_plist) );

sub item { my $type = shift; "Mac::PropertyList::$type"->new( @_ ) }

sub warnings_from {
	my @arguments = @_;
	my @warnings;
	local $SIG{__WARN__} = sub { push @warnings, @_ };
	my @got = as_string( @arguments );
	return( scalar @got ? $got[0] : undef, @warnings );
	}

subtest 'a dictionary' => sub {
	my $plist = {
		10     => 'ten',
		9      => 'nine',
		nested => { a => [ item( integer => 1 ), {}, [] ] },
		off    => item( 'false' ),
		size   => item( real => '-2.5' ),
		};

	is as_string( $plist, 'dogs/snoopy.plist' ), <<'SWIFT' . '    ]', 'has the same odd indentation as plutil';
/// Generated from snoopy.plist
let snoopy : [String : Any] = [
        "9" : "nine",
        "10" : "ten",
        "nested" : [
    "a" : [
        1,
    [
    ],
        [
        ],
],
],
        "off" : false,
        "size" : -2.500000,
SWIFT
	};

subtest 'an array' => sub {
	my $plist = [
		item( integer => 1 ),
		[ item( integer => 2 ), [ 's', { q => item( integer => 3 ) } ] ],
		{ b => [ item( integer => 4 ) ], c => { d => 'x' } },
		];

	is as_string( $plist, 'snoopy' ), <<'SWIFT' . ']', 'has the same odd indentation as plutil';
/// Generated from snoopy
let snoopy : [Any] = [
    1,
    [
        2,
        [
            "s",
    [
        "q" : 3,
    ],
        ],
    ],
    [
        "b" : [
            4,
],
        "c" : [
    "d" : "x",
],
    ],
SWIFT
	};

subtest 'values' => sub {
	my @table = (
		[ item( 'true' ),                                   'true'                        ],
		[ item( 'false' ),                                  'false'                       ],
		[ item( integer => '-0x1F' ),                       '-31'                         ],
		[ item( integer => '+5' ),                          '5'                           ],
		[ item( integer => '-9223372036854775808' ),        '-9223372036854775808'        ],
		[ item( real => '5' ),                              '5.000000'                    ],
		[ item( real => '-0.0' ),                           '-0.000000'                   ],
		[ item( real => 0.1 ),                              '0.100000'                    ],
		[ item( string => '' ),                             '""'                          ],
		[ item( string => 'say "hi"' ),                     '"say \"hi\""'                ],
		[ item( string => "\x{e9}\x{1F600}" ),              qq("\xC3\xA9\xF0\x9F\x98\x80") ],
		[ item( ustring => "\x{e9}" ),                      qq("\xC3\xA9")                ],
		[ 'plain',                                          '"plain"'                     ],
		[ item( data => "\x00\x0B\xFF" ),                   'Data(bytes: [0x0,0xB,0xFF,])' ],
		[ item( data => '' ),                               'Data(bytes: [])'             ],
		[ item( date => '2026-01-01T00:00:00Z' ),           'Date(timeIntervalSinceReferenceDate: 788918400.000000)'    ],
		[ item( date => '0001-01-01T00:00:00Z' ),           'Date(timeIntervalSinceReferenceDate: -63113904000.000000)' ],
		[ item( date => '-0001-01-01T00:00:00Z' ),          'Date(timeIntervalSinceReferenceDate: -63177062400.000000)' ],
		[ item( date => '9999-12-31T23:59:59Z' ),           'Date(timeIntervalSinceReferenceDate: 252423993599.000000)' ],
		[ item( date => '2026-13-45T25:61:61Z' ),           'Date(timeIntervalSinceReferenceDate: 824349721.000000)'    ],
		[ item( date => '2026-99-01T00:00:00Z' ),           'Date(timeIntervalSinceReferenceDate: 788918400.000000)'    ],
		);

	foreach my $row ( @table ) {
		my( $value, $swift ) = @$row;
		my( $got, @warnings ) = warnings_from( $value, 'x.plist' );
		is $got, "/// Generated from x.plist\nlet x = $swift", "writes $swift";
		is "@warnings", '', '... without a warning';
		}
	};

subtest 'type annotations' => sub {
	my( $integer, $real, $true ) = ( item( integer => 1 ), item( real => 2 ), item( 'true' ) );
	my $date = item( date => '2001-01-01T00:00:00Z' );

	like as_string( [ $integer, $real ], 'x' ),       qr/^let x = \[$/m,                  'numbers do not need one';
	like as_string( [ 'a', $integer ], 'x' ),         qr/^let x : \[Any\] = \[$/m,        'an array of different types has one';
	like as_string( [ [], {} ], 'x' ),                qr/^let x : \[Any\] = \[$/m,        'an array and a dictionary are different';
	like as_string( { a => 'a', b => $date }, 'x' ),  qr/^let x : \[String : Any\] = \[$/m, 'a dictionary of different types has one';
	like as_string( { a => 'a', b => 'b' }, 'x' ),    qr/^let x = \[$/m,                  'a dictionary of strings does not need one';
	like as_string( [ [ 'a', $integer ] ], 'x' ),     qr/^let x = \[$/m,                  'only the top level counts';
	};

subtest 'type annotations for arrays of strings' => sub {
	my $long = 'twelve chars';
	my @table = (
		[ [ $long, $long ],          0, 'long strings'                                 ],
		[ [ 'a', $long ],            0, 'a long string last'                           ],
		[ [ $long, 'a' ],            1, 'a short string after a long one'              ],
		[ [ 'a', $long, 'a' ],       1, 'a short string after a long one, in the middle' ],
		[ [ "\x{e9}", 'a' ],         1, 'an ASCII string after one that is not'        ],
		[ [ '', 'a' ],               1, 'a short string after an empty one'            ],
		[ [ $long, '' ],             0, 'an empty string last'                         ],
		[ [ $long, '{~Q~Q~}' ],      1, '7 of any character'                           ],
		[ [ $long, '{~Q~Q~}~' ],     0, '8 of any character'                           ],
		[ [ $long, 'Ab-9/_z.X' ],    1, '9 common characters'                          ],
		[ [ $long, 'Ab-9/_z.XX' ],   0, '10 common characters'                         ],
		[ [ $long, 'sea turtles' ],  1, '11 very common characters'                    ],
		[ [ $long, 'sea turtlesx' ], 0, '12 very common characters'                    ],
		);

	foreach my $row ( @table ) {
		my( $array, $annotated, $label ) = @$row;
		my $pattern = $annotated ? qr/^let x : \[Any\] = \[$/m : qr/^let x = \[$/m;
		like as_string( $array, 'x' ), $pattern, "$label: " . ( $annotated ? 'has one' : 'does not have one' );
		}
	};

subtest 'the name of the variable' => sub {
	my @table = (
		[ 'a.b.c',            'a.b'       ],
		[ '.hidden',          '.hidden'   ],
		[ '...x',             '...x'      ],
		[ '....x',            '...'       ],
		[ 'a. b',             'a. b'      ],
		[ 'my-test.plist',    'my-test'   ],
		[ 'my dog.plist',     'my dog'    ],
		[ '+x+.plist',        '+x+'       ],
		[ "\xC3\xA9.plist",   "\xC3\xA9"  ],
		[ undef,              '<stdin>'   ],
		);

	foreach my $row ( @table ) {
		my( $file, $name ) = @$row;
		my( $got ) = warnings_from( 'x', $file );
		my( $got_name ) = $got =~ qr/^let (.*) = "x"$/m;
		is $got_name, $name, "is $name";
		}
	};

subtest 'only some backslashes are escaped' => sub {
	my @table = (
		[ '\b\s\w\.\|\*\(\)', '\\\\b\\\\s\\\\w\\\\.\\\\|\\\\*\\\\(\\\\)' ],
		[ 'C:\new \d \/',      'C:\new \d \/'                  ],
		[ 'a\"b',             'a\\\\"b'                        ],
		[ "a\nb",             "a\nb"                         ],
		);

	foreach my $row ( @table ) {
		my( $string, $expected ) = @$row;
		my( $got ) = warnings_from( $string, 'x' );
		my( $escaped ) = $got =~ /^let x = "(.*)"\z/ms;
		is $escaped, $expected, "writes $string as $expected";
		}
	};

subtest 'the order of the keys' => sub {
	my @keys = (
		'', ' a', '_', '-', '-5', '-10', '!', '.', '/', '~', '$x', '0', '1', '01', '1.9', '1.10',
		'2', '10', 'A', 'a b', 'a_b', 'a-b', 'a.b', 'a9', 'a09', 'A9', 'a10', 'ab', 'aB', 'Ab', 'AB', 'b', 'Z',
		);
	my( $got ) = warnings_from( { map { ( $_ => 'x' ) } reverse @keys }, 'x' );
	is_deeply [ $got =~ /^        "(.*)" : /mg ], \@keys, 'is the one that plutil uses';
	};

subtest 'warns about the mistakes that it copies from plutil' => sub {
	my @table = (
		[ 'an illegal name',         'x',                     'my-test.plist', qr/name of a variable: my-test /             ],
		[ 'a name with a digit',     'x',                     '1x.plist',      qr/name of a variable: 1x /                  ],
		[ 'a reserved word',         'x',                     'class.plist',   qr/name of a variable: class /               ],
		[ 'no file name',            'x',                     undef,           qr/name of a variable: <stdin> /             ],
		[ 'a backslash',             [ 'C:\new' ],            'x',             qr/backslash or quote.* string at \[0\]\) /    ],
		[ 'two backslashes',         { a => 'a\\\\b c\\\\d' }, 'x',            qr/backslash or quote.* string at \{a\}\) /    ],
		[ 'a last backslash',        'a\\',                   'x',             qr/backslash or quote.* string at the top level\) / ],
		[ 'an accent on a quote',    qq("\x{301}),            'x',             qr/backslash or quote/                       ],
		[ 'a backslash in a key',    { 'a\n' => 'b' },        'x',             qr/backslash or quote.* key at \{a\\n\}\) /    ],
		[ 'a line break',            [ "a\nb" ],              'x',             qr/control character.* string at \[0\]\) /     ],
		[ 'a tab',                   [ "a\tb" ],              'x',             qr/control character.* string at \[0\]\) /     ],
		[ 'lost digits',             [ item( real => '0.123456789' ) ], 'x',   qr/loses digits.* <real> at \[0\]\) /          ],
		[ 'a small number',          [ item( real => '1e-9' ) ], 'x',          qr/loses digits.* <real> at \[0\]\) /          ],
		[ 'infinity',                [ item( real => '-infinity' ) ], 'x',     qr/no number called -inf.* <real> at \[0\]\) / ],
		[ 'NaN',                     [ item( real => 'nan' ) ], 'x',           qr/no number called nan.* <real> at \[0\]\) /  ],
		[ 'a large integer',         [ item( integer => '9223372036854775808' ) ], 'x', qr/too large.* <integer> at \[0\]\) / ],
		[ 'an empty array',          [],                      'x',             qr/type annotation/                          ],
		[ 'an empty dictionary',     {},                      'x',             qr/type annotation/                          ],
		[ 'a number and a boolean',  [ item( integer => 1 ), item( 'true' ) ], 'x', qr/type annotation/                     ],
		);

	foreach my $row ( @table ) {
		my( $label, $value, $file, $pattern ) = @$row;
		my( $got, @warnings ) = warnings_from( $value, $file );
		ok defined $got, "$label: still writes it";
		is scalar @warnings, 1, "$label: warns once";
		like $warnings[0], $pattern, "$label: says what is wrong";
		like $warnings[0], qr/ at \Q$0\E line /, "$label: gives the caller's line";
		}

	my( undef, @warnings ) = warnings_from( [ 'a\d', 'fine', 'b\d' ], 'a.b.c' );
	is scalar @warnings, 3, 'warns about each mistake';
	};

subtest 'refuses' => sub {
	no warnings 'utf8'; # old perls warn about chr 0xD800
	my $loop = [];
	push @$loop, $loop;

	my @table = (
		[ 'a null',       [ undef ],                                       qr/undefined \(null\) values/ ],
		[ 'a UID',        [ item( uid => '01' ) ],                         qr/UID items/                ],
		[ 'a loop',       $loop,                                           qr/structures that contain themselves/ ],
		[ 'code',         [ sub { 1 } ],                                   qr/CODE items/               ],
		[ 'a surrogate',  [ item( string => chr 0xD800 ) ],                qr/strings .*surrogate/      ],
		[ 'a bad real',   [ item( real => 'abc' ) ],                       qr/<real> .* such as abc,/   ],
		[ 'a bad integer', [ item( integer => '1.5' ) ],                   qr/<integer> .* such as 1\.5,/ ],
		[ 'a big integer', [ item( integer => '18446744073709551616' ) ],  qr/<integer> items/          ],
		[ 'a bad date',   [ item( date => 'yesterday' ) ],                 qr/<date> .* such as yesterday,/ ],
		);

	foreach my $row ( @table ) {
		my( $label, $value, $pattern ) = @$row;
		my( $got, @warnings ) = warnings_from( $value, 'a.b.c' );
		is $got, undef, "$label: returns nothing";
		is scalar @warnings, 1, "$label: warns once";
		like $warnings[0], qr/\A$pattern.* cannot be represented in Swift \(found at \[0\]\) at \Q$0\E line /, "$label: says why and where";
		}
	};

subtest 'deep nesting' => sub {
	my( $got, @warnings ) = warnings_from( parse_plist( '[' x 500 . ']' x 500 ), 'x' );
	is $got =~ tr/[//, 500, 'writes every level';
	is "@warnings", '', 'without a warning';
	};

done_testing();
