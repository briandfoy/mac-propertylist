use v5.10;

package Mac::PropertyList::WriteSwift;
use strict;
use warnings;
no warnings qw(recursion utf8); # utf8 so old perls can match surrogates

use B                     ();
use Carp              qw(carp);
use Encode                ();
use Exporter          qw(import);
use File::Spec            ();
use Mac::PropertyList     ();
use Math::BigInt;
use POSIX                 ();
use Scalar::Util      qw(blessed refaddr);

=encoding utf8

=head1 NAME

Mac::PropertyList::WriteSwift - write a property list as Swift source code

=head1 SYNOPSIS

	use Mac::PropertyList qw(parse_plist_file);
	use Mac::PropertyList::WriteSwift qw(as_string);

	my $plist = parse_plist_file( 'colors.plist' );
	my $swift = as_string( $plist, 'colors.plist' );

=head1 DESCRIPTION

This module turns a property list into Swift source code that makes a
variable with the same data:

	/// Generated from colors.plist
	let colors = [
	    "red",
	    "green",
	]

There is no module to read it back.

The result is what Apple's C<plutil -convert swift> writes on macOS
15.7.9, including its odd indentation, its order for dictionary keys, and
its bugs. See L</Bugs from Apple's plutil>. Later versions of Apple's
B<plutil> can write something else.

Dates and data need C<import Foundation>, which Apple's B<plutil> doesn't
write.

There is no way to write a UID or an undefined value. If there is one, or
anything else that isn't a property list value, C<as_string> warns, says
what it is and where it found it, and returns nothing.

Besides the C<Mac::PropertyList> objects, C<as_string> accepts unblessed
array and hash references, which it writes as arrays and dictionaries, and
plain Perl scalars, which it writes as strings.

=head2 Bugs from Apple's plutil

Some of what Apple's B<plutil> writes doesn't compile, or has a different
value than the property list. This module writes the same thing, but it
warns when it finds one of these, and Apple's B<plutil> doesn't:

=over 4

=item * Most backslashes in strings and keys aren't escaped, so C<C:\new>
has a line break in it when Swift reads it. Others, such as the one in
C<\d>, don't compile. The exceptions are in C<\b>, C<\s>, C<\w>, C<\.>,
C<\|>, C<\*>, C<\(>, and C<\)>.

=item * A double quote with a combining character after it isn't escaped.
This doesn't compile.

=item * Line breaks, tabs, and other control characters in strings and keys
are written as they are. They don't compile, except for the null character.

=item * Reals have six digits after the decimal point, so C<0.123456789>
becomes C<0.123457>, and C<0.0000001> becomes C<0.000000>.

=item * Infinity and NaN are written as C<inf>, C<-inf>, and C<nan>, which
don't compile.

=item * Integers larger than 9,223,372,036,854,775,807 don't compile,
because they need a type annotation.

=item * An empty array or dictionary at the top level needs a type
annotation too, and so does one that has only booleans and numbers. They
don't compile without it.

=item * The name of the variable is the name of the file, even if it isn't
a legal name, such as C<my-test>, C<1st>, or C<class>. This checks the ASCII
characters in the name, but not the others.

=back

=head2 Differences from Apple's plutil

Keys that have characters outside of ASCII come after the ones that don't,
in the order of their code points. Apple's B<plutil> puts C<é> next to
C<e>.

If the values at the top level have different types, there's a type
annotation, such as C<[String : Any]>. Apple's B<plutil> sometimes adds one
when they are all strings or all dictionaries, because of how macOS stores
them. This module does the same thing for an array of strings, but not for
the others. The data are the same either way.

=head2 Functions

=over 4

=item as_string( PLIST [, FILENAME ] )

Returns the Swift code for the property list as UTF-8 bytes. If it can't
write all of it, it warns and returns nothing.

The name of the variable is the last part of FILENAME, without its
extension. This doesn't open the file, so it doesn't have to exist. Without
a FILENAME, it uses C<< <stdin> >>, as Apple's B<plutil> does. That isn't a
legal name.

=back

=head1 SEE ALSO

L<Mac::PropertyList>, L<Mac::PropertyList::WriteObjC>

=cut

our $VERSION   = '1.608';
our @EXPORT_OK = qw( as_string );

my $Indent = '    ';

# Mac::PropertyList::WriteObjC uses these too. It sets them for each call.
our $Language;
our @Warnings;

