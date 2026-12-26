#!/usr/bin/env perl

use strict;
use warnings;

use Test::More;

=encoding utf8

=head1 NAME

write_objc.t - write property lists as Objective-C source code

=head1 SYNOPSIS

	# run all the tests
	% perl Makefile.PL
	% make test

	# run a single test
	% prove t/write_objc.t

=head1 DESCRIPTION

The expected output comes from what Apple's C<plutil -convert objc>
did with the same values on macOS 15.7.9, including the mistakes that it
makes. C<plutil> doesn't warn about them, but C<as_string> does.

=head1 COPYRIGHT

Copyright © 2026-2027, brian d foy, C<< <briandfoy@pobox.com> >>

=head1 LICENSE

This file is licenses under the Artistic License 2.0. You should have
received a copy of this license with this distribution.

=cut

my $class = 'Mac::PropertyList::WriteObjC';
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

	is as_string( $plist, 'dogs/snoopy.plist' ), <<'OBJC', 'indents by four spaces';
/// Generated from snoopy.plist
__attribute__((visibility("hidden")))
NSDictionary * const snoopy = @{
    @"9" : @"nine",
    @"10" : @"ten",
    @"nested" : @{
        @"a" : @[
            @1,
            @{
            },
            @[
            ],
        ],
    },
    @"off" : @NO,
    @"size" : @-2.500000,
};
OBJC
	};

subtest 'values' => sub {
	my @table = (
		[ item( 'true' ),                             'NSNumber', '@YES'                  ],
		[ item( 'false' ),                            'NSNumber', '@NO'                   ],
		[ item( integer => '-0x1F' ),                 'NSNumber', '@-31'                  ],
		[ item( integer => '18446744073709551615' ),  'NSNumber', '@18446744073709551615' ],
		[ item( real => '5' ),                        'NSNumber', '@5.000000'             ],
		[ item( string => '' ),                       'NSString', '@""'                   ],
		[ item( string => "say\t\"hi\"" ),            'NSString', qq(\@"say\t\\"hi\\"")   ],
		[ item( ustring => "\x{e9}" ),                'NSString', qq(\@"\xC3\xA9")        ],
		[ 'plain',                                    'NSString', '@"plain"'              ],
		[ [],                                         'NSArray',  "\@[\n]"                ],
		[ {},                                         'NSDictionary', "\@{\n}"            ],
		);

	foreach my $row ( @table ) {
		my( $value, $type, $objc ) = @$row;
		my( $got, @warnings ) = warnings_from( $value, 'x.plist' );
		is $got, qq(/// Generated from x.plist\n__attribute__((visibility("hidden")))\n$type * const x = $objc;\n), "writes $objc";
		is "@warnings", '', '... without a warning';
		}
	};

subtest 'the name of the variable' => sub {
	my @table = (
		[ 'a.b.c',            'a.b'       ],
		[ '.hidden',          '.hidden'   ],
		[ '...x',             '...x'      ],
		[ '....x',            '...'       ],
		[ 'a. b',             'a._b'      ],
		[ 'my-test.plist',    'my_test'   ],
		[ 'my dog.plist',     'my_dog'    ],
		[ '+x+.plist',        'x'         ],
		[ 'a+b.plist',        'a+b'       ],
		[ "\xC3\xA9.plist",   "\xC3\xA9"  ],
		[ undef,              'stdin'     ],
		);

	foreach my $row ( @table ) {
		my( $file, $name ) = @$row;
		my( $got ) = warnings_from( 'x', $file );
		my( $got_name ) = $got =~ qr/ const (.*) = \@"x";$/m;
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
		my( $escaped ) = $got =~ /^NSString \* const x = \@"(.*)";\n\z/ms;
		is $escaped, $expected, "writes $string as $expected";
		}
	};

subtest 'the order of the keys' => sub {
	my @keys = (
		'', ' a', '_', '-', '-5', '-10', '!', '.', '/', '~', '$x', '0', '1', '01', '1.9', '1.10',
		'2', '10', 'A', 'a b', 'a_b', 'a-b', 'a.b', 'a9', 'a09', 'A9', 'a10', 'ab', 'aB', 'Ab', 'AB', 'b', 'Z',
		);
	my( $got ) = warnings_from( { map { ( $_ => 'x' ) } reverse @keys }, 'x' );
	is_deeply [ $got =~ /^    \@"(.*)" : /mg ], \@keys, 'is the one that plutil uses';
	};

subtest 'warns about the mistakes that it copies from plutil' => sub {
	my @table = (
		[ 'an illegal name',         'x',                     'a.b.plist',     qr/name of a variable: a\.b /                ],
		[ 'a name with a digit',     'x',                     '1x.plist',      qr/name of a variable: 1x /                  ],
		[ 'a reserved word',         'x',                     'int.plist',     qr/name of a variable: int /                 ],
		[ 'a name already in use',   'x',                     'YES.plist',     qr/name of a variable: YES /                 ],
		[ 'no file name',            'x',                     undef,           qr/name of a variable: stdin /               ],
		[ 'an empty name',           'x',                     '+.plist',       qr/name of a variable: \(nothing\) /         ],
		[ 'a backslash',             [ 'C:\new' ],            'x',             qr/backslash or quote.* string at \[0\]\) /    ],
		[ 'two backslashes',         { a => 'a\\\\b c\\\\d' }, 'x',            qr/backslash or quote.* string at \{a\}\) /    ],
		[ 'a backslash in a key',    { 'a\n' => 'b' },        'x',             qr/backslash or quote.* key at \{a\\n\}\) /    ],
		[ 'a line break',            [ "a\nb" ],              'x',             qr/line break.* string at \[0\]\) /            ],
		[ 'lost digits',             [ item( real => '0.123456789' ) ], 'x',   qr/loses digits.* <real> at \[0\]\) /          ],
		[ 'infinity',                [ item( real => 'inf' ) ], 'x',           qr/no number called inf.* <real> at \[0\]\) /  ],
		[ 'the smallest integer',    [ item( integer => '-9223372036854775808' ) ], 'x', qr/positive.* <integer> at \[0\]\) / ],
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
		[ 'data',         [ item( data => 'abc' ) ],                       qr/<data> items/             ],
		[ 'a date',       [ item( date => '2001-01-01T00:00:00Z' ) ],      qr/<date> items/             ],
		);

	foreach my $row ( @table ) {
		my( $label, $value, $pattern ) = @$row;
		my( $got, @warnings ) = warnings_from( $value, 'a.b.c' );
		is $got, undef, "$label: returns nothing";
		is scalar @warnings, 1, "$label: warns once";
		like $warnings[0], qr/\A$pattern.* cannot be represented in Objective-C \(found at \[0\]\) at \Q$0\E line /, "$label: says why and where";
		}
	};

subtest 'deep nesting' => sub {
	my( $got, @warnings ) = warnings_from( parse_plist( '[' x 500 . ']' x 500 ), 'x' );
	is $got =~ tr/[//, 500, 'writes every level';
	is "@warnings", '', 'without a warning';
	};

done_testing();
