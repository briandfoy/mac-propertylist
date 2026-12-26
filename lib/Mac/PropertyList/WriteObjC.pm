use v5.10;

package Mac::PropertyList::WriteObjC;
use strict;
use warnings;
no warnings qw(recursion);

use Carp                          qw(carp);
use Encode                        ();
use Exporter                      qw(import);
use Mac::PropertyList::WriteSwift ();
use Math::BigInt;
use Scalar::Util                  qw(refaddr);

=encoding utf8

=head1 NAME

Mac::PropertyList::WriteObjC - write a property list as Objective-C source code

=head1 SYNOPSIS

	use Mac::PropertyList qw(parse_plist_file);
	use Mac::PropertyList::WriteObjC qw(as_string);

	my $plist = parse_plist_file( 'colors.plist' );
	my $objc  = as_string( $plist, 'colors.plist' );

=head1 DESCRIPTION

This module turns a property list into Objective-C source code that makes
a variable with the same data:

	/// Generated from colors.plist
	__attribute__((visibility("hidden")))
	NSArray * const colors = @[
	    @"red",
	    @"green",
	];

There is no module to read it back.

The result is what Apple's C<plutil -convert objc -o -> writes on macOS
15.7.9, including its order for dictionary keys and its bugs. See
L</Bugs from Apple's plutil>. Later versions of Apple's B<plutil> can write
something else.

If Apple's B<plutil> writes to a file, it also adds an C<#import> for a
header file, and it can write that header file. This module doesn't do
either.

There is no way to write data, a date, a UID, or an undefined value. If
there is one, or anything else that isn't a property list value,
C<as_string> warns, says what it is and where it found it, and returns
nothing.

Besides the C<Mac::PropertyList> objects, C<as_string> accepts unblessed
array and hash references, which it writes as arrays and dictionaries, and
plain Perl scalars, which it writes as strings.

=head2 Bugs from Apple's plutil

Some of what Apple's B<plutil> writes doesn't compile, or has a different
value than the property list. This module writes the same thing, but it
warns when it finds one of these, and Apple's B<plutil> doesn't:

=over 4

=item * Most backslashes in strings and keys aren't escaped, so C<C:\new>
has a line break in it when the compiler reads it. The exceptions are in
C<\b>, C<\s>, C<\w>, C<\.>, C<\|>, C<\*>, C<\(>, and C<\)>.

=item * A double quote with a combining character after it isn't escaped.
This doesn't compile.

=item * Line breaks in strings and keys are written as they are. They don't
compile.

=item * Reals have six digits after the decimal point, so C<0.123456789>
becomes C<0.123457>, and C<0.0000001> becomes C<0.000000>.

=item * Infinity and NaN are written as C<@inf>, C<@-inf>, and C<@nan>,
which don't compile.

=item * The smallest integer, -9,223,372,036,854,775,808, becomes a
positive number.

=item * The name of the variable is the name of the file, even if it isn't
a legal name, such as C<a.b>, C<1st>, or C<int>. Apple's B<plutil> changes
spaces and hyphens to underscores, and removes symbols from the ends, but
that isn't enough. This checks the ASCII characters in the name, the words
from the C language, and a few other names, but not everything in the header
files.

=back

=head2 Differences from Apple's plutil

Keys that have characters outside of ASCII come after the ones that don't,
in the order of their code points. Apple's B<plutil> puts C<é> next to
C<e>.

=head2 Functions

=over 4

=item as_string( PLIST [, FILENAME ] )

Returns the Objective-C code for the property list as UTF-8 bytes. If it
can't write all of it, it warns and returns nothing.

The name of the variable comes from the last part of FILENAME, without its
extension. This doesn't open the file, so it doesn't have to exist. Without
a FILENAME, the name is C<stdin>, as it is in Apple's B<plutil>. You can't
use that as a name, because the C library does.

=back

=head1 SEE ALSO

L<Mac::PropertyList>, L<Mac::PropertyList::WriteSwift>

