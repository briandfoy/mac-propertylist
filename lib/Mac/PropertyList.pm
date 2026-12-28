use v5.10;

package Mac::PropertyList;
use strict;

use warnings;
no warnings;

use vars qw($ERROR);
use Carp qw(croak carp);
use Data::Dumper;
use Encode ();
use HTML::Entities;
use XML::Entities;

use Exporter qw(import);

our @EXPORT_OK = qw(
	parse_plist
	parse_plist_fh
	parse_plist_file
	plist_as_string
	create_from_hash
	create_from_array
	create_from_string
	);

our %EXPORT_TAGS = (
	'all' => \@EXPORT_OK,
	);

our $VERSION = '2.001';

=encoding utf8

=head1 NAME

Mac::PropertyList - work with Mac plists at a low level

=head1 SYNOPSIS

	use Mac::PropertyList qw(:all);

	my $data  = parse_plist( $text );
	my $perl  = $data->as_perl;

		# == OR ==
	my $data  = parse_plist_file( $filename );

		# == OR ==
	open my( $fh ), $filename or die "...";
	my $data  = parse_plist_fh( $fh );


	my $text  = plist_as_string( $data );

	my $plist = create_from_hash(  \%hash  );
	my $plist = create_from_array( \@array );

	my $plist = Mac::PropertyList::dict->new( {
		name => Mac::PropertyList::string->new( 'Snoopy' ),
		} );

	my $perl  = $plist->as_perl;

=head1 DESCRIPTION

This module is a low-level interface to the Mac OS X Property List
(plist) format. It reads and writes the XML, binary, old-style ASCII, and
JSON formats. You probably shouldn't use this in applications–build
interfaces on top of this so you don't have to put all the heinous
multi-level object stuff where people have to look at it.

You can parse a plist file and get back a data structure. You can take
that data structure and get back the plist in any of the formats that can
hold what's in it (see L</Converting between formats>). If you want to
change the structure in between that's your business. :)

You don't need to be on Mac OS X to use this. It simply parses and
manipulates the formats that Mac OS X uses.

=head2 The Property List format

The MacOS X Property List format is simple XML. You can read the DTD
to get the details.

	http://www.apple.com/DTDs/PropertyList-1.0.dtd

One big problem exists—its dict type uses a flat structure to list
keys and values so that values are only associated with their keys by
their position in the file rather than by the structure of the DTD.
This problem is the major design hindrance in this module. A smart
XML format would have made things much easier.

=head2 The Mac::PropertyList classes

A plist can have one or more of any of the plist objects, and we have
to remember the type of thing so we can go back to the XML format.
Perl treats numbers and strings the same, but the plist format
doesn't.

Therefore, everything C<Mac::PropertyList> creates is an object of some
sort. Container objects like C<Mac::PropertyList::array> and
C<Mac::PropertyList::dict> hold other objects.

There are several types of objects:

	Mac::PropertyList::string
	Mac::PropertyList::ustring
	Mac::PropertyList::data
	Mac::PropertyList::real
	Mac::PropertyList::integer
	Mac::PropertyList::uid
	Mac::PropertyList::date
	Mac::PropertyList::array
	Mac::PropertyList::dict
	Mac::PropertyList::true
	Mac::PropertyList::false

Note that the Xcode property list editor abstracts the C<true> and
C<false> objects as just C<Boolean>. They are separate tags in the
plist format though.

A C<ustring> is a string from a binary plist that isn't all ASCII. The
other formats don't have a separate type for that.

=over 4

=item new( VALUE )

Create the object.

=item value

Access the value of the object. At the moment you cannot change the
value

=item type

Access the type of the object (string, data, etc)

=item write

Create a string version of the object, recursively if necessary.

=item as_perl

Turn the plist data structure, which is decorated with extra
information, into a lean Perl data structure without the value type
information or blessed objects. Booleans become the strings C<true> and
C<false>, which are both true in Perl, and a C<null> is C<undef>.

=item as_basic_data

Like C<as_perl>, but the booleans inside an array or a dictionary are still
objects. You can't call this on a boolean itself.

=back

Arrays and dictionaries also have these methods:

=over 4

=item count

The number of elements in an array, or keys in a dictionary.

=item values

The values of the elements, without their types. This flattens any
arrays and dictionaries that are directly inside this one.

=back

Dictionaries also have these methods:

=over 4

=item value( KEY )

The value for KEY, or nothing if there is no such key.

=item keys

The keys, in no particular order.

=item exists( KEY )

True if there is a KEY.

=item delete( KEY )

Remove KEY, and return its object.

=back

Arrays also have these methods. There are C<push>, C<unshift>, and
C<splice> methods too, but they don't do anything.

=over 4

=item shift

=item pop

Remove the first or last element, and return its object.

=back

UIDs also have this method:

=over 4

=item integer( [ NUMBER ] )

The UID as a number. The C<value> is hexadecimal digits. With a NUMBER,
change the UID, or make a new one if you call this on the class.

=back

=head2 Converting between formats

To convert a property list, read it and then write it in the other
format. The parsing functions work out the format they are reading:

	use Mac::PropertyList qw(parse_plist_file plist_as_string);

	my $plist  = parse_plist_file( $filename );

	my $xml    = plist_as_string( $plist );
	my $binary = plist_as_string( $plist, 'binary' );
	my $ascii  = plist_as_string( $plist, 'ascii' );
	my $json   = plist_as_string( $plist, 'json' );

