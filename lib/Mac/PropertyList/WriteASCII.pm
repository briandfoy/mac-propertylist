use v5.10;

package Mac::PropertyList::WriteASCII;
use strict;
use warnings;

use Carp              qw(carp);
use Exporter          qw(import);
use Mac::PropertyList ();
use Scalar::Util      qw(blessed refaddr);

=encoding utf8

=head1 NAME

Mac::PropertyList::WriteASCII - write an old-style ASCII property list

=head1 SYNOPSIS

	use Mac::PropertyList::WriteASCII qw(as_string);

	my $data   = Mac::PropertyList::dict->new( { ... => ... } );
	my $string = as_string( $data );

=head1 DESCRIPTION

The C<as_string> function converts a property list structure into
the old-style ASCII (NeXTSTEP / OpenStep) format, the one that
L<Mac::PropertyList::ReadASCII> reads.

It takes a single argument, the top-level object to write, and returns
a string of 7-bit ASCII characters ending in a newline. Characters
outside of printable ASCII are written as C<\U> escapes, so the
string needs no encoding. It doesn't write octal escapes, because those
use the NeXTSTEP character set. See
L<Mac::PropertyList::ReadASCII/Character sets>.

The format has only strings, data, arrays, and dictionaries. It doesn't
matter which format the property list came from, as long as it has only
those types.

There is no way to write an integer, a real, a boolean, a date, a UID, or
an undefined value. If the structure contains one, or anything else that
isn't a property list value, C<as_string> warns, says what it is and where
it found it, and returns nothing. It never returns part of a property list,
and it never turns a value into some other type. The warning looks like
this:

	<integer> items cannot be represented in ASCII plists (found at
	{dogs}[0]{age}) at script.pl line 7.

If you want one of those values as a string, replace it with a
C<Mac::PropertyList::string> object first.

Besides the C<Mac::PropertyList> objects, C<as_string> accepts
unblessed array and hash references, which it writes as arrays and
dictionaries, and plain Perl scalars, which it writes as strings.

The layout follows C<NSDictionary>'s description: four spaces of
indentation per level and dictionary keys in sorted order.

=head2 Functions

=over 4

=item as_string( PLIST )

Returns the property list as a string in the ASCII format. If it can't
write all of it, it warns and returns nothing.

=back

=head1 SEE ALSO

L<Mac::PropertyList>, L<Mac::PropertyList::ReadASCII>,
L<Mac::PropertyList::WriteBinary>

=cut

our $VERSION   = '1.608';
our @EXPORT_OK = qw( as_string );

my $Indent = '    ';

sub as_string {
	my( $value ) = @_;

	my $string = eval { _write( $value, 0, '', {} ) };

	unless( defined $string ) {
		my $error = $@;
		chomp $error;
		carp $error;
		return;
		}

	return "$string\n";
	}

# Every refusal dies with this, and as_string turns it into a warning.
sub _refuse {
	my( $what, $path ) = @_;
	my $where = length $path ? $path : 'the top level';
	die "$what cannot be represented in ASCII plists (found at $where)\n";
	}

sub _write {
	my( $value, $depth, $path, $seen ) = @_;

	_refuse( 'undefined (null) values', $path ) unless defined $value;

	my $type = ref $value;
	return _string( $value ) if $type eq '';

	my $address = refaddr $value;
	_refuse( 'structures that contain themselves', $path )
		if $seen->{$address};
	local $seen->{$address} = 1;

	if( blessed $value and $value->can( '_as_ascii' ) ) {
		return $value->_as_ascii( $depth, $path, $seen );
		}
	elsif( $type eq 'ARRAY' ) {
		return _array( $value, $depth, $path, $seen );
		}
	elsif( $type eq 'HASH' ) {
		return _dict( $value, $depth, $path, $seen );
		}

	_refuse( "$type items", $path );
	}

sub _array {
	my( $array, $depth, $path, $seen ) = @_;

	return '()' unless @$array;

	my $indent = $Indent x ( $depth + 1 );
	my @elements = map {
		$indent . _write( $array->[$_], $depth + 1, "$path\[$_]", $seen )
		} 0 .. $#$array;

	return join "\n", '(', join( ",\n", @elements ), ( $Indent x $depth ) . ')';
	}

sub _dict {
	my( $hash, $depth, $path, $seen ) = @_;

	return '{}' unless keys %$hash;

	my $indent = $Indent x ( $depth + 1 );
	my @pairs = map {
		$indent . _string( $_ ) . ' = '
			. _write( $hash->{$_}, $depth + 1, "$path\{$_}", $seen ) . ';'
		} sort keys %$hash;

	return join "\n", '{', @pairs, ( $Indent x $depth ) . '}';
	}

# Write a string bare if it's only letters, digits and underscores, as
# Apple does, and otherwise quote it. Inside the quotes, anything that
# isn't printable ASCII becomes a \U escape, so the output is pure
# ASCII.
sub _string {
	my( $string ) = @_;

	return $string if $string =~ /\A[A-Za-z0-9_]+\z/;

	my %named = ( "\\" => "\\\\", '"' => '\\"', "\n" => '\\n', "\t" => '\\t' );

	$string =~ s{ ( [\\"\n\t] ) | ( [^\x20-\x7E] ) }{
		defined $1 ? $named{$1} : _unicode_escape( $2 )
		}gex;

	return qq("$string");
	}

sub _unicode_escape {
	my $code = ord $_[0];

	return sprintf '\\U%04x', $code if $code <= 0xFFFF;

	$code -= 0x10000;
	return sprintf '\\U%04x\\U%04x',
		0xD800 + ( $code >> 10 ), 0xDC00 + ( $code & 0x3FF );
	}

sub _data {
	my( $bytes, $path ) = @_;

	utf8::downgrade( $bytes, 1 )
		or _refuse( '<data> items with characters above 0xFF', $path );

	my @groups = unpack '(H8)*', $bytes;

	return '<' . join( ' ', @groups ) . '>';
	}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::array;
sub _as_ascii { Mac::PropertyList::WriteASCII::_array( $_[0], @_[1..3] ) }

package Mac::PropertyList::dict;
sub _as_ascii { Mac::PropertyList::WriteASCII::_dict( $_[0], @_[1..3] ) }

package Mac::PropertyList::string;
sub _as_ascii { Mac::PropertyList::WriteASCII::_string( $_[0]->value ) }

package Mac::PropertyList::ustring;
sub _as_ascii { Mac::PropertyList::WriteASCII::_string( $_[0]->value ) }

package Mac::PropertyList::integer;
sub _as_ascii { Mac::PropertyList::WriteASCII::_refuse( '<integer> items', $_[2] ) }

package Mac::PropertyList::real;
sub _as_ascii { Mac::PropertyList::WriteASCII::_refuse( '<real> items', $_[2] ) }

package Mac::PropertyList::true;
sub _as_ascii { Mac::PropertyList::WriteASCII::_refuse( '<true> items', $_[2] ) }

package Mac::PropertyList::false;
sub _as_ascii { Mac::PropertyList::WriteASCII::_refuse( '<false> items', $_[2] ) }

package Mac::PropertyList::data;
sub _as_ascii { Mac::PropertyList::WriteASCII::_data( $_[0]->value, $_[2] ) }

package Mac::PropertyList::date;
sub _as_ascii { Mac::PropertyList::WriteASCII::_refuse( '<date> items', $_[2] ) }

package Mac::PropertyList::uid;
sub _as_ascii { Mac::PropertyList::WriteASCII::_refuse( 'UID items', $_[2] ) }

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