=cut

our $VERSION   = '1.608';
our @EXPORT_OK = qw( as_string );

my $Indent = '    ';

# The two formats have a lot in common, and the bugs are the same
BEGIN {
	no strict 'refs';
	*$_ = \&{"Mac::PropertyList::WriteSwift::$_"}
		foreach qw( _check_name _integer _names _real _refuse _sort_keys _string _type _warning _where );
	}

sub as_string {
	my( $value, $filename ) = @_;

	local $Mac::PropertyList::WriteSwift::Language = 'Objective-C';
	local @Mac::PropertyList::WriteSwift::Warnings;
	my $string = eval { _top( $value, $filename ) };

	unless( defined $string ) {
		my $error = $@;
		chomp $error;
		carp $error;
		return;
		}

	carp $_ foreach @Mac::PropertyList::WriteSwift::Warnings;

	return Encode::encode( 'UTF-8', $string );
	}

# C keywords, and names that the headers already use
my %Reserved = map { $_ => 1 } qw(
	_Atomic _Bool _Complex _Generic _Imaginary asm auto break case char const
	continue default do double else enum extern float for goto if inline int
	long register restrict return short signed sizeof static stdin struct
	switch typedef typeof union unsigned void volatile while
	BOOL EOF IMP NO NSArray NSDictionary NSNumber NSString NULL SEL YES errno
	false id nil true
	);

my %Classes = (
	array  => 'NSArray',
	dict   => 'NSDictionary',
	string => 'NSString',
	);

# These are the ones that Unicode calls symbols, controls, and formats, but
# plutil doesn't see the ones above U+FFFF
my $Symbol = qr/(?![\x{10000}-\x{10FFFF}])[\p{S}\p{Cc}\p{Cf}]/;

sub _top {
	my( $value, $filename ) = @_;

	my $literal = _write( $value, 0, '', {} );
	my $class   = $Classes{ _type( $value, '' ) } // 'NSNumber';

	my( $file, $name ) = _names( $filename );
	$name =~ tr/ -/__/;
	$name =~ s/\A$Symbol+//;
	$name =~ s/$Symbol+\z//;
	_check_name( $name, \%Reserved );

	return qq(/// Generated from $file\n__attribute__((visibility("hidden")))\n$class * const $name = $literal;\n);
	}

sub _write {
	my( $value, $depth, $path, $seen ) = @_;

	my $type = _type( $value, $path );

	if( $type eq 'array' or $type eq 'dict' ) {
		_refuse( 'structures that contain themselves', $path )
			if $seen->{ refaddr $value };
		local $seen->{ refaddr $value } = 1;

		my $indent = $Indent x ( $depth + 1 );

		if( $type eq 'array' ) {
			return join "\n", '@[',
				( map {
					$indent . _write( $value->[$_], $depth + 1, "$path\[$_]", $seen ) . ','
					} 0 .. $#$value ),
				$Indent x $depth . ']';
			}

		return join "\n", '@{',
			( map {
				"$indent\@" . _string( $_, "key at $path\{$_}", $path ) . ' : '
					. _write( $value->{$_}, $depth + 1, "$path\{$_}", $seen ) . ','
				} _sort_keys( keys %$value ) ),
			$Indent x $depth . '}';
		}

	return '@YES' if $type eq 'true';
	return '@NO'  if $type eq 'false';
	_refuse( "<$type> items", $path ) if $type eq 'data' or $type eq 'date';

	$value = $value->value if ref $value;

	return '@' . _string( $value, 'string at ' . _where( $path ), $path ) if $type eq 'string';
	return '@' . _real( $value, $path )                                   if $type eq 'real';

	my $integer = _integer( $value, $path );
	_warning( 'makes the smallest integer positive', '<integer>', $path )
		if $integer->bcmp( Math::BigInt->new( '-9223372036854775808' ) ) == 0;
	return '@' . $integer->bstr;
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
