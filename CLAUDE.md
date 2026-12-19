# Mac::PropertyList

A Perl module that reads and writes Mac property lists (plists) as
objects. It reads and writes XML, binary, and old-style ASCII. It does
not handle JSON. It runs anywhere, not just on macOS.

This file is in the repo but not in the distribution. `MANIFEST.SKIP`
leaves it out.

## Layout

* `lib/Mac/PropertyList.pm` has the XML reader and writer, the functions
  people import, and the classes for each plist type.
* `lib/Mac/PropertyList/ReadBinary.pm` and `ReadASCII.pm` are loaded by
  `parse_plist` when the text looks like that format.
* `lib/Mac/PropertyList/WriteBinary.pm` (by Wim Lewis) and
  `WriteASCII.pm` each have an `as_string` function. They add methods to
  the type classes in the main module.
* `$VERSION` is in all five modules and should be the same.
* `plists/` has the test fixtures. In `plists/ascii`, each `.xml` file is
  what Apple's `plutil` made from the `.plist` next to it, and `accept` or
  `reject` in the name is what `plutil` did.
* `cpan_tester_reports/`, `hacks/`, and `scratch/` are not distributed.

## Perl

The minimum is 5.10 and the Linux workflow tests it. Old Encode and
Math::BigInt behave differently there, so test changes to the readers on
an old perl.

## Tests

* `prove -l t` runs everything in `t/`. `make test` uses Test::Manifest,
  if it is installed, and runs only what `t/test_manifest` lists.
  `t/time.t` is not listed.
* Run tests from the root of the repo. They use paths in `plists/`.
* Some tests run `plutil` if it is there.

## Behavior to preserve

* XML output matches `plutil -convert xml1` byte for byte. It escapes only
  `<`, `>`, and `&`. `t/write_apple_xml.t` checks this.
* `plist_as_string` and the `create_from_*` functions return UTF-8 bytes.
* ReadASCII follows Apple's parser, except for two inputs that look like
  bugs in it. `t/read_ascii.t` names them.
* `WriteASCII::as_string` warns and returns nothing if it can't write
  something. It never returns part of a plist.
