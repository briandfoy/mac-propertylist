use v5.10;

package Mac::PropertyList::ReadASCII;
use strict;
use warnings;
no warnings qw(utf8); # surrogates from \U escapes, joined later

use Carp;
use Encode qw(decode);
use Mac::PropertyList;

our $VERSION = '1.608';

# Make errors give the line that called parse_plist.
our @CARP_NOT = qw(Mac::PropertyList);

=encoding utf8

=head1 NAME

Mac::PropertyList::ReadASCII - read old-style ASCII property lists

=head1 SYNOPSIS

	# use directly
	use Mac::PropertyList::ReadASCII;

	my $parser = Mac::PropertyList::ReadASCII->new( $file );

	my $plist = $parser->plist;

	# use indirectly, automatically selects right reader
	use Mac::PropertyList qw(parse_plist_file);

	my $plist = parse_plist_file( $file );

=head1 DESCRIPTION

This module reads the old-style ASCII property list format from
NeXTSTEP and OpenStep, which macOS can still read but not write:

	{
		Name    = "Mac::PropertyList";
		Formats = ( XML, binary, ASCII );
		Magic   = <62706c69 7374>;
	}

The format has only strings, data, arrays, and dictionaries. Every
scalar becomes a C<Mac::PropertyList::string>, even one that looks
like a number. Data in angle brackets becomes a
C<Mac::PropertyList::data>.

This reader follows what Apple's CoreFoundation parser accepts:

=over 4

=item * strings in double or single quotes, which may span lines

=item * the escapes C<\a>, C<\b>, C<\f>, C<\n>, C<\r>, C<\t>, and
C<\v>; up to three octal digits, such as C<\101>, read through the
NeXTSTEP character set; and C<\U> with up to four hex digits, such as
C<\U00e9>, where a surrogate pair becomes one character. A backslash
before any other character gives that character.

=item * unquoted strings of C<A-Z a-z 0-9 _ $ / : . ->

=item * hex data in angle brackets, with whitespace between byte pairs

=item * arrays in parentheses, with an optional trailing comma

=item * dictionaries in braces, with a C<;> after each pair, where
C<key;> means C<key = key;>

=item * C<//> and C</* */> comments

=item * a single string or data value at the top level, and C<.strings>
files, which are dictionary pairs without the braces

=item * UTF-8, or UTF-16 with a byte-order mark

=back

Unlike Apple's parser, it rejects an unterminated quoted string just
before a closing C<}>, and junk after the pairs of a C<.strings> file.
It does not read the GNUstep extensions such as C<< <*I42> >>.

It croaks if a value is inside more than 512 arrays and dictionaries. That
maximum depth is hard-coded, and mirrors Apple's B<plutil>.

C<parse_plist> in L<Mac::PropertyList> only sends text here if it
starts with a dictionary, array, quoted string, or data. Use this
module directly to read a C<.strings> file or a bare unquoted string.

=head2 Character sets

Despite its name, the format isn't limited to ASCII. There are three ways
to write other characters, and all of them need a quoted string:

	direct  = "café";       // the character itself, in UTF-8 or UTF-16
	unicode = "caf\U00e9";  // its Unicode number, in hex
	octal   = "caf\335";    // its NeXTSTEP number, in octal

An unquoted string can't have them, so C<< direct = café; >> is an error.

Octal escapes use the NeXTSTEP character set, which Apple's B<plutil> uses
too. It is the same as ASCII up to C<\177>. Above that, most of its numbers
are different from the ones in Latin-1, so an escape meant as Latin-1 gives
the wrong character:

	Character  NeXTSTEP  Latin-1
	é          \335      \351
	Ø          \351      \330
	Î          \216      \316

The L<Encode> module has the whole set, as C<nextstep>.

A quoted string can have a null character (U+0000), as itself, as
C<\U0000>, or as C<\0>. It stays in the string, and it doesn't end it. This
isn't the C<null> value from JSON, which this format doesn't have. All of
the writers keep the character, but XML doesn't allow it, so the XML isn't
valid even though this module and Apple's B<plutil> read it.

The octal escapes C<\376> and C<\377> have no character in the NeXTSTEP set.
Apple's B<plutil> turns them into null characters, but this reader turns
them into U+FFFD, the Unicode replacement character.

A character is the same in Perl however the file wrote it, so nothing
remembers which way that was. L<Mac::PropertyList::WriteASCII> writes only
C<\U> escapes, so C<"\351"> becomes C<"\U00d8">.

=head2 Methods

=over 4

=item new( FILENAME | SCALAR_REF | FILEHANDLE )

