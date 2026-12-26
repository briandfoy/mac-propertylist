#!/usr/bin/env perl

use strict;
use warnings;

use File::Spec::Functions qw(catfile);
use File::Temp qw(tempdir);
use Test::More;

=encoding utf8

=head1 NAME

read_ascii.t - read old-style ASCII plists

=head1 SYNOPSIS

	# run all the tests
	% perl Makefile.PL
	% make test

	# run a single test
	% prove t/read_ascii.t

=head1 DESCRIPTION

The fixtures in F<plists/ascii> come from Apple's B<plutil>. For each
F<NN-accept-*.plist>, the F<.xml> file next to it is what
C<plutil -convert xml1> made from it. Each F<NN-reject-*.plist> is one
that C<plutil -lint> rejects.

=head1 COPYRIGHT

Copyright © 2026-2027, brian d foy, C<< <briandfoy@pobox.com> >>

=head1 LICENSE

This file is licenses under the Artistic License 2.0. You should have
received a copy of this license with this distribution.

=cut

my $class = 'Mac::PropertyList::ReadASCII';
use_ok( $class ) or BAIL_OUT( "$class did not compile\n" );
use_ok( 'Mac::PropertyList', qw(parse_plist parse_plist_file plist_as_string) );

my $dir = catfile( qw(plists ascii) );
opendir my $dh, $dir or BAIL_OUT( "Could not open $dir: $!" );
my @plists = sort grep { /\.plist\z/ } readdir $dh;
closedir $dh;

# Apple accepts these, but they look like bugs in its parser, so we
# reject them on purpose.
my %deliberately_rejected = map { $_ => 1 } qw(
	40-accept-quirk-unterminated-string-at-brace.plist
	41-accept-quirk-strings-file-trailing-brace.plist
	);

my @accept = grep { /-accept-/ && ! $deliberately_rejected{$_} } @plists;
my @reject = ( ( grep { /-reject-/ } @plists ), sort keys %deliberately_rejected );

is( scalar @accept, 41, 'found the fixtures to accept' );
is( scalar @reject, 21, 'found the fixtures to reject' );

subtest 'accepted' => sub {
	foreach my $name ( @accept ) {
		subtest $name => sub {
			my $file = catfile( $dir, $name );
			( my $xml_file = $file ) =~ s/\.plist\z/.xml/;

			my $plist = eval { $class->new( $file )->plist };
			ok( defined $plist, 'ReadASCII read it' ) or return diag( $@ );

			is_deeply( typed( $plist ), typed( parse_plist_file( $xml_file ) ),
				'same structure as Apple’s XML' );

			my $apple = do {
				open my $fh, '<:raw', $xml_file or BAIL_OUT( "Could not read $xml_file: $!" );
				local $/; <$fh>;
				};
			is( plist_as_string( $plist ), $apple, 'writes the same XML as plutil' );
			};
		}
	};

subtest 'rejected' => sub {
	foreach my $name ( @reject ) {
		my $plist = eval { $class->new( catfile( $dir, $name ) ) };
		like( $@, qr/ASCII plist/, "$name is rejected" );
		}
	};

subtest 'parse_plist' => sub {
	my $plist = parse_plist( '{ a = ( b, <00ff> ); }' );
	isa_ok( $plist, 'Mac::PropertyList::dict' );
	is_deeply( $plist->as_perl, { a => [ 'b', "\x00\xff" ] }, 'as_perl' );

	isa_ok( parse_plist( '( a )' ),     'Mac::PropertyList::array' );
	isa_ok( parse_plist( '"a"' ),       'Mac::PropertyList::string' );
	isa_ok( parse_plist( '<00>' ),      'Mac::PropertyList::data' );
	isa_ok( parse_plist( "// c\n{}" ),  'Mac::PropertyList::dict' );

	isa_ok(
		parse_plist_file( catfile( $dir, '38-accept-utf16be-bom.plist' ) ),
		'Mac::PropertyList::dict', 'parse_plist_file with UTF-16'
		);
	};

subtest 'sources' => sub {
	my $file = catfile( $dir, '01-accept-dict-unquoted.plist' );

	my $text = do { open my $fh, '<:raw', $file or die; local $/; <$fh> };
	open my $fh, '<:raw', $file or BAIL_OUT( "Could not open $file: $!" );

	foreach my $source ( $file, \ $text, $fh ) {
		my $plist = $class->new( $source )->plist;
		is( $plist->value( 'user' ), 'wshakesp', 'read from ' . ( ref $source || 'filename' ) );
		}
	};

subtest 'deep nesting' => sub {
	my $depth = 256; # of each, and that's all that are allowed
	my @warnings;
	local $SIG{__WARN__} = sub { push @warnings, @_ };
	my $text  = '( b, { a = ' x $depth . 'x' . '; } )' x $depth;
	my $plist = $class->new( \ $text )->plist;
	is_deeply( \@warnings, [], 'no warnings' );

	my $levels = 0;
	while( $plist->type eq 'array' ) {
		$plist = $plist->[1]{'a'};
		$levels++;
		}
	is( $levels, $depth, 'reads every level' );
	is( $plist->value, 'x', 'reads the innermost value' );

	ok( ! eval { $class->new( \ ( '(' x $depth ) ); 1 }, 'unclosed arrays die' );
	is_deeply( \@warnings, [], 'without warnings' );
	};

subtest 'errors give the line of the caller' => sub {
	my $bad = "{\n\ta = b;\n\tc = ;\n}\n";

	my $file = catfile( tempdir( CLEANUP => 1 ), 'bad.plist' );
	open my $out, '>:raw', $file or BAIL_OUT( "Could not open $file: $!" );
	print {$out} $bad;
	close $out;

	open my $fh, '<:raw', $file or BAIL_OUT( "Could not open $file: $!" );

	my %calls = (
		'new'              => sub { $class->new( \ $bad ) },
		'parse_plist'      => sub { parse_plist( $bad ) },
		'parse_plist_file' => sub { parse_plist_file( $file ) },
		'parse_plist_fh'   => sub { Mac::PropertyList::parse_plist_fh( $fh ) },
		);

	foreach my $name ( sort keys %calls ) {
		ok( ! eval { $calls{$name}->(); 1 }, "$name dies" );
		like( $@, qr/ at line 3 of the ASCII plist at \Q$0\E line \d+\.?$/, '... and says where' );
		}
	};

subtest 'line endings in errors' => sub {
	foreach my $row ( [ '\n', "\n" ], [ '\r', "\r" ], [ '\r\n', "\r\n" ] ) {
		my( $label, $end ) = @$row;
		( my $text = "{\n\ta = b;\n\tc = ;\n}\n" ) =~ s/\n/$end/g;
		ok( ! eval { $class->new( \ $text ); 1 }, "$label dies" );
		like( $@, qr/ at line 3 of the ASCII plist/, '... with the right line' );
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
