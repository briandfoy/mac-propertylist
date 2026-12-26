use v5.10;

package Mac::PropertyList::ReadJSON;
use strict;
use warnings;
no warnings qw(recursion);

use Carp;
use Encode qw(decode);
use Mac::PropertyList;

our $VERSION = '1.608';

# Make errors give the line that called parse_plist.
our @CARP_NOT = qw(Mac::PropertyList);

=encoding utf8

=head1 NAME

Mac::PropertyList::ReadJSON - read JSON property lists

=head1 SYNOPSIS

	# use directly
	use Mac::PropertyList::ReadJSON;

	my $parser = Mac::PropertyList::ReadJSON->new( $file );

	my $plist = $parser->plist;

	# use indirectly, automatically selects right reader
	use Mac::PropertyList qw(parse_plist_file);

	my $plist = parse_plist_file( $file );

=head1 DESCRIPTION

This module reads the JSON property list format, and accepts and
rejects the same things as Apple's B<plutil>:

=over 4

=item * the top level must be an array or an object

=item * one trailing comma is allowed in an array or object

=item * comments, single quotes, and unquoted keys are not allowed

=item * the last value wins if a key repeats

=item * the text is UTF-8 or UTF-16, with or without a byte-order mark

=item * a value can't be inside more than 512 arrays and objects. That
maximum depth is hard-coded, and mirrors Apple's B<plutil>.

=back

There are two exceptions. Unlike Apple's B<plutil>, it rejects all invalid
UTF-8, where Apple's B<plutil> replaces some of it with U+FFFD, and it keeps
a U+FEFF at the start of a string.

The values become these types:

=over 4

=item * objects become C<Mac::PropertyList::dict>, even one that has
only the key C<CF$UID>

=item * arrays become C<Mac::PropertyList::array>

=item * strings become C<Mac::PropertyList::string>

=item * C<true> and C<false> become C<Mac::PropertyList::true> and
C<Mac::PropertyList::false>

=item * numbers without a fraction or exponent become
C<Mac::PropertyList::integer>, unless they don't fit in 64 bits

=item * other numbers become C<Mac::PropertyList::real>, which keeps the
text from the JSON

=item * C<null> becomes C<undef>, as it does in
L<Mac::PropertyList::ReadBinary>. The XML and ASCII formats have no way
to write it.

=back

=head2 Methods

=over 4

=item new( FILENAME | SCALAR_REF | FILEHANDLE )

Reads the data source and parses it, and croaks if it is not a valid
JSON plist.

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
	'"' => '"', '\\' => '\\', '/' => '/',
	b => "\x08", f => "\x0C", n => "\n", r => "\r", t => "\t",
	);

# This mirrors plutil, which refuses a value inside more arrays and
# dictionaries than this.
my $MaxDepth = 512;

# JSON starts with an ASCII character, so a NUL in the first two bytes
# means UTF-16.
sub _decode_text {
	my $text = shift;

	croak "The JSON plist is empty" unless defined $text && length $text;

	unless( $text =~ /[^\x00-\xFF]/ ) {
		my $encoding =
			$text =~ /\A(?:\xFE\xFF|\x00[^\x00])/ ? 'UTF-16BE' :
			$text =~ /\A(?:\xFF\xFE|[^\x00]\x00)/ ? 'UTF-16LE' :
			                                        'UTF-8';
		$text = eval {
			decode( $encoding, $text, Encode::FB_CROAK | Encode::LEAVE_SRC )
			};
		croak "The JSON plist is not valid $encoding" unless defined $text;
		}

	$text =~ s/\A\x{FEFF}//;
	return $text;
	}