Reads the data source and parses it, and croaks if it is not a valid
old-style plist.

=cut

sub new {
	my( $class, $source ) = @_;

	my $text = do {
		if( ref $source eq ref \ '' ) { $$source }
		elsif( ref $source ) { local $/; <$source> }
		else {
			open my $fh, '<:raw', $source
				or croak "Could not open [$source]: $!";
			local $/; <$fh>;
			}
		};

	my $self = bless { text => _decode_text( $text ) }, $class;
	$self->{plist} = $self->_parse;
	$self;
	}

=item plist

Returns the C<Mac::PropertyList> data structure.

=back

=cut

sub plist { $_[0]->{plist} }

my %Escapes = (
	a => "\x07", b => "\x08", f => "\x0C", n => "\n",
	r => "\r",   t => "\t",   v => "\x0B",
	);

my $Space        = qr/[\x09-\x0D\x20\x{2028}\x{2029}]/;
my $DataSpace    = qr/[\x09\x0A\x0D\x20\x{2028}\x{2029}]/;
my $UnquotedChar = qr/[A-Za-z0-9_\$\/:.-]/;

# This mirrors plutil, which refuses a value inside more arrays and
# dictionaries than this.
my $MaxDepth = 512;

sub _decode_text {
	my $text = shift;

	croak "The ASCII plist is empty" unless defined $text && length $text;

	return decode( 'UTF-16BE', substr $text, 2 ) if $text =~ /\A\xFE\xFF/;
	return decode( 'UTF-16LE', substr $text, 2 ) if $text =~ /\A\xFF\xFE/;
	return $text if $text =~ /[^\x00-\xFF]/;

	$text =~ s/\A\xEF\xBB\xBF//;
	my $decoded = eval {
		decode( 'UTF-8', $text, Encode::FB_CROAK | Encode::LEAVE_SRC )
		};
	croak "The ASCII plist is not UTF-8 and has no byte-order mark"
		unless defined $decoded;
	$decoded;
	}

sub _parse {
	my $self = shift;
	my $t    = \ $self->{text};

	pos( $$t ) = 0;
	$self->_skip_space;
	return Mac::PropertyList::dict->new if pos( $$t ) == length $$t;

	my $value = $self->_read_value;
	$self->_skip_space;
	return $value if pos( $$t ) == length $$t;

	$self->_error( "Unexpected text after the end of the plist" )
		unless $value->type eq 'string';

	# A string followed by more text is a .strings file: dictionary
	# pairs without the braces.
	pos( $$t ) = 0;
	my $dict = $self->_read_value( { pairs => {}, no_braces => 1 } );
	$self->_error( "Expected a dictionary key" )
		unless pos( $$t ) == length $$t;
	return $dict;
	}

