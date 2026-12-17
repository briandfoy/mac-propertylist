#!/usr/bin/env perl

use strict;
use warnings;

use File::Spec::Functions qw(catfile);
use Test::More;

=encoding utf8

=head1 NAME

write_ascii.t - write old-style ASCII plists

=head1 SYNOPSIS

	# run all the tests
	% perl Makefile.PL
	% make test

	# run a single test
	% prove t/write_ascii.t

=head1 DESCRIPTION

Every accepted fixture in F<plists/ascii> must survive a trip through
ReadASCII, WriteASCII and ReadASCII again. The other subtests check
how each type is written and what WriteASCII refuses.

=head1 COPYRIGHT

Copyright © 2026, brian d foy, C<< <briandfoy@pobox.com> >>

=head1 LICENSE

This file is licenses under the Artistic License 2.0. You should have
received a copy of this license with this distribution.

=cut

my $class = 'Mac::PropertyList::WriteASCII';
use_ok( $class, qw(as_string) ) or BAIL_OUT( "$class did not compile\n" );
use_ok( 'Mac::PropertyList::ReadASCII' );

my $dir = catfile( qw(plists ascii) );
opendir my $dh, $dir or BAIL_OUT( "Could not open $dir: $!" );
my @accept = sort grep { /-accept-.*\.plist\z/ && ! /\A4[01]-/ } readdir $dh;
closedir $dh;

is( scalar @accept, 39, 'found the fixtures to accept' );

subtest 'round trip' => sub {
	foreach my $name ( @accept ) {
		my $plist  = Mac::PropertyList::ReadASCII->new( catfile( $dir, $name ) )->plist;
		my $string = as_string( $plist );

		like( $string, qr/\A[\t\n\x20-\x7E]*\z/, "$name is written as pure ASCII" );

		my $again = eval { Mac::PropertyList::ReadASCII->new( \ $string )->plist };
		is_deeply( typed( $again ), typed( $plist ), "$name reads back the same" )
			or diag( $@, $string );
		}
	};

subtest 'layout' => sub {
	my $plist = Mac::PropertyList::dict->new( {
		name  => Mac::PropertyList::string->new( 'Snoopy' ),
		empty => Mac::PropertyList::array->new( [] ),
		list  => Mac::PropertyList::array->new( [
			Mac::PropertyList::string->new( 'a b' ),
			Mac::PropertyList::dict->new( {
				'key with space' => Mac::PropertyList::data->new( "\x00\xff" ),
				} ),
			] ),
		} );

	is( as_string( $plist ), <<'HERE', 'nested containers' );
{
    empty = ();
    list = (
        "a b",
        {
            "key with space" = <00ff>;
        }
    );
    name = Snoopy;
}
HERE

	is( as_string( Mac::PropertyList::dict->new( {} ) ), "{}\n", 'empty dict' );
	is( as_string( { a => [ 1, 'two' ] } ), "{\n    a = (\n        1,\n        two\n    );\n}\n",
		'unblessed hash and array' );

	my $shared = [ 'x' ];
	is( as_string( [ $shared, $shared ] ), "(\n    (\n        x\n    ),\n    (\n        x\n    )\n)\n",
		'the same reference twice is not a loop' );
	};

