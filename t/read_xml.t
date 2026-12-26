#!/usr/bin/env perl

use strict;
use warnings;

use Encode     qw(encode);
use Test::More;

=encoding utf8

=head1 NAME

read_xml.t - accept and refuse the same XML plists as plutil

=head1 SYNOPSIS

	# run all the tests
	% perl Makefile.PL
	% make test

	# run a single test
	% prove t/read_xml.t

=head1 DESCRIPTION

What is accepted and what is refused come from what Apple's
C<plutil -convert xml1> did with the same text. The exception is the
named HTML entities, which B<plutil> refuses.

=head1 COPYRIGHT

Copyright © 2026-2027, brian d foy, C<< <briandfoy@pobox.com> >>

=head1 LICENSE

This file is licenses under the Artistic License 2.0. You should have
received a copy of this license with this distribution.

=cut

my $class = 'Mac::PropertyList';
use_ok( $class, qw(parse_plist) ) or BAIL_OUT( "$class did not compile\n" );

my $head  = Mac::PropertyList::XML_head();
my $foot  = Mac::PropertyList::XML_foot();
my $value = '<string>x</string>';

sub label { ( my $s = $_[0] ) =~ s/([^\x20-\x7E])/sprintf '\\x%02X', ord $1/ge; $s }

# A reader that never finishes is a failure, and not a test that hangs.
sub parse {
	my( $text ) = @_;
	my $plist = eval {
		local $SIG{ALRM} = sub { die "timed out\n" };
		eval { alarm 10 };
		my $p = parse_plist( $text );
		eval { alarm 0 };
		$p;
		};
	my $error = $@;
	eval { alarm 0 };
	return( $plist, $error );
	}

sub typed {
	my( $item ) = @_;
	my $type = $item->type;
	return [ $type, [ map { typed( $_ ) } @$item ] ] if $type eq 'array';
	return [ $type, { map { $_ => typed( $item->{$_} ) } keys %$item } ]
		if $type eq 'dict';
	return [ $type, $type eq 'uid' ? $item->integer : $item->value ];
	}

sub accepts {
	my( $label, $text, $expected ) = @_;
	my( $plist, $error ) = parse( $text );
	is_deeply( $plist && typed( $plist ), $expected, 'accepts ' . label( $label ) )
		or diag( $error );
	}

