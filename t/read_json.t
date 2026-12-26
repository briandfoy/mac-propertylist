#!/usr/bin/env perl

use strict;
use warnings;

use Encode                qw(encode);
use File::Spec::Functions qw(catfile);
use File::Temp qw(tempdir);
use Test::More;

=encoding utf8

=head1 NAME

read_json.t - read JSON plists

=head1 SYNOPSIS

	# run all the tests
	% perl Makefile.PL
	% make test

	# run a single test
	% prove t/read_json.t

=head1 DESCRIPTION

What is accepted, what is rejected, and the type of each value come from
what Apple's C<plutil -convert> did with the same text.

=head1 COPYRIGHT

Copyright © 2026-2027, brian d foy, C<< <briandfoy@pobox.com> >>

=head1 LICENSE

This file is licenses under the Artistic License 2.0. You should have
received a copy of this license with this distribution.

=cut

my $class = 'Mac::PropertyList::ReadJSON';
use_ok( $class ) or BAIL_OUT( "$class did not compile\n" );
use_ok( 'Mac::PropertyList', qw(parse_plist parse_plist_file plist_as_string) );

# Turn a plist into nested [ type => value ] pairs, so that is_deeply
# checks the types too.
sub typed {
	my( $item ) = @_;
	return $item unless ref $item;
	my $type = $item->type;
	return [ $type, [ map { typed( $_ ) } @$item ] ] if $type eq 'array';
	return [ $type, { map { $_ => typed( $item->{$_} ) } keys %$item } ]
		if $type eq 'dict';
	return [ $type, $item->value ];
	}

sub read_json { typed( $class->new( \ $_[0] )->plist ) }

