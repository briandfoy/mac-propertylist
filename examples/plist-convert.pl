#!/usr/bin/env perl
use v5.10;
use strict;
use warnings;

use Mac::PropertyList qw(parse_plist_file plist_as_string);

=encoding utf8

=head1 NAME

plist-convert.pl - convert a property list to another format

=head1 SYNOPSIS

	% perl plist-convert.pl FILE [ascii|binary|json|xml] > OUTPUT

=head1 DESCRIPTION

Read a property list in any format that L<Mac::PropertyList> knows and
write it to standard output in the format you request, or as XML if you
don't request one.

Some formats can't hold everything. For example, JSON has no dates. In
that case, this writes nothing to standard output, explains the problem
on standard error, and exits with a non-zero status.

=head1 SEE ALSO

L<Mac::PropertyList>, L<Mac::PropertyList::WriteASCII>,
L<Mac::PropertyList::WriteBinary>, L<Mac::PropertyList::WriteJSON>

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
die "Usage: $0 FILE [ascii|binary|json|xml]\n" unless @ARGV == 1 or @ARGV == 2;

my $string = plist_as_string( parse_plist_file( $file ), $format );
exit 1 unless defined $string; # the writer already warned

binmode STDOUT;
print $string;