sub as_string {
	my( $value, $filename ) = @_;

	local $Language = 'Swift';
	local @Warnings;
	my $string = eval { _top( $value, $filename ) };

	unless( defined $string ) {
		my $error = $@;
		chomp $error;
		carp $error;
		return;
		}

	carp $_ foreach @Warnings;

	return Encode::encode( 'UTF-8', $string );
	}

# These don't work as names for a variable, although some other keywords do.
my %Reserved = map { $_ => 1 } qw(
	as associatedtype break case catch class continue default defer deinit do
	else enum extension fallthrough false fileprivate for func guard if import
	in init inout internal is let nil operator precedencegroup private public
	repeat rethrows return self static struct subscript super switch throw
	throws true try typealias var where while
	);

sub _top {
	my( $value, $filename ) = @_;

	my $literal = _write( $value, 0, 0, '', {} );

	my( $file, $name ) = _names( $filename );
	_check_name( $name, \%Reserved );

	return "/// Generated from $file\nlet $name" . _annotation( $value ) . " = $literal";
	}

# There's an annotation if the top level has different types. Swift needs
# some that plutil doesn't write.
sub _annotation {
	my( $value ) = @_;

	my $type = _type( $value, '' );
	return '' unless $type eq 'array' or $type eq 'dict';

	my %types = map { _type( $_, '' ) => 1 }
		$type eq 'array' ? @$value : values %$value;
	my $has_booleans = delete $types{true};
	$has_booleans = 1 if delete $types{false};
	my $has_numbers = delete $types{integer};
	$has_numbers = 1 if delete $types{real};

	my $count = keys %types;
	$count++ if $has_booleans or $has_numbers;

	return $type eq 'array' ? ' : [Any]' : ' : [String : Any]' if $count > 1;

	_warning( "needs a type annotation that Apple's plutil doesn't write", "<$type>", '' )
		if $count == 0 or $has_booleans && $has_numbers;

	return ' : [Any]' if $type eq 'array' and $types{string} and _looks_mixed( @$value );

	return '';
	}

# macOS stores a short string in the pointer to it, if it can, and plutil
# thinks that is a different type when it comes after some other string.
# There are fewer characters to choose from when the string is longer.
my $Short = qr<\A(?:[\x00-\x7F]{1,7}|[-\x20./0-9A-PR-Y_a-pr-z]{8,9}|[\x20.0134CIMRSTac-pr-ux]{10,11})\z>;

sub _looks_mixed {
	my $previous = 1;
	foreach my $item ( @_ ) {
		my $short = ( ref $item ? $item->value : $item ) =~ $Short;
		return 1 if $short and ! $previous;
		$previous = $short;
		}
	return 0;
	}

# The indentation isn't what you'd expect, but it's what plutil does. A
# dictionary doesn't use the depth, and an array that is the value for a key
# uses it for its elements, but not for its last line.
sub _write {
	my( $value, $depth, $is_element, $path, $seen ) = @_;

	my $type   = _type( $value, $path );
	my $indent = $is_element ? $Indent x $depth : '';

	if( $type eq 'array' or $type eq 'dict' ) {
		_refuse( 'structures that contain themselves', $path )
			if $seen->{ refaddr $value };
		local $seen->{ refaddr $value } = 1;

		if( $type eq 'array' ) {
			return join "\n", "$indent\[",
				( map {
					_write( $value->[$_], $depth + 1, 1, "$path\[$_]", $seen ) . ','
					} 0 .. $#$value ),
				"$indent]";
			}

		my $level = $is_element || $path eq '' ? 1 : 0;
		return join "\n", ( $is_element ? $Indent : '' ) . '[',
			( map {
				$Indent x ( $level + 1 ) . _string( $_, "key at $path\{$_}", $path ) . ' : '
					. _write( $value->{$_}, $level + 1, 0, "$path\{$_}", $seen ) . ','
				} _sort_keys( keys %$value ) ),
			$Indent x $level . ']';
		}

	return $indent . _scalar( $type, $value, $path );
	}

sub _scalar {
	my( $type, $value, $path ) = @_;

	return $type if $type eq 'true' or $type eq 'false';

	$value = $value->value if ref $value;

	return _string( $value, 'string at ' . _where( $path ), $path ) if $type eq 'string';
	return _real( $value, $path )                                   if $type eq 'real';

	if( $type eq 'integer' ) {
		my $integer = _integer( $value, $path );
		_warning( 'is too large for Swift without a type annotation', '<integer>', $path )
			if $integer->bcmp( Math::BigInt->new( '9223372036854775807' ) ) > 0;
		return $integer->bstr;
		}
	elsif( $type eq 'data' ) {
		utf8::downgrade( $value, 1 )
			or _refuse( '<data> items with characters above 0xFF', $path );
		return 'Data(bytes: [' . join( '', map { sprintf '0x%X,', $_ } unpack 'C*', $value ) . '])';
		}

	return 'Date(timeIntervalSinceReferenceDate: ' . sprintf( '%f', _seconds( $value, $path ) ) . ')';
	}

# The seconds since the start of 2001. Time::Local gets the early years
# wrong, and CoreFoundation allows days and times that are out of range.
sub _seconds {
	my( $date, $path ) = @_;

	my( $year, $month, $day, $hour, $minute, $second ) = $date =~
		m/\A(-?[0-9]+)-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2}(?:\.[0-9]+)?)Z\z/
		or _refuse( "<date> items that aren't dates, such as $date,", $path );

	$month = 1 if $month < 1 or $month > 13; # that's what CoreFoundation does

	# Start the year in March, so that a leap day is at the end
	$year-- if $month < 3;
	$month = $month < 3 ? $month + 9 : $month - 3;

	my $days = 365 * $year + POSIX::floor( $year / 4 ) - POSIX::floor( $year / 100 )
		+ POSIX::floor( $year / 400 ) + int( ( 153 * $month + 2 ) / 5 ) + $day - 1;

	return ( $days - 730_791 ) * 86_400 + $hour * 3_600 + $minute * 60 + $second;
	}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Mac::PropertyList::WriteObjC uses everything from here on