sub _skip_space {
	my $self = shift;
	my $t    = \ $self->{text};

	while( 1 ) {
		next if $$t =~ m{ \G $Space+ }gcx;
		next if $$t =~ m{ \G // [^\n\r\x{2028}\x{2029}]* }gcx;
		if( $$t =~ m{ \G /\* }gcx ) {
			$$t =~ m{ \G .*? \*/ }gcxs or pos( $$t ) = length $$t;
			next;
			}
		last;
		}
	}

# Read a value and everything in it. The arrays and dictionaries that are
# still open are on a stack, with the innermost one last, so nested ones
# don't need recursion.
sub _read_value {
	my( $self, @open ) = @_;
	my $t = \ $self->{text};

	my $value;
	while( 1 ) {
		# Put the value in the innermost container. If that closes the
		# container, then it's the value for the next one out.
		while( @open ) {
			$value = $open[-1]{items}
				? $self->_continue_array( $open[-1], $value )
				: $self->_continue_dict( $open[-1], $value );
			last unless defined $value;
			pop @open;
			}
		return $value if defined $value;

		$self->_skip_space;
		$self->_error( "Too many nested arrays or dictionaries (the maximum depth is $MaxDepth)" )
			if @open > $MaxDepth;

		if(    $$t =~ m/\G\{/gc ) { push @open, { pairs => {} } }
		elsif( $$t =~ m/\G\(/gc ) { push @open, { items => [] } }
		elsif( $$t =~ m/\G</gc  ) { $value = $self->_read_data }
		elsif( defined( my $string = $self->_read_string ) ) {
			$value = Mac::PropertyList::string->new( $string );
			}
		else {
			$self->_error( pos( $$t ) == length $$t
				? "Unexpected end of the plist"
				: "Expected a string, data, array, or dictionary" );
			}
		}
	}

sub _read_string {
	my $self = shift;
	my $t    = \ $self->{text};

	return $1 if $$t =~ m/\G($UnquotedChar+)/gc;
	return unless $$t =~ m/\G(["'])/gc;

	my $quote = $1;
	my $start = pos( $$t ) - 1;
	my $string = '';
	while( 1 ) {
		if(    $$t =~ m/\G$quote/gc )         { last }
		elsif( $$t =~ m/\G([^\\$quote]+)/gc ) { $string .= $1 }
		elsif( $$t =~ m/\G\\/gc )             { $string .= $self->_read_escape }
		else {
			pos( $$t ) = $start;
			$self->_error( "Unterminated quoted string" );
			}
		}

	# \U escapes give UTF-16 code units, so join surrogate pairs.
	$string =~ s/([\x{D800}-\x{DBFF}])([\x{DC00}-\x{DFFF}])/
		chr( 0x10000 + ( ord( $1 ) - 0xD800 ) * 0x400 + ord( $2 ) - 0xDC00 )/ge;

	return $string;
	}

sub _read_escape {
	my $self = shift;
	my $t    = \ $self->{text};

	if( $$t =~ m/\G([0-7]{1,3})/gc ) {
		return decode( 'nextstep', chr( oct( $1 ) % 256 ) );
		}
	elsif( $$t =~ m/\GU([0-9A-Fa-f]{0,4})/gc ) {
		return chr hex( length $1 ? $1 : 0 );
		}
	elsif( $$t =~ m/\G(.)/gcs ) {
		return exists $Escapes{$1} ? $Escapes{$1} : $1;
		}

	$self->_error( "Unterminated backslash sequence" );
	}

sub _read_data {
	my $self = shift;
	my $t    = \ $self->{text};

	my $hex = '';
	while( 1 ) {
		$$t =~ m/\G$DataSpace+/gc;
		if(    $$t =~ m/\G>/gc )                  { last }
		elsif( $$t =~ m/\G([0-9A-Fa-f]{2})/gc )   { $hex .= $1 }
		elsif( $$t =~ m/\G[0-9A-Fa-f]/gc )        { $self->_error( "Data has an odd number of hex digits" ) }
		elsif( pos( $$t ) == length $$t )         { $self->_error( "Data has no closing >" ) }
		else                                      { $self->_error( "Data has a character that is not a hex digit" ) }
		}

	return Mac::PropertyList::data->new( pack 'H*', $hex );
	}

# Add the value, if there is one, to an open array. Return the array if it
# ends here, or nothing if another value comes next.
sub _continue_array {
	my( $self, $array, $value ) = @_;
	my $t = \ $self->{text};

	my $more = 1;
	if( defined $value ) {
		push @{ $array->{items} }, $value;
		$self->_skip_space;
		$more = $$t =~ m/\G,/gc;
		}

	$self->_skip_space if $more;
	return Mac::PropertyList::array->new( $array->{items} ) if $$t =~ m/\G\)/gc;
	$self->_error( "Expected , or ) in an array" ) unless $more;
	return;
	}

# Add the value, if there is one, to an open dictionary, and read up to the
# next value. Return the dictionary if it ends here. The pairs end at
# something that cannot start a key.
sub _continue_dict {
	my( $self, $dict, $value ) = @_;
	my $t = \ $self->{text};

	if( defined $value ) {
		$self->_skip_space;
		$$t =~ m/\G;/gc or $self->_error( "Expected ; after a dictionary value" );
		$dict->{pairs}{ $dict->{key} } = $value;
		}

	while( 1 ) {
		$self->_skip_space;
		my $key = $self->_read_string;
		last unless defined $key;

		$self->_skip_space;
		if( $$t =~ m/\G;/gc ) {
			$dict->{pairs}{$key} = Mac::PropertyList::string->new( $key );
			next;
			}
		$$t =~ m/\G=/gc or $self->_error( "Expected = or ; after a dictionary key" );
		$dict->{key} = $key;
		return;
		}

	$dict->{no_braces} or $$t =~ m/\G\}/gc
		or $self->_error( "Expected a dictionary key or }" );
	return Mac::PropertyList::dict->new( $dict->{pairs} );
	}

sub _error {
	my( $self, $message ) = @_;
	my $pos  = pos( $self->{text} ) // 0;
	my $line = 1 + ( () = substr( $self->{text}, 0, $pos ) =~ /\r\n?|\n/g );
	croak "$message at line $line of the ASCII plist";
	}

=head1 SEE ALSO

L<Mac::PropertyList>

Apple's description of the format, in "Old-Style ASCII Property Lists":

	https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/PropertyLists/OldStylePlists/OldStylePLists.html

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
