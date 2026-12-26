#!/usr/local/bin/perl
use warnings;
use strict;
use v5.10;

use Data::Dumper;
use Mac::PropertyList qw(parse_plist_file);

use Mac::PropertyList;

=encoding utf8

=head1 NAME

binary_to_perl.pl - show the Perl objects for a property list

=head1 SYNOPSIS

	% perl binary_to_perl.pl FILE

=head1 DESCRIPTION

Read a property list and use L<Data::Dumper> to show the
C<Mac::PropertyList> objects that it becomes. Despite the name, FILE
doesn't have to be a binary property list. It can be in any format that
L<Mac::PropertyList> reads.

=head1 SEE ALSO

L<Mac::PropertyList>, L<Mac::PropertyList::ReadBinary>,
L<Data::Dumper>

=head1 SOURCE AVAILABILITY

This project is in GitHub:

	https://github.com/briandfoy/mac-propertylist.git

=head1 AUTHOR

brian d foy, C<< <briandfoy@pobox.com> >>

=head1 COPYRIGHT AND LICENSE

Copyright © 2023-2026, brian d foy <briandfoy@pobox.com>. All rights reserved.

This program is free software; you can redistribute it and/or modify
it under the terms of the Artistic License 2.0.

=cut

my $data = do {
	open my $fh, '<:raw', $ARGV[0];
	sysread $fh, my $rec, -s $fh;
	};

my $plist = parse_plist_file( $ARGV[0] );

say Dumper( $plist );