# Every refusal dies with this, and as_string turns it into a warning.
sub _refuse {
	my( $what, $path ) = @_;
	die "$what cannot be represented in $Language (found at @{[ _where( $path ) ]})\n";
	}

sub _where { length $_[0] ? $_[0] : 'the top level' }

# These are for the bugs in plutil. They don't stop anything.
sub _warning {
	my( $problem, $what, $path ) = @_;
	push @Warnings, "The $Language code $problem (from the $what at @{[ _where( $path ) ]})";
	}

my %Types = map { $_ => 1 } qw( array dict string integer real true false data date );

sub _type {
	my( $value, $path ) = @_;

	_refuse( 'undefined (null) values', $path ) unless defined $value;

	my $ref = ref $value;
	return 'string' if $ref eq '';
	return 'array'  if $ref eq 'ARRAY';
	return 'dict'   if $ref eq 'HASH';

	if( blessed $value and $value->isa( 'Mac::PropertyList::Item' ) ) {
		my $type = $value->type;
		$type = 'string' if $type eq 'ustring';
		return $type if $Types{$type};
		_refuse( 'UID items', $path ) if $type eq 'uid';
		}

	_refuse( "$ref items", $path );
	}

# The name of the file, and the same thing without the extension. Something
# with a space or one of the characters that set the direction of text isn't
# an extension.
sub _names {
	my( $filename ) = @_;
	$filename = '<stdin>' unless defined $filename;

	my $file = ( File::Spec->splitpath( $filename ) )[2];
	if( $file !~ /[^\x00-\xFF]/ ) {
		my $decoded = eval { Encode::decode( 'UTF-8', $file, Encode::FB_CROAK | Encode::LEAVE_SRC ) };
		$file = $decoded if defined $decoded;
		}

	( my $name = $file ) =~
		s/\.[^.\x20\x{61C}\x{200E}\x{200F}\x{202A}-\x{202E}\x{2066}-\x{2069}]+\z//;
	$name = $file if $name =~ /\A\.{0,2}\z/;

	return( $file, $name );
	}

sub _check_name {
	my( $name, $reserved ) = @_;

	my $dollar = $Language eq 'Swift' ? '' : '\$';
	return if ! $reserved->{$name}
		and $name =~ /\A[A-Za-z_$dollar\x{80}-\x{10FFFF}][A-Za-z0-9_\$\x{80}-\x{10FFFF}]*\z/;

	$name = '(nothing)' unless length $name;
	push @Warnings, "$Language can't use this as the name of a variable: $name";
	}