What matters is the types in the property list, and not the format that it
came from. Each format can hold these types:

	Type           XML    Binary    ASCII    JSON
	-----------    ---    ------    -----    ------
	string         yes    yes       yes      yes
	data           yes    yes       yes      no
	array          yes    yes       yes      yes
	dict           yes    yes       yes      yes
	integer        yes    128-bit   no       64-bit
	real           yes    yes       no       finite
	true, false    yes    yes       no       yes
	date           yes    yes       no       no
	uid            yes    yes       no       no

So, an ASCII property list always converts to XML or binary, and XML and
binary convert to each other, as long as any integers going to binary fit
in 128 signed bits. XML and binary convert to ASCII only if they have
nothing but strings, data, arrays, and dictionaries.

Any of them converts to JSON if it has no data, dates, or UIDs, and the
top level is an array or a dictionary. JSON converts to XML or binary, but
XML has no way to write a C<null>.

The old-style ASCII format has no numbers, so C<76> in an ASCII property
list is a string. It is still a string after you convert it.

The writers don't turn one type into another to make it fit. If there is
something they can't write, they tell you what it is and where it is in the
property list. L<Mac::PropertyList::WriteASCII> and
L<Mac::PropertyList::WriteJSON> warn and return nothing, and
L<Mac::PropertyList::WriteBinary> dies.

=cut

my $Debug = $ENV{PLIST_DEBUG} || 0;

my %Readers = (
	"dict"    => \&read_dict,
	"string"  => \&read_string,
	"date"    => \&read_date,
	"real"    => \&read_real,
	"integer" => \&read_integer,
	"array"   => \&read_array,
	"data"    => \&read_data,
	"true"    => \&read_true,
	"false"   => \&read_false,
	);

my $Options = {ignore => ['<true/>', '<false/>']};

=head1 FUNCTIONS

These functions are available for individual or group import. Nothing
will be imported unless you ask for it.

	use Mac::PropertyList qw( parse_plist );

	use Mac::PropertyList qw( :all );

=head2 Things that parse

=over 4

=item parse_plist( TEXT )

Parse the plist in TEXT and return the C<Mac::PropertyList> object. It
works out from the text whether the plist is XML, binary, old-style
ASCII, or JSON, and croaks if it isn't valid.

An XML plist is decoded first, from the encoding in its declaration or
from UTF-8, so its strings are Perl character strings. TEXT that already
has characters past U+00FF, or that isn't valid UTF-8, is used as it is.

This accepts and refuses the same XML as Apple's B<plutil>, except that
it also accepts the named HTML entities, such as C<&eacute;>, and turns
them into their characters. They are still characters, and not entities,
if you write the property list again. The XML
declaration, the DOCTYPE, and the C<plist> element are optional, but it
croaks if it finds:

=over 4

=item * an integer that is empty, has anything after its digits, or
doesn't fit in 64 bits

=item * a real that isn't a number, C<nan>, or C<infinity>

=item * a date that isn't in the form C<2001-01-01T00:00:00Z>

=item * an entity it doesn't know, or a C<&> that isn't part of one

=item * an unknown element, or anything out of place between elements

=back

It also croaks if arrays and dictionaries are nested too deeply, in any
format. The maximum depth is hard-coded at 512, which mirrors Apple's
B<plutil>. In XML, that's 512 open elements, including the C<plist> but not
empty ones such as C<< <array/> >>.

=cut

# This will change to parse_plist_ref when we create the dispatcher

sub parse_plist {
	my $text = shift;

	my $plist = do {
		if( defined( my $xml = _xml_text( $text ) ) ) { # XML plists
			# Like plutil, ignore anything after the first value
			read_next( Mac::PropertyList::TextSource->new( $xml ) );
			}
		elsif( $text =~ /\Abplist/ ) { # binary plist
			require Mac::PropertyList::ReadBinary;
			my $parser = Mac::PropertyList::ReadBinary->new( \$text );
			$parser->plist;
			}
		elsif( _looks_like_json( $text ) ) { # JSON plist
			require Mac::PropertyList::ReadJSON;
			my $parser = Mac::PropertyList::ReadJSON->new( \$text );
			$parser->plist;
			}
		elsif( _looks_like_ascii( $text ) ) { # old-style ASCII plist
			require Mac::PropertyList::ReadASCII;
			my $parser = Mac::PropertyList::ReadASCII->new( \$text );
			$parser->plist;
			}
		else {
			croak( "This doesn't look like a valid plist format!" );
			}
		};
	}

