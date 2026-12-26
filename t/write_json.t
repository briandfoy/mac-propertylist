#!/usr/bin/env perl

use strict;
use warnings;

use File::Spec::Functions qw(catfile);
use Test::More;

=encoding utf8

=head1 NAME

write_json.t - write JSON plists

=head1 SYNOPSIS

	# run all the tests
	% perl Makefile.PL
	% make test

	# run a single test
	% prove t/write_json.t

=head1 DESCRIPTION

The expected output, and what is refused, come from what Apple's
C<plutil -convert json> did with the same values.

=head1 COPYRIGHT

Copyright © 2026-2027, brian d foy, C<< <briandfoy@pobox.com> >>

=head1 LICENSE

This file is licenses under the Artistic License 2.0. You should have
received a copy of this license with this distribution.

=cut

my $class = 'Mac::PropertyList::WriteJSON';
use_ok( $class, qw(as_string) ) or BAIL_OUT( "$class did not compile\n" );
use_ok( 'Mac::PropertyList', qw(parse_plist parse_plist_file) );

sub item { my $type = shift; "Mac::PropertyList::$type"->new( @_ ) }

subtest 'values' => sub {
	my @table = (
		[ item( 'true' ),                             'true'                    ],
		[ item( 'false' ),                            'false'                   ],
		[ undef,                                      'null'                    ],
		[ item( integer => '0' ),                     '0'                       ],
		[ item( integer => '-0' ),                    '0'                       ],
		[ item( integer => '+5' ),                    '5'                       ],
		[ item( integer => '007' ),                   '7'                       ],
		[ item( integer => '0x1F' ),                  '31'                      ],
		[ item( integer => '-0x1F' ),                 '-31'                     ],
		[ item( integer => '0X1F' ),                  '31'                      ],
		[ item( integer => '-9223372036854775808' ),  '-9223372036854775808'    ],
		[ item( integer => '18446744073709551615' ),  '18446744073709551615'    ],
		[ item( real => '1.0' ),                      '1'                       ],
		[ item( real => '0.1' ),                      '0.10000000000000001'     ],
		[ item( real => 0.1 ),                        '0.10000000000000001'     ],
		[ item( real => '3.14159' ),                  '3.1415899999999999'      ],
		[ item( real => '-0.0' ),                     '-0'                      ],
		[ item( real => '+1.5' ),                     '1.5'                     ],
		[ item( real => '.5' ),                       '0.5'                     ],
		[ item( real => '5.' ),                       '5'                       ],
		[ item( real => '1e3' ),                      '1000'                    ],
		[ item( real => '1e16' ),                     '10000000000000000'       ],
		[ item( real => '1e17' ),                     '1e+17'                   ],
		[ item( real => '1e100' ),                    '1e+100'                  ],
		[ item( real => '-2.53' ),                    '-2.5299999999999998'     ],
		[ item( real => 1 + 2**-52 ),                 '1.0000000000000002'      ],
		[ item( real => '1e-7' ),                     '9.9999999999999995e-08'  ],
		[ item( real => '123456789.125' ),            '123456789.125'           ],
		[ item( real => '18446744073709551616' ),     '1.8446744073709552e+19'  ],
		[ item( string => '' ),                       '""'                      ],
		[ item( string => '12' ),                     '"12"'                    ],
		[ item( string => qq(a/b "q" \\ ') ),         q("a\/b \"q\" \\\\ '")    ],
		[ item( string => "\x08\t\n\x0B\x0C\r" ),     '"\b\t\n\u000b\f\r"'      ],
		[ item( string => "\0\x01\x1F\x7F" ),         qq("\\u0000\\u0001\\u001f\x7F") ],
		[ item( string => "\x{e9}\x{2028}\x{1F600}" ), qq("\xC3\xA9\xE2\x80\xA8\xF0\x9F\x98\x80") ],
		[ item( ustring => "\x{e9}" ),                qq("\xC3\xA9")            ],
		[ 'plain',                                    '"plain"'                 ],
		[ 12,                                         '"12"'                    ],
		[ item( 'dict' ),                             '{}'                      ],
		[ item( 'array' ),                            '[]'                      ],
		[ {},                                         '{}'                      ],
		[ [ 'a', [ 'b' ] ],                           '["a",["b"]]'             ],
		);

	foreach my $row ( @table ) {
		my( $value, $json ) = @$row;
		is( as_string( [ $value ] ), "[$json]", "writes $json" );
		}
	};

subtest 'dict' => sub {
	my $dict = item( dict => {
		'b'   => item( integer => 1 ),
		'a/"' => item( array => [ item( 'true' ), item( 'dict' ) ] ),
		} );
	is( as_string( $dict ), '{"a\/\"":[true,{}],"b":1}', 'sorted, with escaped keys' );
	};

subtest 'refuses' => sub {
	no warnings 'utf8'; # old perls warn about chr 0xD800
	my $loop = [];
	push @$loop, $loop;

	my @table = (
		[ 'data'          => [ item( data => 'abc' ) ],                 qr/<data> items/ ],
		[ 'date'          => [ item( date => '2001-01-01T00:00:00Z' ) ], qr/<date> items/ ],
		[ 'uid'           => [ item( uid => '01' ) ],                   qr/UID items/ ],
		[ 'nan'           => [ item( real => 'nan' ) ],                 qr/<real> .* such as nan,/ ],
		[ 'infinity'      => [ item( real => '-infinity' ) ],           qr/<real> .* such as -infinity,/ ],
		[ 'numeric inf'   => [ item( real => 9**9**9 ) ],               qr/<real> items/ ],
		[ 'overflow'      => [ item( real => '1e400' ) ],               qr/<real> .* such as 1e400,/ ],
		[ 'bad real'      => [ item( real => 'abc' ) ],                 qr/<real> .* such as abc,/ ],
		[ 'bad integer'   => [ item( integer => '1.5' ) ],              qr/<integer> .* such as 1\.5,/ ],
		[ 'big integer'   => [ item( integer => '18446744073709551616' ) ], qr/<integer> items/ ],
		[ 'small integer' => [ item( integer => '-9223372036854775809' ) ], qr/<integer> items/ ],
		[ 'surrogate'     => [ item( string => chr 0xD800 ) ],          qr/strings .*surrogate/ ],
		[ 'nested'        => { a => [ 'x', { b => item( data => '' ) } ] }, qr/<data> items/, '{a}[1]{b}' ],
		[ 'loop'          => $loop,                                     qr/structures that contain themselves/ ],
		[ 'code'          => [ sub { 1 } ],                             qr/CODE items/ ],
		[ 'top string'    => item( string => 'a' ),                     q(a <string>) ],
		[ 'top integer'   => item( integer => 1 ),                      q(an <integer>) ],
		[ 'top true'      => item( 'true' ),                            q(a <true>) ],
		[ 'top data'      => item( data => 'a' ),                       qr/<data> items/, 'the top level' ],
		[ 'top plain'     => 'abc',                                     q(a <string>) ],
		[ 'top undef'     => undef,                                     q(an undefined value) ],
		);

	foreach my $row ( @table ) {
		my( $label, $value, $what, $where ) = @$row;
		$where //= '[0]';
		my $pattern = ref $what
			? qr/\A$what.* cannot be represented in JSON \(found at \Q$where\E\) at /
			: qr/\A\Qthe top level of a JSON plist must be an array or a dictionary, and not $what\E at /;
		my @warnings;
		local $SIG{__WARN__} = sub { push @warnings, @_ };
		my @got = as_string( $value );
		is( scalar @got, 0, "$label: returns nothing" );
		is( scalar @warnings, 1, "$label: warns once" );
		like( $warnings[0], $pattern, "$label: says why and where" );
		}
	};

subtest 'a shared value is not a loop' => sub {
	my $shared = item( string => 'x' );
	is( as_string( [ $shared, $shared ] ), '["x","x"]', 'written twice' );
	};

subtest 'deep nesting' => sub {
	my @warnings;
	local $SIG{__WARN__} = sub { push @warnings, @_ };
	my $json = '[' x 500 . ']' x 500;
	ok( as_string( parse_plist( $json ) ) eq $json, 'round trips' );
	is_deeply( \@warnings, [], 'no warnings' );
	};

subtest 'round trip' => sub {
	my $json = qq({"a":[1,-2.5,true,false,null],"b":{"c":"\xC3\xA9\\n\\/"},"d":18446744073709551615});
	is( as_string( parse_plist( $json ) ), $json, 'JSON to JSON' );
	};

subtest 'from other formats' => sub {
	my %from = (
		'ASCII'  => '{ b = (1, 2.5); a = "x"; }',
		'binary' => do {
			require Mac::PropertyList::WriteBinary;
			Mac::PropertyList::WriteBinary::as_string( { b => [ 1, 2.5 ], a => 'x' } );
			},
		'XML'    => Mac::PropertyList::XML_head()
			. '<dict><key>b</key><array><string>1</string><string>2.5</string></array><key>a</key><string>x</string></dict>'
			. Mac::PropertyList::XML_foot(),
		);
	is( as_string( parse_plist( $from{$_} ) ), '{"a":"x","b":["1","2.5"]}', "$_ to JSON" )
		for sort keys %from;
	};

done_testing();