# plutil escapes a quote and a few of the sequences that start with a
# backslash, but not any others. It doesn't see one of them if there is a
# combining character after it.
sub _string {
	my( $string, $what, $path ) = @_;

	_refuse( 'strings with half of a surrogate pair', $path )
		if $string =~ /[\x{D800}-\x{DFFF}]/;

	( my $escaped = $string ) =~ s/(\\[bsw.|*()]|")(?!\p{M})/\\$1/g;

	# See what a compiler would make of it
	( my $read = $escaped ) =~ s/\\([\\"])/$1/g;
	( my $rest = $escaped ) =~ s/\\[\\"]//g;
	push @Warnings, "The $Language code has a backslash or quote that isn't escaped (from the $what)"
		if $read ne $string or $rest =~ /[\\"]/;

	my( $bad, $name ) = $Language eq 'Swift'
		? ( qr/[\x01-\x1F\x7F]/, 'control character' )
		: ( qr/[\r\n]/, 'line break' );
	push @Warnings, "The $Language code has a $name that isn't escaped (from the $what)"
		if $string =~ $bad;

	return qq("$escaped");
	}

# XML allows a sign, leading zeros, and hexadecimal.
sub _integer {
	my( $text, $path ) = @_;

	if( $text =~ /\A[+-]?(?:0[xX][0-9A-Fa-f]+|[0-9]+)\z/ ) {
		my $integer = Math::BigInt->new( lc $text ); # old versions need 0x and not 0X
		return $integer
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

	my $double;
	if( B::svref_2object( \$text )->FLAGS & B::SVf_NOK() ) {
		$double = _double( $text );
		}
	elsif( $text =~ /\A[+-]?(?:[0-9]+\.?[0-9]*|\.[0-9]+)(?:[eE][+-]?[0-9]+)?\z/ ) {
		$double = _double( scalar POSIX::strtod( $text ) );
		}
	elsif( $text =~ /\A([+-]?)inf(?:inity)?\z/i ) {
		$double = $1 eq '-' ? -9**9**9 : 9**9**9;
		}
	elsif( $text =~ /\A[+-]?nan\z/i ) {
		$double = 9**9**9 / 9**9**9;
		}
	else {
		_refuse( "<real> items that aren't numbers, such as $text,", $path );
		}

	unless( $double - $double == 0 ) {
		my $name = $double != $double ? 'nan' : $double > 0 ? 'inf' : '-inf';
		push @Warnings, "$Language has no number called $name (from the <real> at @{[ _where( $path ) ]})";
		return $name;
		}

	my $string = sprintf '%f', $double;
	_warning( "loses digits by writing $text as $string", '<real>', $path )
		unless _double( scalar POSIX::strtod( $string ) ) == $double;

	return $string;
	}

sub _double { unpack 'd', pack 'd', $_[0] }

# plutil puts punctuation before numbers before letters, compares runs of
# digits as numbers, and ignores case. If two keys are still the same, the
# first difference in case or leading zeros decides. It ignores control
# characters until there's nothing else left to compare.
my %Weights = do {
	my $n = 0;
	map { $_ => chr ++$n }
		( map { chr } 0x09 .. 0x0D ), split( //, q( _-,;:!?.'"()[]{}@*/\\&#%`^+<=>|~$) ), '0', 'a' .. 'z';
	};

sub _sort_keys {
	my @keys = map {
		my( $key, $order, $ties ) = ( $_, '', '' );

		while( $key =~ /\G(?:([0-9]+)|(.))/gcs ) {
			if( defined $1 ) {
				$order .= $Weights{0} . _digits( $1 );
				$ties  .= chr length $1;
				next;
				}

			my $lower = lc $2;
			next if $lower =~ /[\x00-\x1F\x7F]/ and ! $Weights{$lower};
			$order .= $Weights{$lower} // $lower;
			$ties  .= $lower eq $2 ? 'a' : 'b';
			}

		[ $key, $order, $ties ];
		} @_;

	return map { $_->[0] }
		sort { $a->[1] cmp $b->[1] || $a->[2] cmp $b->[2] || $a->[0] cmp $b->[0] }
		@keys;
	}

# Always 20 digits, so they compare as strings. plutil uses 64-bit numbers
# and doesn't notice if one is too large.
sub _digits {
	my( $digits ) = @_;

	$digits =~ s/\A0+//;
	$digits = Math::BigInt->new( $digits )->bmod( Math::BigInt->new( 2 )->bpow( 64 ) )->bstr
		if length $digits > 19;

	return '0' x ( 20 - length $digits ) . $digits;
	}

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
