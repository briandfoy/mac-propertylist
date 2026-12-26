#!/usr/bin/env perl
use v5.10;
use strict;
use warnings;

use Mac::PropertyList qw(parse_plist_file plist_as_string);
use Mac::PropertyList::WriteObjC ();
use Mac::PropertyList::WriteSwift ();

=encoding utf8

=head1 NAME

plist-convert.pl - convert a property list to another format

=head1 SYNOPSIS

	% perl plist-convert.pl FILE [ascii|binary|json|objc|swift|xml] > OUTPUT

=head1 DESCRIPTION

Read a property list in any format that L<Mac::PropertyList> knows and
write it to standard output in the format you request, or as XML if you
don't request one.

The C<objc> and C<swift> formats are source code that makes a variable with
the same data. The name of the variable comes from the name of the file.
This warns about code that won't compile or that changes a value, but
still writes it. The docs for the modules explain why.

Some formats can't hold everything. For example, JSON has no dates. In
that case, this writes nothing to standard output, explains the problem
on standard error, and exits with a non-zero status.

=head1 SEE ALSO

L<Mac::PropertyList>, L<Mac::PropertyList::WriteASCII>,
L<Mac::PropertyList::WriteBinary>, L<Mac::PropertyList::WriteJSON>,
L<Mac::PropertyList::WriteObjC>, L<Mac::PropertyList::WriteSwift>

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

my( $file, $format ) = @ARGV;
die "Usage: $0 FILE [ascii|binary|json|objc|swift|xml]\n" unless @ARGV == 1 or @ARGV == 2;

my $plist = parse_plist_file( $file );

# These need the name of the file too
my %writers = (
	objc  => \&Mac::PropertyList::WriteObjC::as_string,
	swift => \&Mac::PropertyList::WriteSwift::as_string,
	);
my $writer = $writers{ lc( $format // 'xml' ) };

my $string = $writer ? $writer->( $plist, $file ) : plist_as_string( $plist, $format );
exit 1 unless defined $string; # the writer already warned

binmode STDOUT;
print $string;