sub _parse {
	my $self = shift;
	my $t    = \ $self->{text};

	pos( $$t ) = 0;
	$self->_skip_space;
	$self->_error( "Expected an array or object at the top level" )
		unless $$t =~ m/\G(?=[\[\{])/gc;

	local $self->{depth} = -1; # the top level isn't inside anything
	my $value = $self->_read_value;
	$self->_skip_space;
	$self->_error( "Unexpected text after the end" )
		unless pos( $$t ) == length $$t;

	return $value;
	}

sub _skip_space { $_[0]->{text} =~ m/\G[ \t\n\r]+/gc }

sub _read_value {
	my $self = shift;
	my $t    = \ $self->{text};

	$self->_skip_space;

	local $self->{depth} = $self->{depth} + 1;
	$self->_error( "Too many nested arrays or dictionaries (the maximum depth is $MaxDepth)" )
		if $self->{depth} > $MaxDepth;

	if(    $$t =~ m/\G\{/gc    ) { return $self->_read_dict }
	elsif( $$t =~ m/\G\[/gc    ) { return $self->_read_array }
	elsif( $$t =~ m/\G"/gc     ) { return Mac::PropertyList::string->new( $self->_read_string ) }
	elsif( $$t =~ m/\Gtrue/gc  ) { return Mac::PropertyList::true->new }
	elsif( $$t =~ m/\Gfalse/gc ) { return Mac::PropertyList::false->new }
	elsif( $$t =~ m/\Gnull/gc  ) { return undef }
	elsif( $$t =~ m/\G ( -? (?:0|[1-9][0-9]*) ) ( (?:\.[0-9]+)? (?:[eE][+-]?[0-9]+)? ) /gcx ) {
		return $self->_number( $1, $2 );
		}

	$self->_error( "Expected a value" );
	}

# An integer that doesn't fit in 64 bits becomes a real. Compare the
# digits as text because perl might not have 64-bit integers.
sub _number {
	my( $self, $integer, $rest ) = @_;

	if( $rest eq '' ) {
		return Mac::PropertyList::integer->new( 0 ) if $integer eq '-0';

		my( $sign, $digits ) = $integer =~ /\A(-?)(.*)\z/;
		my $max = $sign ? '9223372036854775808' : '18446744073709551615';
		return Mac::PropertyList::integer->new( $integer )
			if length $digits < length $max
				or ( length $digits == length $max and $digits le $max );
		}

	# Go through a double, since perl might use something larger.
	my $double = unpack 'd', pack 'd', "$integer$rest";
	$self->_error( "The number $integer$rest is too large" )
		unless $double - $double == 0;

	return Mac::PropertyList::real->new( "$integer$rest" );
	}

# Read the rest of a string after its opening quote.
sub _read_string {
	my $self = shift;
	my $t    = \ $self->{text};

	my $string = '';
	while( 1 ) {
		if(    $$t =~ m/\G"/gc )                    { return $string }
		elsif( $$t =~ m/\G([^"\\\x00-\x1F]+)/gc )   { $string .= $1 }
		elsif( $$t =~ m/\G\\u([0-9A-Fa-f]{4})/gc )  { $string .= $self->_read_unicode( hex $1 ) }
		elsif( $$t =~ m/\G\\(["\\\/bfnrt])/gc )     { $string .= $Escapes{$1} }
		elsif( $$t =~ m/\G(?=\\)/gc )               { $self->_error( "Invalid escape in a string" ) }
		elsif( pos( $$t ) == length $$t )           { $self->_error( "Unterminated string" ) }
		else                                        { $self->_error( "Unescaped control character in a string" ) }
		}
	}

# \u escapes give UTF-16 code units, so a character past U+FFFF takes
# two of them.
sub _read_unicode {
	my( $self, $code ) = @_;

	return chr $code if $code < 0xD800 or $code > 0xDFFF;

	if( $code < 0xDC00 and $self->{text} =~ m/\G\\u([Dd][C-Fc-f][0-9A-Fa-f]{2})/gc ) {
		return chr( 0x10000 + ( $code - 0xD800 ) * 0x400 + hex( $1 ) - 0xDC00 );
		}

	$self->_error( "Unpaired surrogate in a string" );
	}

sub _read_array {
	my $self = shift;
	my $t    = \ $self->{text};

	my @array;
	while( 1 ) {
		$self->_skip_space;
		last if $$t =~ m/\G\]/gc;
		push @array, $self->_read_value;
		$self->_skip_space;
		next if $$t =~ m/\G,/gc;
		last if $$t =~ m/\G\]/gc;
		$self->_error( "Expected , or ] in an array" );
		}

	return Mac::PropertyList::array->new( \@array );
	}

sub _read_dict {
	my $self = shift;
	my $t    = \ $self->{text};

	my %hash;
	while( 1 ) {
		$self->_skip_space;
		last if $$t =~ m/\G\}/gc;
		$$t =~ m/\G"/gc or $self->_error( "Expected a quoted key or } in an object" );
		my $key = $self->_read_string;

		$self->_skip_space;
		$$t =~ m/\G:/gc or $self->_error( "Expected : after an object key" );
		$hash{$key} = $self->_read_value;

		$self->_skip_space;
		next if $$t =~ m/\G,/gc;
		last if $$t =~ m/\G\}/gc;
		$self->_error( "Expected , or } in an object" );
		}

	return Mac::PropertyList::dict->new( \%hash );
	}

sub _error {
	my( $self, $message ) = @_;
	my $pos  = pos( $self->{text} ) // 0;
	my $line = 1 + ( () = substr( $self->{text}, 0, $pos ) =~ /\r\n?|\n/g );
	croak "$message at line $line of the JSON plist";
	}

=head1 SEE ALSO

L<Mac::PropertyList>, L<Mac::PropertyList::WriteJSON>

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
