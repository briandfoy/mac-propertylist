#!/usr/bin/env perl
use v5.10;
use strict;
use warnings;

use Mac::PropertyList::ReadASCII;

=encoding utf8

=head1 NAME

plist-check-ascii.pl - check that old-style ASCII property lists are correct

=head1 SYNOPSIS

	% perl plist-check-ascii.pl FILE [FILE ...]

=head1 DESCRIPTION

Check each file and print one line for it: either C<FILE: OK>, or the
file name and the first problem, with the line number where the parser
stopped. That can be a little after the actual mistake.

A file is correct if L<Mac::PropertyList::ReadASCII> accepts it. Property
lists in the XML, binary, and JSON formats are not correct ASCII ones.

This exits with 0 if every file is correct, and a non-zero status if any
file is not correct or can't be read, or if there are no files to check.

=head1 SEE ALSO

L<Mac::PropertyList>, L<Mac::PropertyList::ReadASCII>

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

die "Usage: $0 FILE [FILE ...]\n" unless @ARGV;

my $status = 0;
foreach my $file ( @ARGV ) {
	my $problem = find_problem( $file );
	$status = 1 if defined $problem;
	say "$file: ", $problem // 'OK';
	}
exit $status;

# Returns nothing if the file is a correct ASCII plist.
sub find_problem {
	my( $file ) = @_;

	open my $fh, '<:raw', $file or return "Could not open the file: $!";
	my $text = do { local $/; <$fh> };
	return "Could not read the file: $!" unless defined $text; # a directory

	return if eval { Mac::PropertyList::ReadASCII->new( \$text ) };
	my $error = $@;

	return 'This is a binary plist, not an ASCII one' if $text =~ /\Abplist/;
	return 'This is an XML plist, not an ASCII one'
		if $text =~ /\A(?:\xEF\xBB\xBF)?\s*<(?:[?!]|plist)/;

	# croak adds the location in this program, which isn't interesting
	$error =~ s/ at \Q${\ __FILE__ }\E line \d+.*//s;
	return $error;
	}
