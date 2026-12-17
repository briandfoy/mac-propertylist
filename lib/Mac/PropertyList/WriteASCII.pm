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
string needs no encoding.

The format has only strings, data, arrays and dictionaries. Other
types are converted to strings in the form Apple prints them in its
own old-style output, such as C<NSDictionary>'s description:

=over 4

=item * integers are written as their digits

=item * reals are written as their stored text

=item * true and false are written as C<1> and C<0>

=item * dates are written as C<"2001-01-01 00:00:00 +0000">, and any
fraction of a second is dropped

=back

Reading the result back gives strings for all of these.

The format has no way to write a UID or an undefined value. If the
structure contains one, or anything else that isn't a property list
value, C<as_string> warns, says where it found it, and returns
nothing. It never returns part of a property list.

Besides the C<Mac::PropertyList> objects, C<as_string> accepts
unblessed array and hash references, which it writes as arrays and
dictionaries, and plain Perl scalars, which it writes as strings.

The layout follows C<NSDictionary>'s description: four spaces of
indentation per level and dictionary keys in sorted order.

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
		carp "WriteASCII $error";
		return;
		}

	return "$string\n";
	}

# Every refusal dies with this, and as_string turns it into a warning.
sub _refuse {
	my( $what, $path ) = @_;
	my $where = length $path ? $path : 'the top level';
	die "can't write $what at $where\n";
	}

sub _write {
	my( $value, $depth, $path, $seen ) = @_;

	_refuse( 'an undefined value', $path ) unless defined $value;

	my $type = ref $value;
	return _string( $value ) if $type eq '';

	my $address = refaddr $value;
	_refuse( 'a structure that contains itself', $path )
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

	_refuse( "a $type", $path );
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
		or _refuse( 'data with characters above 0xFF', $path );

	my @groups = unpack '(H8)*', $bytes;

	return '<' . join( ' ', @groups ) . '>';
	}

# Turn our ISO 8601 text into the form Apple prints, dropping any
# fraction of a second.
sub _date {
	my( $text, $path ) = @_;

	my @parts = $text =~ m/
		\A (\d{4}) - (\d\d) - (\d\d) T (\d\d) : (\d\d) : (\d\d) (?: \.\d+ )? Z \z
		/x or _refuse( "a date that isn't ISO 8601 ($text)", $path );

	return _string( sprintf '%s-%s-%s %s:%s:%s +0000', @parts );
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
sub _as_ascii { Mac::PropertyList::WriteASCII::_string( $_[0]->value ) }

package Mac::PropertyList::real;
sub _as_ascii { Mac::PropertyList::WriteASCII::_string( $_[0]->value ) }

package Mac::PropertyList::true;
sub _as_ascii { '1' }

package Mac::PropertyList::false;
sub _as_ascii { '0' }

package Mac::PropertyList::data;
sub _as_ascii { Mac::PropertyList::WriteASCII::_data( $_[0]->value, $_[2] ) }

package Mac::PropertyList::date;
sub _as_ascii { Mac::PropertyList::WriteASCII::_date( $_[0]->value, $_[2] ) }

package Mac::PropertyList::uid;
sub _as_ascii { Mac::PropertyList::WriteASCII::_refuse( 'a uid', $_[2] ) }

=head1 SOURCE AVAILABILITY

This project is in Github:

	https://github.com/briandfoy/mac-propertylist.git

=head1 AUTHOR

brian d foy, C<< <briandfoy@pobox.com> >>

=head1 COPYRIGHT AND LICENSE

Copyright © 2026, brian d foy <briandfoy@pobox.com>. All rights reserved.

This program is free software; you can redistribute it and/or modify
it under the terms of the Artistic License 2.0.

=cut

1;
