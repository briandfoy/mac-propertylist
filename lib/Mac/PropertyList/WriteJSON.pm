use v5.10;

package Mac::PropertyList::WriteJSON;
use strict;
use warnings;
no warnings qw(recursion utf8); # utf8 so old perls can match surrogates

use B                     ();
use Carp              qw(carp);
use Encode            ();
use Exporter          qw(import);
use Mac::PropertyList ();
use Math::BigInt;
use POSIX                 ();
use Scalar::Util      qw(blessed refaddr);

=encoding utf8

=head1 NAME

Mac::PropertyList::WriteJSON - write a JSON property list

=head1 SYNOPSIS

	use Mac::PropertyList::WriteJSON qw(as_string);

	my $data   = Mac::PropertyList::dict->new( { ... => ... } );
	my $string = as_string( $data );

=head1 DESCRIPTION

The C<as_string> function converts a property list structure into the
JSON format, the one that L<Mac::PropertyList::ReadJSON> reads. It takes
a single argument, the top-level array or dictionary to write, and
returns UTF-8 bytes.

The result is what Apple's C<plutil -convert json> writes: it has no
extra whitespace, it escapes C</>, and it writes reals with 17
significant digits, so C<0.1> is C<0.10000000000000001>. There are two
differences:

=over 4

=item * dictionary keys are sorted, where Apple's B<plutil> writes them in
no particular order

=item * a real from a JSON plist also gets 17 digits, where Apple's
B<plutil> keeps more of them if it goes from JSON to JSON

=back

=head2 What converts to JSON

Whether a property list converts to JSON depends on the values in it:

	Type              XML  binary  ASCII  JSON
	----------------  ---  ------  -----  ------------------
	array             yes  yes     yes    array
	dict              yes  yes     yes    object
	string            yes  yes     yes    string
	integer           yes  yes     -      number
	real              yes  yes     -      number
	true, false       yes  yes     -      true, false
	null              -    yes     -      null
	data              yes  yes     yes    refused
	date              yes  yes     -      refused
	uid               yes  yes     -      refused
	NaN, infinity     yes  yes     -      refused

A C<-> means that the format doesn't have that type. So:

=over 4

=item * an ASCII plist converts unless it has data. Its numbers are
already strings, so they are strings in the JSON too.

=item * an XML or binary plist converts unless it has data, a date, a
UID, or a real that is not a finite number

=item * the top level must be an array or a dictionary

=back

Like Apple's B<plutil>, C<as_string> refuses the whole property list if any
part of it doesn't convert. It warns, says where it found the first
problem, and returns nothing. It never returns part of a property list.

It also refuses integers that don't fit in 64 bits, and strings that
have half of a surrogate pair.

Besides the C<Mac::PropertyList> objects, C<as_string> accepts
unblessed array and hash references, which it writes as arrays and
objects, plain Perl scalars, which it writes as strings, and C<undef>,
which it writes as C<null>.

=head2 Functions

=over 4

=item as_string( PLIST )

Returns the property list as UTF-8 bytes in the JSON format. If it can't
write all of it, it warns and returns nothing.

=back

=head1 SEE ALSO

L<Mac::PropertyList>, L<Mac::PropertyList::ReadJSON>

=cut

our $VERSION   = '1.608';
our @EXPORT_OK = qw( as_string );

sub as_string {
	my( $value ) = @_;

	my $string = eval { _top( $value ) };

	unless( defined $string ) {
		my $error = $@;
		chomp $error;
		carp $error;
		return;
		}

	return Encode::encode( 'UTF-8', $string );
	}

# Every refusal dies with this, and as_string turns it into a warning.
sub _refuse {
	my( $what, $path ) = @_;
	my $where = length $path ? $path : 'the top level';
	die "$what cannot be represented in JSON (found at $where)\n";
	}