sub refuses {
	my( $label, $text ) = @_;
	my( $plist, $error ) = parse( $text );
	ok( ! defined $plist, 'refuses ' . label( $label ) );
	unlike( $error, qr/timed out|\ACan't /, '... with its own error' );
	}

# Put the element in an array so there is something after it.
sub element_is  { accepts( $_[0], "$head<array>\n$_[0]\n</array>\n$foot", [ array => [ $_[1] ] ] ) }
sub element_bad { refuses( $_, "$head<array>\n$_\n</array>\n$foot" ) for @_ }

subtest 'integer' => sub {
	my %good = (
		'0' => '0', '12' => '12', '-12' => '-12', '+5' => '5', '007' => '7', '-0' => '0',
		' 12' => '12', "\n12" => '12', '- 1' => '-1', '0x1f' => '31', '0X1F' => '31',
		'-0x1F' => '-31', '123456789012345678' => '123456789012345678',
		'18446744073709551615'  => '18446744073709551615',
		'0xFFFFFFFFFFFFFFFF'    => '18446744073709551615',
		'-9223372036854775808'  => '-9223372036854775808',
		'-0x8000000000000000'   => '-9223372036854775808',
		);
	element_is( "<integer>$_</integer>", [ integer => $good{$_} ] ) for sort keys %good;

	element_bad( map { "<integer>$_</integer>" } '', ' ', '12 ', '1.5', 'abc', '1 2', '0x', '0x1G',
		'0x 1F', '00x1', '+', '-', '--1', '1_000', '1e3', '12abc', "1\0", "\xC2\xA012", '&#49;',
		'12<!-- c -->', '1<![CDATA[2]]>', '18446744073709551616', '-9223372036854775809',
		'0x10000000000000000', '-0x8000000000000001' );
	element_bad( '<integer/>' );
	};

subtest 'real' => sub {
	my %good = (
		( map { $_ => $_ } '1.5', '.5', '5.', '1e5', '1.5E+3', '+1.5', '-0.0', '1e400',
			'nan', 'NaN', 'inf', '+inf', '-infinity', 'INFINITY' ),
		' 1.5' => '1.5', '<![CDATA[1.5]]>' => '1.5', '&#49;' => '1',
		);
	element_is( "<real>$_</real>", [ real => $good{$_} ] ) for sort keys %good;

	element_bad( map { "<real>$_</real>" } '', ' ', '1.5 ', 'abc', '1.5abc', '1,5', '.', 'e5', '1e',
		'1e+', '-', '1 2', '0x10', '-nan', 'nan(1)', 'infi', ' nan', ' inf', '1_0', '--1', '1..5',
		'1f', '1.5<!-- c -->' );
	element_bad( '<real/>' );
	};

subtest 'date' => sub {
	element_is( "<date>$_</date>", [ date => $_ ] )
		for '2001-01-01T00:00:00Z', '-2001-01-01T00:00:00Z', '12001-01-01T00:00:00Z';

	element_bad( map { "<date>$_</date>" } '', ' ', ' 2001-01-01T00:00:00Z', '2001-01-01T00:00:00Z ',
		'2001-01-01', '2001-1-1T0:0:0Z', '2001-01-01T00:00:00', '2001-01-01T00:00:00.5Z',
		'2001-01-01T00:00Z', '20010101T000000Z', 'yesterday', '2001-01-01 00:00:00 +0000',
		'+2001-01-01T00:00:00Z', '2001-01-01t00:00:00z', '2001-01-01T00:00:00Zx',
		'<![CDATA[2001-01-01T00:00:00Z]]>' );
	element_bad( '<date/>' );
	};

subtest 'data' => sub {
	element_is( '<data></data>', [ data => '' ] );
	element_is( "<data>\nYn\nBs\n</data>", [ data => 'bpl' ] );
	element_bad( '<data/>', '<data>YQ<!-- c -->==</data>', '<data><b></data>', '<data><![CDATA[YQ==]]></data>' );
	};

subtest 'string' => sub {
	my %good = (
		'' => '', ' a ' => ' a ', '&amp;&lt;&gt;&quot;&apos;' => q(&<>"'), '&amp;lt;' => '&lt;',
		'&#233;&#xe9;&#xE9;' => "\x{e9}\x{e9}\x{e9}", '&#x1F600;' => "\x{1F600}", '&#00000065;' => 'A', '&#0;' => "\0",
		'<![CDATA[<b>&amp;]]>' => '<b>&amp;', 'x<![CDATA[a]]>&amp;<![CDATA[</string>]]>y' => 'xa&</string>y',
		'&eacute;&nbsp;&euro;' => "\x{e9}\x{a0}\x{20ac}", '&amp;eacute;' => '&eacute;',
		'<![CDATA[&eacute;]]>' => '&eacute;',
		'a]]>b' => 'a]]>b', "a\nb" => "a\nb",
		);
	foreach my $tag ( qw(string key) ) {
		element_is( "<$tag>$_</$tag>", [ string => $good{$_} ] ) for sort keys %good;
		element_is( "<$tag/>", [ string => '' ] );
		}

	element_bad( map { "<string>$_</string>" } '&foo;', '&eacute', '&foo;&eacute;', '&', 'a & b', '&amp',
		'&AMP;', '& amp;', '&#xZZ;', '&#XE9;', '&#1F;', '&#xD800;', '&#x110000;', '&#99999999;', '&#000000065;',
		'<b>x</b>', 'a<b', 'a<!-- c -->b', '<![CDATA[a', '<![cdata[a]]>' );
	};

subtest 'named entities are written as characters' => sub {
	my $xml = Mac::PropertyList::plist_as_string( parse_plist( '<string>caf&eacute; &amp; &lt;b&gt;</string>' ) );
	like( $xml, qr|<string>caf\xC3\xA9 &amp; &lt;b&gt;</string>|, 'in UTF-8' );
	};

subtest 'tags' => sub {
	my %good = (
		'<string a="b">x</string>' => [ string => 'x' ], '<string >x</string >' => [ string => 'x' ],
		'<string />' => [ string => '' ], '<integer a="b">5</integer>' => [ integer => 5 ],
		'<true />' => [ true => 'true' ], '<true a="b"/>' => [ true => 'true' ],
		'<true a="<b/"/>' => [ true => 'true' ],
		'<true></true>' => [ true => 'true' ], '<false></false >' => [ false => 'false' ],
		'<array />' => [ array => [] ], '<array a="b"></array >' => [ array => [] ],
		"<array\n>\n<true/></array\n>" => [ array => [ [ true => 'true' ] ] ],
		'<dict />' => [ dict => {} ], '<dict a="b"></dict >' => [ dict => {} ],
		'<plist><true/></plist>' => [ true => 'true' ],
		"<!-- a\n<true/> -->\n<true/><!-- c\nd -->\n" => [ true => 'true' ],
		"<?a\n<true/> ?><true/><?b\nc?>" => [ true => 'true' ],
		);
	element_is( $_, $good{$_} ) for sort keys %good;

	element_bad( '<TRUE/>', '<foo/>', '<foo>x</foo>', 'text', 'x<true/>', '<true/>x', '< true/>',
		'<true/ >', '<true>', '<true>x</true>', '<true> </true>', '<true></false>', '<string/a/>',
		'<stringx>y</stringx>', '<string>x', '<string>x</ string>', '<array></dict>', '<array>',
		'</array>', "\x0C<true/>", "\xC2\xA0<true/>", '<!-- c', '<?foo><true/>', '<plist/>' );
	};

subtest 'dict' => sub {
	my $x = [ string => 'x' ];
	my %good = (
		'<key/>' => '', '<key />' => '', '<key></key>' => '', '<key> a </key>' => ' a ',
		'<key a="b">a</key >' => 'a', '<key>&amp;&#233;</key>' => "&\x{e9}", '<key>&eacute;</key>' => "\x{e9}", '<key><![CDATA[&]]></key>' => '&',
		'<!-- c --><key>a</key><!-- c -->' => 'a',
		);
	element_is( "<dict>$_$value</dict>", [ dict => { $good{$_} => $x } ] ) for sort keys %good;

	element_bad( map { "<dict>$_</dict>" } $value, '<key>a</key>', "<key>a</key>$value$value", 'x',
		"<key>a</key>x$value", "<key>&foo;</key>$value", "<key>a<!-- c --></key>$value" );
	};

subtest 'uid' => sub {
	my %good = ( '<integer>1</integer>' => 1, '<real>1.9</real>' => 1, '<integer>-1</integer>' => 4294967295,
		'<integer>4294967295</integer>' => 4294967295, '<integer>4294967301</integer>' => 5 );
	element_is( "<dict><key>CF\$UID</key>$_</dict>", [ uid => $good{$_} ] ) for sort keys %good;

	element_is( "<dict><key>CF\$UID</key>$value</dict>", [ dict => { 'CF$UID' => [ string => 'x' ] } ] );
	};

subtest 'document' => sub {
	my $x     = [ string => 'x' ];
	my $xml   = '<?xml version="1.0" encoding="UTF-8"?>';
	my $plist = "<plist version=\"1.0\">$value</plist>";
	my %good = (
		'no DOCTYPE'             => "$xml\n$plist",
		'no declaration'         => $plist,
		'DOCTYPE first'          => "<!DOCTYPE plist>$plist",
		'DOCTYPE on many lines'  => "$xml\n<!DOCTYPE plist PUBLIC\n\"a\"\n\"b\">\n$plist",
		'no plist element'       => "$xml\n$value",
		'only an element'        => $value,
		'a byte-order mark'      => "\xEF\xBB\xBF$xml$plist",
		'space first'            => "\n $xml$plist",
		'a comment first'        => "<!-- c -->$xml$plist",
		'a comment at the end'   => "$xml<plist>$value<!-- c --></plist>",
		'text after the plist'   => "$xml${plist}junk",
		'two plists'             => "$xml$plist$plist",
		'text after an element'  => "${value}junk",
		'single quotes'          => "<?xml version='1.0' encoding='utf-8'?>$plist",
		);
	accepts( $_, $good{$_}, $x ) for sort keys %good;

	my %bad = (
		'only a declaration'          => "$xml\n",
		'an empty plist'              => "$head$foot",
		'two values'                  => "$xml<plist>$value$value</plist>",
		'text after the value'        => "$xml<plist>${value}junk</plist>",
		'no closing plist'            => "$xml<plist>$value",
		'an open array'               => "$xml<plist><array>$value</plist>",
		'an open array and blanks'    => "$xml<plist><array>\n\n\n",
		'an open string'              => "$xml<plist><string>\n\n\n",
		'an open comment'             => "$xml<plist>$value<!-- c </plist>",
		'an internal DTD'             => "$xml<!DOCTYPE plist [ <!ENTITY a \"b\"> ]>$plist",
		'a lowercase doctype'         => "$xml<!doctype plist>$plist",
		'an unknown element'          => '<foo/>',
		'a damaged encoding'          => "<?xml version=\"1.0\" encoding=\"&amp;UTF-8\"?>$plist",
		'an open encoding'            => "<?xml version=\"1.0\" encoding=\"UTF-8?>$plist",
		'an unknown encoding'         => "<?xml version=\"1.0\" encoding=\"bogus\"?>$plist",
		);
	refuses( $_, $bad{$_} ) for sort keys %bad;
	};

subtest 'encodings' => sub {
	my $expected = [ string => "\x{e9}" ];
	my $text     = sub { "<?xml version=\"1.0\" encoding=\"$_[0]\"?><plist><string>\x{e9}</string></plist>" };

	accepts( $_, encode( $_, $text->( $_ ) ), $expected ) for qw(UTF-8 ISO-8859-1 windows-1252);
	accepts( "$_ with a mark", encode( $_, "\x{FEFF}" . $text->( 'UTF-16' ) ), $expected )
		for qw(UTF-16BE UTF-16LE);
	accepts( 'characters', "<string>\x{e9}\x{2200}</string>", [ string => "\x{e9}\x{2200}" ] );
	};

done_testing();