subtest 'conversions' => sub {
	my @cases = (
		[ 'integer',        Mac::PropertyList::integer->new( 42 ),                          '42' ],
		[ 'negative',       Mac::PropertyList::integer->new( -7 ),                          '"-7"' ],
		[ 'real',           Mac::PropertyList::real->new( '3.14' ),                         '"3.14"' ],
		[ 'whole real',     Mac::PropertyList::real->new( 2 ),                              '2' ],
		[ 'true',           Mac::PropertyList::true->new,                                   '1' ],
		[ 'false',          Mac::PropertyList::false->new,                                  '0' ],
		[ 'date',           Mac::PropertyList::date->new( '2001-01-01T00:00:00Z' ),         '"2001-01-01 00:00:00 +0000"' ],
		[ 'date fraction',  Mac::PropertyList::date->new( '2001-01-01T00:00:00.5Z' ),       '"2001-01-01 00:00:00 +0000"' ],
		[ 'data',           Mac::PropertyList::data->new( "\x00\x0f\xbd\xff\x01\x02" ),     '<000fbdff 0102>' ],
		[ 'empty data',     Mac::PropertyList::data->new( '' ),                             '<>' ],
		[ 'bare string',    Mac::PropertyList::string->new( 'plain_1' ),                    'plain_1' ],
		[ 'empty string',   Mac::PropertyList::string->new( '' ),                           '""' ],
		[ 'space',          Mac::PropertyList::string->new( 'a b' ),                        '"a b"' ],
		[ 'newline, tab',   Mac::PropertyList::string->new( "x\ny\tz" ),                    '"x\ny\tz"' ],
		[ 'quote',          Mac::PropertyList::string->new( 'say "hi"' ),                   '"say \"hi\""' ],
		[ 'backslash',      Mac::PropertyList::string->new( 'a\b' ),                        '"a\\\\b"' ],
		[ 'non-ASCII',      Mac::PropertyList::string->new( "caf\x{e9}" ),                  '"caf\U00e9"' ],
		[ 'astral',         Mac::PropertyList::string->new( "\x{1F600}" ),                  '"\Ud83d\Ude00"' ],
		[ 'NUL',            Mac::PropertyList::string->new( "\x00" ),                       '"\U0000"' ],
		[ 'ustring',        Mac::PropertyList::ustring->new( "\x{263A}" ),                  '"\U263a"' ],
		[ 'plain scalar',   'two words',                                                    '"two words"' ],
		);

	foreach my $case ( @cases ) {
		my( $label, $value, $expected ) = @$case;
		is( as_string( $value ), "$expected\n", $label );
		}

	my $string = as_string( Mac::PropertyList::string->new( "caf\x{e9} \x{1F600} \x00" ) );
	is( Mac::PropertyList::ReadASCII->new( \ $string )->plist->value,
		"caf\x{e9} \x{1F600} \x00", 'escapes read back as the same characters' );
	};

subtest 'refusals' => sub {
	my $loop = [];
	push @$loop, $loop;

	my @cases = (
		[ 'uid',          Mac::PropertyList::uid->new( '03' ),             qr/can't write a uid at the top level/ ],
		[ 'undef',        undef,                                           qr/can't write an undefined value at the top level/ ],
		[ 'scalar ref',   \ 'x',                                           qr/can't write a SCALAR at the top level/ ],
		[ 'code ref',     sub { 1 },                                       qr/can't write a CODE at the top level/ ],
		[ 'other object', bless( {}, 'Some::Class' ),                      qr/can't write a Some::Class at the top level/ ],
		[ 'bad date',     Mac::PropertyList::date->new( 'yesterday' ),     qr/can't write a date that isn't ISO 8601 \(yesterday\)/ ],
		[ 'wide data',    Mac::PropertyList::data->new( "\x{100}" ),       qr/can't write data with characters above 0xFF/ ],
		[ 'loop',         $loop,                                           qr/can't write a structure that contains itself at \[0\]/ ],
		[ 'nested uid',
			Mac::PropertyList::dict->new( { foo => Mac::PropertyList::array->new( [
				map( { Mac::PropertyList::string->new( $_ ) } qw(a b c) ),
				Mac::PropertyList::uid->new( '01' ),
				] ) } ),
			qr/can't write a uid at \{foo\}\[3\]/ ],
		[ 'undef in hash', { a => { b => undef } },                        qr/can't write an undefined value at \{a\}\{b\}/ ],
		);

	foreach my $case ( @cases ) {
		my( $label, $value, $pattern ) = @$case;

		my @warnings;
		local $SIG{__WARN__} = sub { push @warnings, @_ };
		my @result = as_string( $value );

		is( scalar @result, 0, "$label: returns nothing" );
		is( scalar @warnings, 1, "$label: warns once" );
		like( $warnings[0] // '', qr/\AWriteASCII $pattern/, "$label: says why and where" );
		}
	};

done_testing();

# Turn the objects into plain data that keeps the type of every value.
sub typed {
	my $item = shift;
	my $type = $item->type;
	return [ $type, { map { $_ => typed( $item->{$_} ) } keys %$item } ]
		if $type eq 'dict';
	return [ $type, [ map { typed( $_ ) } @$item ] ] if $type eq 'array';
	return [ $type, $item->value ];
	}