# A JSON plist starts with an array, or with an object whose first key
# has a colon after it. Neither can start an old-style ASCII plist. An
# empty {} means the same thing in both, so it's left to the ASCII reader.
# Without a byte-order mark, a NUL in the first two bytes means UTF-16.
sub _looks_like_json {
	my $text = shift;

	my $encoding =
		$text =~ /\A(?:\xFE\xFF|\x00[^\x00])/ ? 'UTF-16BE' :
		$text =~ /\A(?:\xFF\xFE|[^\x00]\x00)/ ? 'UTF-16LE' :
		                                        undef;
	if( defined $encoding ) {
		$text = eval { Encode::decode( $encoding, $text ) };
		return unless defined $text;
		}

	return $text =~ m%
		\A (?: \x{FEFF} | \xEF\xBB\xBF )?
		\s*
		(?: \[ | \{ \s* " [^"\\]*+ (?: \\. [^"\\]*+ )*+ " \s* : )
		%xs;
	}

# An old-style ASCII plist has a UTF-16 byte-order mark, or starts with
# a dictionary, array, quoted string, or data after an optional UTF-8
# byte-order mark, whitespace, and comments. Bare words and .strings
# files are left to Mac::PropertyList::ReadASCII itself.
sub _looks_like_ascii {
	my $text = shift;
	return 1 if $text =~ /\A(?:\xFE\xFF|\xFF\xFE)/;
	return $text =~ m%
		\A (?:\xEF\xBB\xBF)?
		(?: \s++ | //[^\n]*+ | /\*.*?\*/ )*+
		(?: [{("'] | <[\s0-9A-Fa-f]*> )
		%xs;
	}

# These are the pieces of an XML plist. Between the elements there can be
# whitespace, comments, and processing instructions. The text in an element
# can have CDATA sections. The possessive quantifiers keep a comment or a
# CDATA section from matching past its end.
my $XML_space = qr/[ \t\r\n]/;
my $XML_skip  = qr/(?: $XML_space++ | <!--.*?--> | <\?.*?\?> )*+/xs;
my $XML_attr  = qr/(?: $XML_space [^>]* )?/x;
my $XML_open  = qr/$XML_attr (?<!\/) >/x;
my $XML_empty = qr/$XML_attr \/>/x;
my $XML_chars = qr/[^<]*+ (?: <!\[CDATA\[ .*? \]\]> [^<]*+ )*+/xs;

# If this looks like an XML plist, return its characters without the
# byte-order mark and DOCTYPE. The hex data in an old-style ASCII plist
# can't look like one of these elements.
sub _xml_text {
	my $text = shift;

	my $is_utf16 = $text =~ /\A(?:\xFE\xFF|\xFF\xFE)/;
	if( $is_utf16 ) {
		$text = eval {
			Encode::decode( 'UTF-16', $text, Encode::FB_CROAK | Encode::LEAVE_SRC )
			};
		return unless defined $text;
		}

	return unless $text =~ m{
		\A (?: \xEF\xBB\xBF | \x{FEFF} )? $XML_space*
		< (?: [?!] | (?:plist|dict|array|string|key|integer|real|date|data|true|false)\b )
		}x;

	my( $encoding ) = $text =~ m{
		\A $XML_space* <\?xml [^>]*? $XML_space encoding \s* = \s* ["'] ([^"']*)
		}x;

	if( ! $is_utf16 and defined $encoding and $encoding !~ /\AUTF-?8\z/i and $text !~ /[^\x00-\xFF]/ ) {
		# plutil reads ASCII as if it were Latin-1
		$encoding = 'ISO-8859-1' if $encoding =~ /\A(?:US-)?ASCII\z/i;
		croak( "Unknown encoding [$encoding] in the XML plist" )
			if $encoding !~ /\A[A-Za-z][A-Za-z0-9._:-]*\z/
				or $encoding =~ /\AUTF-?16/i
				or ! Encode::find_encoding( $encoding );
		$text = Encode::decode( $encoding, $text );
		}
	elsif( ! $is_utf16 ) {
		$text = _decode_utf8( $text );
		}

	$text =~ s/\A\x{FEFF}//;
	1 while $text =~ s/\A $XML_skip <!DOCTYPE [^>\[]* >//x;

	return $text;
	}

# The XML reader works on characters. Decode the text as UTF-8 unless
# it already has characters past U+00FF or isn't valid UTF-8.
sub _decode_utf8 {
	my $text = shift;
	return $text if $text =~ /[^\x00-\xFF]/;
	my $decoded = eval {
		Encode::decode( 'UTF-8', $text, Encode::FB_CROAK | Encode::LEAVE_SRC )
		};
	defined $decoded ? $decoded : $text;
	}

=item parse_plist_fh( FILEHANDLE )

Parse the plist from FILEHANDLE, in any of the formats, and return the
C<Mac::PropertyList> data structure.

You can do this in a couple of ways. You can open the file with a
lexical filehandle (since Perl 5.6).

	open my( $fh ), $file or die "...";
	parse_plist_fh( $fh );

Or, you can use a bareword filehandle and pass a reference to its
typeglob. I don't recommend this unless you are using an older
Perl.

	open FILE, $file or die "...";
	parse_plist_fh( \*FILE );

=cut

sub parse_plist_fh {
	my $fh = shift;

	my $text = do { local $/; <$fh> };

	parse_plist( $text );
	}

=item parse_plist_file( FILE_PATH )

Parse the plist in FILE_PATH, in any of the formats, and return the
C<Mac::PropertyList> data structure. It croaks if the file does not exist.

Alternately, you can pass a filehandle reference, but that just
calls C<parse_plist_fh> for you.

=cut

sub parse_plist_file {
	my $file = shift;

	if( ref $file ) { return parse_plist_fh( $file ) }

	unless( -e $file ) {
		croak( "parse_plist_file: file [$file] does not exist!" );
		return;
		}

	my $text = do { local $/; open my($fh), '<:raw', $file; <$fh> };

	parse_plist( $text );
	}

=item create_from_hash( HASH_REF )

Create a plist dictionary from the hash reference.

The values of the hash can be simple scalars, which become strings, or
references to arrays and hashes of the same sorts of values. Other
references are silently ignored. This C<croak>s if the data contains itself.

Returns a string representing the hash in the plist format.

=cut

sub create_from_hash {
	my $hash  = shift;

	unless( ref $hash eq ref {} ) {
		carp "create_from_hash did not get an hash reference";
		return;
		}

	return plist_as_string( _plist_from_perl( $hash ) );
	}

=item create_from_array( ARRAY_REF )

Create a plist array from the array reference.

The values of the array can be simple scalars, which become strings, or
references to arrays and hashes of the same sorts of values. Other
references are silently ignored. This C<croak>s if the data contains itself.

Returns a string representing the array in the plist format.

=cut

sub create_from_array {
	my $array  = shift;

	unless( ref $array eq ref [] ) {
		carp "create_from_array did not get an array reference";
		return;
		}

	return plist_as_string( _plist_from_perl( $array ) );
	}

# Copy plain Perl data as plist objects, leaving out other references.
sub _plist_from_perl {
	my( $value, @parents ) = @_;

	return Mac::PropertyList::string->new( $value ) unless ref $value;
	return unless ref $value eq ref [] or ref $value eq ref {};

	croak "Can't make a plist from data that contains itself"
		if grep { $_ == $value } @parents;
	push @parents, $value;

	return Mac::PropertyList::array->new( [
		map { _plist_from_perl( $_, @parents ) } @$value
		] ) if ref $value eq ref [];

	my %dict;
	foreach my $key ( keys %$value ) {
		my $object = _plist_from_perl( $value->{$key}, @parents );
		$dict{$key} = $object if defined $object;
		}

	return Mac::PropertyList::dict->new( \%dict );
	}

=item create_from_string( STRING )

Returns a string representing the string in the plist format.

=cut

sub create_from_string {
	my $string  = shift;

	unless( ! ref $string ) {
		carp "create_from_string did not get a string";
		return;
		}

	return Encode::encode( 'UTF-8',
		XML_head() .
		Mac::PropertyList::string->new( $string )->write .
		"\n" . XML_foot()
		);
	}

=item create_from

Dispatches to either C<create_from_array>, C<create_from_hash>, or
C<create_from_string> based on the argument. If none of those fit,
this C<croak>s.

=cut

sub create_from {
	return do {
		if(      ref $_[0] eq ref [] ) { &create_from_array  }
		elsif(   ref $_[0] eq ref {} ) { &create_from_hash   }
		elsif( ! ref $_[0]           ) { &create_from_string }
		else {
			croak "Did not recognize argument! Must be a string, or reference to a hash or array";
			}
		};
	}

=item read_string

=item read_data

=item read_integer

=item read_date

=item read_real

=item read_true

=item read_false

Reads a certain sort of property list data

=cut

sub read_string  { Mac::PropertyList::string ->new( _decode_xml_chars( $_[0] ) )  }
sub read_true    { Mac::PropertyList::true   ->new           }
sub read_false   { Mac::PropertyList::false  ->new           }

# Like plutil, make the integer decimal, without a plus or leading zeros.
sub read_integer {
	my $text = shift;

	return Mac::PropertyList::integer->new( $text )
		if $text =~ /\A(?:0|-?[1-9][0-9]{0,17})\z/;

	if( $text =~ /\A[\x09-\x0D ]*([+-]?)[\x09-\x0D ]*(0[xX][0-9A-Fa-f]+|[0-9]+)\z/ ) {
		my( $sign, $digits ) = ( $1, $2 );

		require Math::BigInt;
		my $integer = Math::BigInt->new( lc $digits ); # old versions need 0x and not 0X
		$integer->bneg if $sign eq '-';

		return Mac::PropertyList::integer->new( $integer->bstr )
			if $integer->bcmp( Math::BigInt->new( '-9223372036854775808' ) ) >= 0
				and $integer->bcmp( Math::BigInt->new( '18446744073709551615' ) ) <= 0;
		}

	croak( "Invalid integer [$text] in the XML plist" );
	}

sub read_real {
	my $text = _decode_xml_chars( $_[0] );

	return Mac::PropertyList::real->new( $1 )
		if $text =~ /\A[\x09-\x0D ]*([+-]?(?:[0-9]+\.?[0-9]*|\.[0-9]+)(?:[eE][+-]?[0-9]+)?)\z/
			or $text =~ /\A(nan|[+-]?inf(?:inity)?)\z/i;

	croak( "Invalid real [$text] in the XML plist" );
	}

sub read_date {
	my $text = shift;

	return Mac::PropertyList::date->new( $text )
		if $text =~ /\A-?[0-9]+-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\z/;

	croak( "Invalid date [$text] in the XML plist" );
	}

my %XML_entities = ( amp => '&', lt => '<', gt => '>', quot => '"', apos => "'" );

# XML has only the five entities above, but people use the ones from HTML
# anyway. Each of these modules has names that the other doesn't, and some
# of their keys end in a semicolon.
sub _entity_chars {
	my $name = shift;
	return $XML_entities{$name} if exists $XML_entities{$name};

	require XML::Entities::Data;
	state $names = XML::Entities::Data::all();
	foreach my $hash ( \%HTML::Entities::entity2char, $names ) {
		foreach my $key ( $name, "$name;" ) {
			return $hash->{$key} if defined $hash->{$key};
			}
		}

	croak( "Unknown entity [&$name;] in the XML plist" );
	}

# Decode the entities and CDATA sections in the text of an element.
sub _decode_xml_chars {
	my $text = shift;
	return $text unless $text =~ /[&<]/;

	my $string = '';
	pos( $text ) = 0;
	while( pos( $text ) < length $text ) {
		if(    $text =~ /\G([^&<]+)/gc )                  { $string .= $1 }
		elsif( $text =~ /\G<!\[CDATA\[(.*?)\]\]>/gcs )    { $string .= $1 }
		elsif( $text =~ /\G&([A-Za-z][A-Za-z0-9.]*);/gc ) { $string .= _entity_chars( $1 ) }
		elsif( $text =~ /\G&#(?:x([0-9A-Fa-f]{0,8})|([0-9]{0,8}));/gc ) {
			my $code = defined $1 ? hex "0$1" : "0$2" + 0;
			croak( "Invalid character number in the XML plist" )
				if $code > 0x10FFFF or ( $code >= 0xD800 and $code <= 0xDFFF );
			no warnings;
			$string .= chr $code;
			}
		else {
			my( $bad ) = $text =~ /\G(.{1,20})/s;
			croak( "Invalid text [$bad] in the XML plist" );
			}
		}

	return $string;
	}

# Get the text from the next tag on, without the whitespace, comments, and
# processing instructions before it. It's empty at the end of the source.
sub _next_tag {
	my $source = shift;

	my $text = '';
	while( 1 ) {
		$text =~ s/\A$XML_skip//;
		return $text if $text =~ /\A(?:[^<]|<[^?!][^>]*>)/ or $source->eof;
		$text .= $source->get_line;
		}
	}

=item read_next

Read the next data item

=cut

# How many elements are open. The maximum mirrors plutil, which counts the
# <plist>, but not an empty element such as <array/>.
our $XML_depth = 0;
my $MaxDepth   = 512;

sub read_next {
	my $source = shift;

	local $_ = _next_tag( $source );
	my $value;

	while( not defined $value ) {
		# Whitespace in a <string> is part of its value, so keep it. A <key>
		# that isn't in a <dict> is a string too.
		if( s{\A <(string|key|real) $XML_open ($XML_chars) </\1 $XML_space* > }{}x ) {
			my( $type, $text ) = ( $1, $2 );
			$value = $Readers{ $type eq 'key' ? 'string' : $type }->( $text );
			}
		elsif( s{\A <(date|integer|data) $XML_open ([^<]*) </\1 $XML_space* > }{}x ) {
			my( $type, $text ) = ( $1, $2 );
			$value = $Readers{$type}->( $text );
			}
		elsif( s{\A <(?:string|key) $XML_empty }{}x ) {
			$value = $Readers{'string'}->( '' );
			}
		# these next two are some wierd cases i found in the iPhoto Prefs
		elsif( s{\A <dict $XML_empty }{}x ) {
			$value = Mac::PropertyList::dict->new();
			}
		elsif( s{\A <array $XML_empty }{}x ) {
			$value = Mac::PropertyList::array->new();
			}
		elsif( s{\A <(true|false) (?: $XML_empty | $XML_open </\1 $XML_space* > ) }{}x ) {
			my $type = $1;
			$value = $Readers{$type}->();
			}
		elsif( s{\A <(dict|array|plist) $XML_open }{}x ) {
			my $type = $1;
			# We need to put back the unprocessed text if
			# any because the <dict> and <array> readers
			# need to see it.
			$source->put_line( $_ ) if '' ne $_;
			$_ = '';
			local $XML_depth = $XML_depth + 1;
			croak "Too many nested arrays or dictionaries (the maximum depth is $MaxDepth)"
				if $XML_depth > $MaxDepth;
			$value = $type eq 'plist' ? _read_plist( $source ) : $Readers{$type}->( $source );
			}
		else {
			croak "Couldn't read anything!" if $source->eof;
			$_ .= $source->get_line;
			}
		}

	$source->put_line($_);
	return $value;
	}

# The <plist> element has exactly one value.
sub _read_plist {
	my $source = shift;

	my $value = read_next( $source );

	my $text = _next_tag( $source );
	$text =~ s{\A </plist $XML_space* > }{}x
		or croak "Expected </plist> after the value!";
	$source->put_line( $text );

	return $value;
	}

=item read_dict

Read a dictionary

=cut

sub read_dict {
	my $source = shift;

	my %hash;
	local $_ = _next_tag( $source );
	while( not s{\A </dict $XML_space* > }{}x ) {
		my $key;
		while (not defined $key) {
			if (s{\A <key $XML_open ($XML_chars) </key $XML_space* > }{}x) {
				$key = _decode_xml_chars($1);
				# Bring this back if you want this behavior:
				# croak "Key is empty string!" if $key eq '';
				}
			elsif (s{\A <key $XML_empty }{}x) {
				$key = '';
				}
			else {
				croak "Could not read key!" if $source->eof;
				$_ .= $source->get_line;
				}
			}

		$source->put_line( $_ );
		$hash{ $key } = read_next( $source );
		$_ = _next_tag( $source );
		}

	$source->put_line( $_ );
	if ( 1 == keys %hash && exists $hash{'CF$UID'}
		&& $hash{'CF$UID'}->type =~ /\A(?:integer|real)\z/ ) {
	    # This is how plutil represents a UID in XML.
	    return Mac::PropertyList::uid->integer( _uint32( $hash{'CF$UID'}->value ) );
	    }
	else {
	    return Mac::PropertyList::dict->new( \%hash );
	    }
	}

# Apple keeps a UID in 32 bits and drops the rest.
sub _uint32 {
	my $number = shift;
	return 0 if $number =~ /[in]/i; # infinity or nan
	$number = sprintf '%.0f', int $number unless $number =~ /\A-?[0-9]+\z/;

	require Math::BigInt;
	return Math::BigInt->new( $number )->bmod( 4294967296 )->numify;
	}

=item read_array

Read an array

=cut

sub read_array {
	my $source = shift;

	my @array = ();

	local $_ = _next_tag( $source );
	while( not s{\A </array $XML_space* > }{}x ) {
		$source->put_line( $_ );
		push @array, read_next( $source );
		$_ = _next_tag( $source );
		}

	$source->put_line( $_ );
	return Mac::PropertyList::array->new( \@array );
	}

sub read_data {
	my $string = shift;

	require MIME::Base64;

	$string = MIME::Base64::decode_base64($string);

	return Mac::PropertyList::data->new( $string );
	}

=back

=head2 Things that write

=over 4

=item XML_head

Returns a string that represents the start of the PList XML.

=cut

sub XML_head () {
	<<"XML";
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
XML
	}

=item XML_foot

Returns a string that represents the end of the PList XML.

=cut

sub XML_foot () {
	<<"XML";
</plist>
XML
	}

=item plist_as_string( PLIST [, FORMAT ] )

Return the plist data structure as a string of bytes in FORMAT, which is
C<xml>, C<binary>, C<ascii>, or C<json>, in any case. Without a FORMAT,
it's C<xml>. This croaks if it doesn't know the FORMAT.

The XML is encoded as UTF-8. Like Apple's B<plutil>, it escapes only
C<< < >>, C<< > >>, and C<&>, writes empty arrays and dictionaries as
C<< <array/> >> and C<< <dict/> >>, and wraps base64 data the same
way. The C<create_from_*> functions also return UTF-8.

Also like Apple's B<plutil>, it writes control characters in strings and
keys as they are. XML 1.0 has no way to represent any of them except tab,
newline, and carriage return, so a property list with one of the others
isn't well-formed XML. This module and Apple's B<plutil> can still read it,
but strict XML parsers refuse it. If something else has to read your XML,
remove those characters first.

The other formats come from the C<as_string> function in
L<Mac::PropertyList::WriteBinary>, L<Mac::PropertyList::WriteASCII>, or
L<Mac::PropertyList::WriteJSON>. See L</Converting between formats> for
what each one does with something it can't write.

=cut

my %Writers = (
	ascii  => 'Mac::PropertyList::WriteASCII',
	binary => 'Mac::PropertyList::WriteBinary',
	json   => 'Mac::PropertyList::WriteJSON',
	);

sub plist_as_string {
	my( $object, $format ) = @_;
	$format = lc( $format // 'xml' );

	if( my $class = $Writers{$format} ) {
		eval "require $class; 1" or die $@;
		# goto makes the writer's warnings give our caller's line
		@_ = ( $object );
		goto &{ $class->can( 'as_string' ) };
		}

	croak( "Unknown plist format [$format]: use ascii, binary, json, or xml" )
		unless $format eq 'xml';

	croak( 'undefined (null) values cannot be represented in XML' )
		unless defined $object;

	my $string = XML_head();

	$string .= $object->write . "\n";

	$string .= XML_foot();

	return Encode::encode( 'UTF-8', $string );
	}

=item plist_as_perl

Return the plist data structure as an unblessed Perl data structure.
There won't be any C<Mac::PropertyList> objects in the results. This
is really just C<as_perl>.

=cut

sub plist_as_perl { $_[0]->as_perl }

=back

=cut

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::Source;
sub new {
	my $self = bless { buffer => [], source => $_[1] }, $_[0];
	return $self;
	}

sub eof { (not @{$_[0]->{buffer}}) and $_[0]->source_eof }

sub get_line {
	my $self = CORE::shift;

# I'm not particularly happy with what I wrote here, but that's why
# you shouldn't write your own buffering code! I might have left over
# text in the buffer. This could be stuff a higher level looked at and
# put back with put_line. If there's text there, grab that.
#
# But here's the tricky part. If that next part of the text looks like
# a "blank" line, grab the next next thing and append that.
#
# And, if there's nothing in the buffer, ask for more text from
# get_source_line. Follow the same rules. IF you get back something that
# looks like a blank line, ask for another and append it.
#
# This means that a returned line might have come partially from the
# buffer and partially from a fresh read.
#
# At some point you should have something that doesn't look like a
# blank line and the while() will break out. Return what you do.
#
# Previously, I wasn't appending to $_ so newlines were disappearing
# as each next read replaced the value in $_. Yuck.

	local $_ = '';
	while (defined $_ && /^[\r\n\s]*$/) {
		last if $self->eof;
		if( @{$self->{buffer}} ) {
			$_ .= shift @{$self->{buffer}};
			}
		else {
			$_ .= $self->get_source_line;
			}
		}

	return $_;
	}

sub put_line { unshift @{$_[0]->{buffer}}, $_[1] }

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::LineListSource;
use base qw(Mac::PropertyList::Source);

sub get_source_line { return shift @{$_->{source}} if @{$_->{source}} }

sub source_eof { not @{$_[0]->{source}} }

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::TextSource;
use base qw(Mac::PropertyList::Source);

sub get_source_line {
	my $self = CORE::shift;
	$self->{source} =~ s/(.*(\r|\n|$))//;
	$1;
	}

sub source_eof { not $_[0]->{source} }

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::Item;
sub type_value { ( $_[0]->type, $_[0]->value ) }

sub value {
	my $ref = $_[0]->type;

	do {
		   if( $ref eq 'array' ) { wantarray ? @{ $_[0] } : $_[0] }
		elsif( $ref eq 'dict'  ) { wantarray ? %{ $_[0] } : $_[0] }
		else                     { ${ $_[0] } }
		};
	}

sub type { my $r = ref $_[0] ? ref $_[0] : $_[0]; $r =~ s/.*:://; $r; }

sub new {
	bless $_[1], $_[0]
	}

sub write_open  { $_[0]->write_either(); }
sub write_close { $_[0]->write_either('/'); }

sub write_either {
	my $slash = defined $_[1] ? '/' : '';

	my $type = $_[0]->type;

	"<$slash$type>";
	}

sub write_empty { my $type = $_[0]->type; "<$type/>"; }

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::Container;
use base qw(Mac::PropertyList::Item);

sub new {
	my $class = CORE::shift;
	my $item  = CORE::shift;

	if( ref $item ) {
		return bless $item, $class;
		}

	my $empty = do {
		   if( $class =~ m/array$/ ) { [] }
		elsif( $class =~ m/dict$/  ) { {} }
		};

	$class->SUPER::new( $empty );
	}

# Make errors give the line that called plist_as_string.
our @CARP_NOT = qw(Mac::PropertyList Mac::PropertyList::Item);

sub _write_element {
	my( $self, $element, $depth ) = @_;
	Carp::croak( 'undefined (null) values cannot be represented in XML' )
		unless defined $element;
	return $element->write( $depth );
	}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::array;
use base qw(Mac::PropertyList::Container);

sub shift   { CORE::shift @{ $_[0]->value } }
sub unshift { }
sub pop     { CORE::pop @{ $_[0]->value }   }
sub push    { }
sub splice  { }
sub count   { return scalar @{ $_[0]->value } }
sub _elements { @{ $_[0]->value } } # the raw, unprocessed elements
sub values {
	my @v = map { $_->value } $_[0]->_elements;
	wantarray ? @v : \@v
	}

sub as_basic_data {
	my $self = CORE::shift;
	return
		[ map
		{
		eval { $_->can('as_basic_data') } ? $_->as_basic_data : $_
		} @$self
		];
	}

sub write {
	my( $self, $depth ) = @_;
	$depth //= 0;

	return $self->write_empty unless @$self;

	my $indent = "\t" x ( $depth + 1 );

	my $string = $self->write_open . "\n";

	foreach my $element ( @$self ) {
		$string .= $indent . $self->_write_element( $element, $depth + 1 ) . "\n";
		}

	$string .= ( "\t" x $depth ) . $self->write_close;

	return $string;
	}

sub as_perl {
	my $self  = CORE::shift;

	my @array = map { defined $_ ? $_->as_perl : undef } $self->_elements;

	return \@array;
	}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::dict;
use base qw(Mac::PropertyList::Container);

sub new {
	$_[0]->SUPER::new( $_[1] );
	}

sub delete { delete ${ $_[0]->value }{$_[1]}         }
sub exists { exists ${ $_[0]->value }{$_[1]} ? 1 : 0 }
sub count  { scalar CORE::keys %{ $_[0]->value }     }

sub value {
	my $self = shift;
	my $key  = shift;

	do
		{
		if( defined $key ) {
			my $hash = $self->SUPER::value;

			if( exists $hash->{$key} ) { $hash->{$key}->value }
			else                       { return }
			}
		else { $self->SUPER::value }
		};

	}

sub keys   { my @k = CORE::keys %{ $_[0]->value }; wantarray ? @k : \@k; }
sub values {
	my @v = map { $_->value } CORE::values %{ $_[0]->value };
	wantarray ? @v : \@v;
	}

sub as_basic_data {
	my $self = shift;

	my %dict = map {
		my ($k, $v) = ($_, $self->{$_});
		$k => eval { $v->can('as_basic_data') } ? $v->as_basic_data : $v
		} CORE::keys %$self;

	return \%dict;
	}

sub write_key   {
	'<key>' . Mac::PropertyList::Scalar::_escape($_[1]) . '</key>'
	}

sub write {
	my( $self, $depth ) = @_;
	$depth //= 0;

	return $self->write_empty unless $self->count;

	my $indent = "\t" x ( $depth + 1 );

	my $string = $self->write_open . "\n";

	foreach my $key ( sort { $a cmp $b } $self->keys ) {
		my $element = $self->{$key};

		$string .= $indent . __PACKAGE__->write_key( $key ) . "\n";
		$string .= $indent . $self->_write_element( $element, $depth + 1 ) . "\n";
		}

	$string .= ( "\t" x $depth ) . $self->write_close;

	return $string;
	}

sub as_perl {
	my $self  = CORE::shift;

	my %dict = map {
		my $v = $self->{$_};
		$_ => defined $v ? $v->as_perl : undef
		} $self->keys;

	return \%dict;
	}


# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::Scalar;
use base qw(Mac::PropertyList::Item);

sub new { my $copy = $_[1]; $_[0]->SUPER::new( \$copy ) }

sub as_basic_data { $_[0]->value }

sub write { $_[0]->write_open . _escape($_[0]->value) . $_[0]->write_close }

# Like plutil, escape only the characters that XML requires.
sub _escape { HTML::Entities::encode_entities( $_[0], '<>&' ) }

sub as_perl { $_[0]->value }

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::date;
use base qw(Mac::PropertyList::Scalar);

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::real;
use base qw(Mac::PropertyList::Scalar);

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::integer;
use base qw(Mac::PropertyList::Scalar);

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::uid;
use base qw(Mac::PropertyList::Scalar);

# The following is conservative, since the actual largest unsigned
# integer is ~0, which is 0xFFFFFFFFFFFFFFFF on many (most?) modern
# Perls; but it is consistent with Mac::PropertyList::ReadBinary.
# This is really just future-proofing though, since it appears from
# CFBinaryPList.c that a UID is carried as a hard-coded uint32_t.
use constant LONGEST_HEX_REPRESENTABLE_AS_NATIVE => 8;	# 4 bytes

# Instantiate with hex string. The string will be padded on the left
# with zero if its length is odd. It is this string which will be
# returned by value(). Presence of a non-hex character causes an
# exception. We default the argument to '00'.
sub new {
	my ( $class, $value ) = @_;
	$value = '00' unless defined $value;
	Carp::croak( 'uid->new() argument must be hexadecimal' )
		if $value =~ m/ [[:^xdigit:]] /smx;
	substr $value, 0, 0, '0'
		if length( $value ) % 2;
	return $class->SUPER::new( $value );
	}

# Without argument, this is an accessor returning the value as an unsigned
# integer, either a native Perl value or a Math::BigInt as needed.
# With argument, this is a mutator setting the value to the hex
# representation of the argument, which must be an unsigned integer,
# either native Perl of Math::BigInt object. If called as static method
# instantiates a new object.
sub integer {
	my ( $self, $integer ) = @_;
	if ( @_ < 2 ) {
		my $value = $self->value();
		return hex $value
			if length( $value ) <= LONGEST_HEX_REPRESENTABLE_AS_NATIVE;
		require Math::BigInt;
		return Math::BigInt->from_hex( "0x$value" ); # old versions need 0x
		}
	else {
		Carp::croak( 'uid->integer() argument must be unsigned' )
			if $integer < 0;
		my $value = ref $integer ?
			substr( $integer->as_hex(), 2 ) : # old versions have no to_hex
			sprintf '%x', $integer;
		if ( ref $self ) {
			substr $value, 0, 0, '0'
				if length( $value ) % 2;
			${ $self } = $value;
			}
		else {
			$self = $self->new( $value );
			}
		return $self;
		}
	}

# This is how plutil represents a UID in XML.
sub write {
	my( $self, $depth ) = @_;
	my $dict = Mac::PropertyList::dict->new( {
			'CF$UID' => Mac::PropertyList::integer->new(
				$self->integer ),
			}
		);
	return $dict->write( $depth );
	}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::string;
use base qw(Mac::PropertyList::Scalar);

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::ustring;
use base qw(Mac::PropertyList::Scalar);

# XXX need to do some fancy unicode checking here

# Only binary plists have this type. In XML it's a string.
sub write { Mac::PropertyList::string->new( $_[0]->value )->write }

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::data;
use base qw(Mac::PropertyList::Scalar);

# Like plutil: the base64 lines are 76 characters less 8 for each
# level of indentation, and their indentation stops at 8 tabs.
sub write {
	my( $self, $depth ) = @_;
	$depth //= 0;

	require MIME::Base64;

	my $data_depth = $depth > 8 ? 8 : $depth;
	my $length     = 76 - 8 * $data_depth;
	my $base64     = MIME::Base64::encode_base64( $self->value, '' );

	my $string = $self->write_open . "\n";
	$string .= ( "\t" x $data_depth ) . "$_\n" for $base64 =~ /(.{1,$length})/g;
	$string .= ( "\t" x $depth ) . $self->write_close;

	return $string;
	}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::Boolean;
use base qw(Mac::PropertyList::Item);

sub new {
	my $class = shift;

	my( $type ) = $class =~ m/.*::(.*)/g;

	$class->either( $type );
	}

sub either { my $copy = $_[1]; bless \$copy, $_[0]  }

sub write  { $_[0]->write_empty }

sub as_perl { $_[0]->value }

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::true;
use base qw(Mac::PropertyList::Boolean);

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
package Mac::PropertyList::false;
use base qw(Mac::PropertyList::Boolean);


=head1 SOURCE AVAILABILITY

This project is in GitHub:

	https://github.com/briandfoy/mac-propertylist.git

=head1 CREDITS

Thanks to Chris Nandor for general Mac kung fu and Chad Walker for
help figuring out the recursion for nested structures.

Mike Ciul provided some classes for the different input modes, and
these allow us to optimize the parsing code for each of those.

Ricardo Signes added the C<as_basic_data()> methods so you can dump
all the plist junk and just play with the data.

=head1 TO DO

* change the value of an object

* validate the values of objects (date, integer)

* methods to add to containers (dict, array)

* do this from a filehandle or a scalar reference instead of a scalar
	+ generate closures to handle the work.

=head1 AUTHOR

brian d foy, C<< <briandfoy@pobox.com> >>

Tom Wyant added support for UID types.

=head1 COPYRIGHT AND LICENSE

Copyright © 2004-2027, brian d foy. All rights reserved.

This program is free software; you can redistribute it and/or modify
it under the terms of the Artistic License 2.0.

=head1 SEE ALSO

L<Mac::PropertyList::ReadASCII>, L<Mac::PropertyList::ReadBinary>,
L<Mac::PropertyList::ReadJSON>, L<Mac::PropertyList::WriteASCII>,
L<Mac::PropertyList::WriteBinary>, L<Mac::PropertyList::WriteJSON>,
L<Mac::PropertyList::WriteObjC>, L<Mac::PropertyList::WriteSwift>

http://www.apple.com/DTDs/PropertyList-1.0.dtd

https://daringfireball.net/misc/2026/09/PropertyLists.pdf

=cut

"See why 1984 won't be like 1984";