sub _top {
	my( $value ) = @_;

	my $json = _write( $value, '', {} );
	return $json if $json =~ /\A[\[\{]/;

	my $type = blessed $value ? $value->type : 'string';
	my $what = ! defined $value ? 'an undefined value'
		: ( $type eq 'integer' ? 'an' : 'a' ) . " <$type>";
	die "the top level of a JSON plist must be an array or a dictionary, and not $what\n";
	}

sub _write {
	my( $value, $path, $seen ) = @_;

	return 'null' unless defined $value;

	my $type = ref $value;
	return _string( $value, $path ) if $type eq '';

	my $address = refaddr $value;
	_refuse( 'structures that contain themselves', $path )
		if $seen->{$address};
	local $seen->{$address} = 1;

	if( blessed $value and $value->can( '_as_json' ) ) {
		return $value->_as_json( $path, $seen );
		}
	elsif( $type eq 'ARRAY' ) {
		return _array( $value, $path, $seen );
		}
	elsif( $type eq 'HASH' ) {
		return _dict( $value, $path, $seen );
		}

	_refuse( "$type items", $path );
	}

sub _array {
	my( $array, $path, $seen ) = @_;

	return '[' . join( ',', map {
		_write( $array->[$_], "$path\[$_]", $seen )
		} 0 .. $#$array ) . ']';
	}

sub _dict {
	my( $hash, $path, $seen ) = @_;

	return '{' . join( ',', map {
		_string( $_, $path ) . ':' . _write( $hash->{$_}, "$path\{$_}", $seen )
		} sort keys %$hash ) . '}';
	}

my %Escapes = (
	'"' => '\\"', '\\' => '\\\\', '/' => '\\/',
	"\x08" => '\\b', "\x0C" => '\\f', "\n" => '\\n', "\r" => '\\r', "\t" => '\\t',
	);

sub _string {
	my( $string, $path ) = @_;

	_refuse( 'strings with half of a surrogate pair', $path )
		if $string =~ /[\x{D800}-\x{DFFF}]/;

	$string =~ s{ ( ["\\/\x00-\x1F] ) }{
		$Escapes{$1} // sprintf '\\u%04x', ord $1
		}gex;

	return qq("$string");
	}

# XML allows a sign, leading zeros, and hexadecimal, but JSON doesn't.
sub _integer {
	my( $text, $path ) = @_;

	if( $text =~ /\A[+-]?(?:0[xX][0-9A-Fa-f]+|[0-9]+)\z/ ) {
		my $integer = Math::BigInt->new( lc $text ); # old versions need 0x and not 0X
		return $integer->bstr
			if $integer->bcmp( Math::BigInt->new( '-9223372036854775808' ) ) >= 0
				and $integer->bcmp( Math::BigInt->new( '18446744073709551615' ) ) <= 0;
		}

	_refuse( "<integer> items that aren't 64-bit numbers, such as $text,", $path );
	}

# The value is a number from a binary plist, or text from the others. Perls
# before 5.30 can be wrong in the last digit when they turn text into a
# number, so have the C library do that. Go through a double, since perl
# might use something larger.
sub _real {
	my( $text, $path ) = @_;

	my $is_number = B::svref_2object( \$text )->FLAGS & B::SVf_NOK();

	if( $text =~ /\A[+-]?(?:[0-9]+\.?[0-9]*|\.[0-9]+)(?:[eE][+-]?[0-9]+)?\z/ ) {
		my $number = $is_number ? $text : POSIX::strtod( $text );
		my $double = unpack 'd', pack 'd', $number;
		return $text =~ /\A-/ ? '-0' : '0' if $double == 0;
		return sprintf '%.17g', $double if $double - $double == 0;
		}

	_refuse( "<real> items that aren't finite numbers, such as $text,", $path );
	}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::array;
sub _as_json { Mac::PropertyList::WriteJSON::_array( @_ ) }

package Mac::PropertyList::dict;
sub _as_json { Mac::PropertyList::WriteJSON::_dict( @_ ) }

package Mac::PropertyList::string;
sub _as_json { Mac::PropertyList::WriteJSON::_string( $_[0]->value, $_[1] ) }

package Mac::PropertyList::ustring;
sub _as_json { Mac::PropertyList::WriteJSON::_string( $_[0]->value, $_[1] ) }

package Mac::PropertyList::integer;
sub _as_json { Mac::PropertyList::WriteJSON::_integer( $_[0]->value, $_[1] ) }

package Mac::PropertyList::real;
sub _as_json { Mac::PropertyList::WriteJSON::_real( $_[0]->value, $_[1] ) }

package Mac::PropertyList::true;
sub _as_json { 'true' }

package Mac::PropertyList::false;
sub _as_json { 'false' }

package Mac::PropertyList::data;
sub _as_json { Mac::PropertyList::WriteJSON::_refuse( '<data> items', $_[1] ) }

package Mac::PropertyList::date;
sub _as_json { Mac::PropertyList::WriteJSON::_refuse( '<date> items', $_[1] ) }

package Mac::PropertyList::uid;
sub _as_json { Mac::PropertyList::WriteJSON::_refuse( 'UID items', $_[1] ) }

=head1 SOURCE AVAILABILITY

This project is in GitHub:

	https://github.com/briandfoy/mac-propertylist.git

=head1 AUTHOR

brian d foy, C<< <briandfoy@pobox.com> >>

=head1 COPYRIGHT AND LICENSE

Copyright © 2026-2027, brian d foy <briandfoy@pobox.com>. All rights reserved.

This program is free software; you can redistribute it and/or modify
it under the terms of the Artistic License 2.0.

=cut

1;
