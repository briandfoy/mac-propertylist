use strict;
use warnings;

use Test::More;

my $class = 'Mac::PropertyList';

subtest 'sanity' => sub {
	use_ok $class;
	can_ok $class, 'create_from';
	};

subtest 'arguments' => sub {
	my @table = (
		[ 'an array reference', [ 'Snoopy' ],         "<array>\n\t<string>Snoopy</string>\n</array>"                 ],
		[ 'a hash reference',   { dog => 'Snoopy' },  "<dict>\n\t<key>dog</key>\n\t<string>Snoopy</string>\n</dict>" ],
		[ 'a string',           'Snoopy',             '<string>Snoopy</string>'                                      ],
		);

	foreach my $row ( @table ) {
		my( $label, $argument, $expected ) = @$row;
		my $plist = eval { Mac::PropertyList::create_from( $argument ) };
		is $plist, Mac::PropertyList::XML_head() . "$expected\n" . Mac::PropertyList::XML_foot(),
			"makes a plist from $label";
		}
	};

subtest 'other references' => sub {
	my $plist = eval { Mac::PropertyList::create_from( \ 'Snoopy' ) };
	like $@, qr/\ADid not recognize argument!/, 'croaks for a scalar reference';
	is $plist, undef, 'returns nothing for a scalar reference';
	};

subtest 'multi-line strings' => sub {
	my $array = Mac::PropertyList::create_from_array( [ "one\ntwo\n\tthree" ] );
	like $array, qr|^\t<string>one\ntwo\n\tthree</string>$|m, 'create_from_array keeps the lines as they are';

	my $hash = Mac::PropertyList::create_from_hash( { "a\nb" => "one\ntwo" } );
	like $hash, qr|^\t<key>a\nb</key>\n\t<string>one\ntwo</string>$|m, 'create_from_hash keeps the lines as they are';
	};

subtest 'nested data' => sub {
	my $array = Mac::PropertyList::create_from_array( [ 'Snoopy', [ 'Woodstock', [] ], { b => "one\ntwo", a => {} } ] );
	is $array, Mac::PropertyList::XML_head() . <<"XML" . Mac::PropertyList::XML_foot(), 'create_from_array writes nested arrays and hashes';
<array>
	<string>Snoopy</string>
	<array>
		<string>Woodstock</string>
		<array/>
	</array>
	<dict>
		<key>a</key>
		<dict/>
		<key>b</key>
		<string>one
two</string>
	</dict>
</array>
XML

	my $hash = Mac::PropertyList::create_from_hash( { dogs => [ 'Snoopy', { brother => 'Spike' } ] } );
	is $hash, Mac::PropertyList::XML_head() . <<"XML" . Mac::PropertyList::XML_foot(), 'create_from_hash writes nested arrays and hashes';
<dict>
	<key>dogs</key>
	<array>
		<string>Snoopy</string>
		<dict>
			<key>brother</key>
			<string>Spike</string>
		</dict>
	</array>
</dict>
XML
	};

subtest 'empty containers' => sub {
	like Mac::PropertyList::create_from_array( [] ), qr|^<array/>$|m, 'create_from_array writes an empty array';
	like Mac::PropertyList::create_from_hash( {} ),  qr|^<dict/>$|m,  'create_from_hash writes an empty dictionary';
	};

subtest 'other references as values' => sub {
	my $array = Mac::PropertyList::create_from_array( [ 'Snoopy', \ 'a', sub { 1 }, 'Spike' ] );
	like $array, qr|<array>\n\t<string>Snoopy</string>\n\t<string>Spike</string>\n</array>|, 'create_from_array ignores them';

	my $hash = Mac::PropertyList::create_from_hash( { dog => 'Snoopy', bird => \ 'a' } );
	like $hash, qr|<dict>\n\t<key>dog</key>\n\t<string>Snoopy</string>\n</dict>|, 'create_from_hash ignores them';
	};

subtest 'data that contains itself' => sub {
	my $array = [ 'Snoopy' ];
	push @$array, { again => $array };

	my $plist = eval { Mac::PropertyList::create_from_array( $array ) };
	like $@, qr/\ACan't make a plist from data that contains itself at \Q$0\E line/, 'croaks with the line of the caller';
	is $plist, undef, 'returns nothing';
	pop @$array;

	my $shared = [ 'Woodstock' ];
	$plist = Mac::PropertyList::create_from_array( [ $shared, $shared ] );
	is scalar( () = $plist =~ /Woodstock/g ), 2, 'the same array can be there twice';
	is ref $shared, 'ARRAY', 'the data is not changed';
	};

done_testing();