subtest 'values' => sub {
	my @table = (
		[ 'true'                   => true    => 'true'                   ],
		[ 'false'                  => false   => 'false'                  ],
		[ '0'                      => integer => '0'                      ],
		[ '-0'                     => integer => '0'                      ],
		[ '-1'                     => integer => '-1'                     ],
		[ '9223372036854775807'    => integer => '9223372036854775807'    ],
		[ '18446744073709551615'   => integer => '18446744073709551615'   ],
		[ '18446744073709551616'   => real    => '18446744073709551616'   ],
		[ '-9223372036854775808'   => integer => '-9223372036854775808'   ],
		[ '-9223372036854775809'   => real    => '-9223372036854775809'   ],
		[ '1.0'                    => real    => '1.0'                    ],
		[ '-1.5'                   => real    => '-1.5'                   ],
		[ '1e3'                    => real    => '1e3'                    ],
		[ '1.5E-7'                 => real    => '1.5E-7'                 ],
		[ '""'                     => string  => ''                       ],
		[ '"12"'                   => string  => '12'                     ],
		[ q("it's")                => string  => "it's"                   ],
		[ '"\"\\\\\/\b\f\n\r\t"'   => string  => qq("\\/\x08\x0C\n\r\t)   ],
		[ '"\u00e9\u00E9"'         => string  => "\x{e9}\x{e9}"           ],
		[ '"\ud83d\ude00"'         => string  => "\x{1F600}"              ],
		[ '"a\u0000b"'             => string  => "a\0b"                   ],
		[ qq("\xC3\xA9\x7F")       => string  => "\x{e9}\x7F"             ],
		[ qq("\xEF\xBB\xBFa")      => string  => "\x{FEFF}a"              ],
		);

	foreach my $row ( @table ) {
		my( $json, $type, $value ) = @$row;
		my $got = eval { read_json( "[$json]" ) };
		is_deeply( $got, [ array => [ [ $type => $value ] ] ], "$json is a $type" )
			or diag( $@ );
		}
	};

subtest 'containers' => sub {
	my @table = (
		[ 'empty array'     => '[]',                  [ array => [] ] ],
		[ 'empty dict'      => '{}',                  [ dict => {} ] ],
		[ 'whitespace'      => " \t\r\n[ 1 , 2 ]\n",  [ array => [ [ integer => 1 ], [ integer => 2 ] ] ] ],
		[ 'nested'          => '{"a":[{"b":true}]}',  [ dict => { a => [ array => [ [ dict => { b => [ true => 'true' ] } ] ] ] } ] ],
		[ 'trailing commas' => '{"a":[1,],}',         [ dict => { a => [ array => [ [ integer => 1 ] ] ] } ] ],
		[ 'duplicate keys'  => '{"a":1,"\u0061":2}',  [ dict => { a => [ integer => 2 ] } ] ],
		[ 'empty key'       => '{"":1}',              [ dict => { '' => [ integer => 1 ] } ] ],
		[ 'CF$UID'          => '[{"CF$UID":1}]',      [ array => [ [ dict => { 'CF$UID' => [ integer => 1 ] } ] ] ] ],
		[ 'null'            => '[null,{"a":null}]',   [ array => [ undef, [ dict => { a => undef } ] ] ] ],
		);

	foreach my $row ( @table ) {
		my( $label, $json, $expected ) = @$row;
		my $got = eval { read_json( $json ) };
		is_deeply( $got, $expected, $label ) or diag( $@ );
		}
	};

subtest 'deep nesting' => sub {
	my @warnings;
	local $SIG{__WARN__} = sub { push @warnings, @_ };
	my $plist = eval { $class->new( \ ( '[' x 500 . ']' x 500 ) )->plist };
	isa_ok( $plist, 'Mac::PropertyList::array' );
	is_deeply( \@warnings, [], 'no warnings' );
	};

subtest 'encodings' => sub {
	my $json     = qq({"\x{2200}":"\x{e9}\x{1F600}"});
	my $expected = [ dict => { "\x{2200}" => [ string => "\x{e9}\x{1F600}" ] } ];

	my %bytes = (
		'characters'               => $json,
		'UTF-8'                    => encode( 'UTF-8',    $json ),
		'UTF-8 with a mark'        => encode( 'UTF-8',    "\x{FEFF}$json" ),
		'UTF-16BE'                 => encode( 'UTF-16BE', $json ),
		'UTF-16BE with a mark'     => encode( 'UTF-16BE', "\x{FEFF}$json" ),
		'UTF-16LE'                 => encode( 'UTF-16LE', $json ),
		'UTF-16LE with a mark'     => encode( 'UTF-16LE', "\x{FEFF}$json" ),
		);

	foreach my $label ( sort keys %bytes ) {
		my $text = $bytes{$label};
		is_deeply( eval { read_json( $text ) }, $expected, $label ) or diag( $@ );
		is_deeply( eval { typed( parse_plist( $text ) ) }, $expected, "$label with parse_plist" )
			or diag( $@ );
		}
	};

subtest 'rejects' => sub {
	my @reject = (
		'', ' ', 'null', 'true', '12', '"abc"', '[', '[1', '{', '{"a"', '{"a":', '{"a":1',
		'[1]]', '{"a":1}}', '[1] x', "[1]\0", '[,]', '[,1]', '[1,,2]', '[1,,]', '{,}', '{"a":1,,}',
		'[1 2]', '["a" "b"]', '{"a":1 "b":2}', '{"a" 1}', '{"a":}', '{"a"}', '{1:2}', '{a:1}',
		'{"a"="b";}', '[01]', '[-01]', '[00]', '[+1]', '[-]', '[.5]', '[5.]', '[1e]', '[1.5e+]',
		'[0x1F]', '[1e400]', '[-1e400]', '[NaN]', '[Infinity]', '[TRUE]', '[tru]', '[truex]', '[nullx]',
		"['a']", '["a]', '["\x"]', '["\u12"]', '["\U0041"]', '["\ud800"]', '["\ude00"]',
		'["\ud83dx"]', '["\ud83d\u0041"]', "[\"a\tb\"]", "[\"a\nb\"]", "[\"a\x01b\"]",
		"[\"\xE9\"]", "[\"\xA9\"]", "[\x0C1]", "[\xC2\xA01]", '[1/*x*/]', "// x\n[1]",
		);

	foreach my $json ( @reject ) {
		( my $label = $json ) =~ s/([^\x20-\x7E])/sprintf '\\x%02X', ord $1/ge;
		my $plist = eval { $class->new( \$json )->plist };
		ok( ! defined $plist, "<$label> is rejected" );
		like( $@, qr/JSON plist/, "<$label> error names the format" );
		}

	eval { $class->new( \ "[\n1,\n2 3]" ) };
	like( $@, qr/line 3 of the JSON plist/, 'the error has the line number' );
	};

subtest 'parse_plist' => sub {
	my @json = (
		[ '[1]'            => [ array => [ [ integer => 1 ] ] ] ],
		[ '{"a":1}'        => [ dict => { a => [ integer => 1 ] } ] ],
		[ qq( {\n"a\\"b" : 1}) => [ dict => { 'a"b' => [ integer => 1 ] } ] ],
		[ '{}'             => [ dict => {} ] ],
		);
	my @ascii = (
		[ '{"a"="b";}'     => [ dict => { a => [ string => 'b' ] } ] ],
		[ '{"a";}'         => [ dict => { a => [ string => 'a' ] } ] ],
		[ '{"a:"="[1]";}'  => [ dict => { 'a:' => [ string => '[1]' ] } ] ],
		[ '("a")'          => [ array => [ [ string => 'a' ] ] ] ],
		[ '"abc"'          => [ string => 'abc' ] ],
		);

	is_deeply( eval { typed( parse_plist( $_->[0] ) ) }, $_->[1], "$_->[0] as JSON" )
		or diag( $@ ) for @json;
	is_deeply( eval { typed( parse_plist( $_->[0] ) ) }, $_->[1], "$_->[0] as ASCII" )
		or diag( $@ ) for @ascii;

	ok( ! eval { parse_plist( '{"a":1 "b"}' ) }, 'broken JSON is rejected' );
	like( $@, qr/JSON plist/, 'and the error is from the JSON reader' );
	};

subtest 'file' => sub {
	my $expected = [ dict => {
		billions              => [ integer => '5123456789' ],
		trillions             => [ integer => '8765123456789' ],
		quadrillions          => [ integer => '1298765123456789' ],
		big_negative          => [ integer => '-1234567890123' ],
		max_64_bit_signed_int => [ integer => '9223372036854775807' ],
		min_64_bit_signed_int => [ integer => '-9223372036854775808' ],
		} ];

	my $file = catfile( qw(plists 64bit-json.plist) );
	is_deeply( typed( $class->new( $file )->plist ), $expected, 'from a filename' );

	open my $fh, '<:raw', $file or die "Could not open $file: $!";
	is_deeply( typed( $class->new( $fh )->plist ), $expected, 'from a filehandle' );

	is_deeply( typed( parse_plist_file( $file ) ), $expected, 'with parse_plist_file' );
	};

subtest 'to XML' => sub {
	my $xml = plist_as_string( parse_plist( '{"b":[1,true,"x&y"],"a":{}}' ) );
	is( $xml, Mac::PropertyList::XML_head() . <<'XML' . Mac::PropertyList::XML_foot(), 'the same as plutil' );
<dict>
	<key>a</key>
	<dict/>
	<key>b</key>
	<array>
		<integer>1</integer>
		<true/>
		<string>x&amp;y</string>
	</array>
</dict>
XML
	};

subtest 'errors give the line of the caller' => sub {
	my $bad = "{\n\t\"a\": 1,\n\t\"b\": }\n";

	my $file = catfile( tempdir( CLEANUP => 1 ), 'bad.plist' );
	open my $out, '>:raw', $file or BAIL_OUT( "Could not open $file: $!" );
	print {$out} $bad;
	close $out;

	open my $fh, '<:raw', $file or BAIL_OUT( "Could not open $file: $!" );

	my %calls = (
		'new'              => sub { $class->new( \ $bad ) },
		'parse_plist'      => sub { parse_plist( $bad ) },
		'parse_plist_file' => sub { parse_plist_file( $file ) },
		'parse_plist_fh'   => sub { Mac::PropertyList::parse_plist_fh( $fh ) },
		);

	foreach my $name ( sort keys %calls ) {
		ok( ! eval { $calls{$name}->(); 1 }, "$name dies" );
		like( $@, qr/ at line 3 of the JSON plist at \Q$0\E line \d+\.?$/, '... and says where' );
		}
	};

subtest 'line endings in errors' => sub {
	foreach my $row ( [ '\n', "\n" ], [ '\r', "\r" ], [ '\r\n', "\r\n" ] ) {
		my( $label, $end ) = @$row;
		( my $text = "{\n\t\"a\": 1,\n\t\"b\": }\n" ) =~ s/\n/$end/g;
		ok( ! eval { $class->new( \ $text ); 1 }, "$label dies" );
		like( $@, qr/ at line 3 of the JSON plist/, '... with the right line' );
		}
	};

done_testing();
