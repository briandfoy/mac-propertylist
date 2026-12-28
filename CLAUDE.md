# Mac::PropertyList

A Perl module that reads and writes Mac property lists (plists) as
objects. It reads and writes XML, binary, old-style ASCII, and JSON. It
runs anywhere, not just on macOS.

This file is in the repo but not in the distribution. `MANIFEST.SKIP`
leaves it out.

## Layout

* `lib/Mac/PropertyList.pm` has the XML reader and writer, the functions
  people import, and the classes for each plist type.
* `lib/Mac/PropertyList/ReadBinary.pm`, `ReadASCII.pm`, and `ReadJSON.pm`
  are loaded by `parse_plist` when the text looks like that format.
* `lib/Mac/PropertyList/WriteBinary.pm` (by Wim Lewis), `WriteASCII.pm`,
  and `WriteJSON.pm` each have an `as_string` function. They add methods
  to the type classes in the main module.
* `lib/Mac/PropertyList/WriteSwift.pm` and `WriteObjC.pm` also have an
  `as_string` function, but don't add methods. WriteObjC uses the private
  functions in WriteSwift.
* `$VERSION` is in all nine modules and should be the same.
* `plists/` has the test fixtures. In `plists/ascii`, each `.xml` file is
  what Apple's `plutil` made from the `.plist` next to it, and `accept` or
  `reject` in the name is what `plutil` did.
* `cpan_tester_reports/`, `hacks/`, and `scratch/` are not distributed.

## Perl

The minimum is 5.10 and the Linux workflow tests it. Old Encode and
Math::BigInt behave differently there, so test changes to the readers on
an old perl.

Some date functions get early dates wrong, so don't simplify the code that
avoids them:

* Time::Local, at least through 1.35, is a day late in January and February
  of the year 0. It uses `int` where it needs to round down when it counts
  leap days. WriteBinary uses the year 400 instead, and WriteSwift does its
  own arithmetic. As of December 2026, the Time-Local GitHub repo has no
  issue for this.
* `timegm` in Time::Local turns years before 1000 into later ones. Use
  `timegm_modern`, which needs Time::Local 1.27.
* `POSIX::strftime` gets dates before March of the year 0 wrong. ReadBinary
  uses `sprintf` instead.

## Tests

* `prove -l t` runs everything in `t/`. `make test` uses Test::Manifest,
  if it is installed, and runs only what `t/test_manifest` lists.
  `t/time.t` is not listed.
* Run tests from the root of the repo. They use paths in `plists/`.
* Some tests run `plutil` if it is there.

## Behavior to preserve

* XML output matches `plutil -convert xml1` byte for byte. It escapes only
  `<`, `>`, and `&`. `t/write_apple_xml.t` checks this.
* The XML reader accepts and refuses what `plutil` does, with two
  exceptions. It turns named HTML entities into their characters, and it
  uses text that isn't valid UTF-8 as it is. `t/read_xml.t` checks this.
* Every reader refuses plists nested more than 512 levels deep, as
  `plutil` does. `t/nesting.t` checks how each format counts them.
* `plist_as_string` and the `create_from_*` functions return UTF-8 bytes.
* ReadASCII follows Apple's parser, except for two inputs that look like
  bugs in it. `t/read_ascii.t` names them.
* ReadJSON accepts and rejects what `plutil` does. WriteJSON writes what
  `plutil -convert json` does, but with sorted keys.
* `as_string` in WriteASCII and WriteJSON warns and returns nothing if it
  can't write something. It never returns part of a plist. So do WriteSwift
  and WriteObjC.
* WriteSwift and WriteObjC write what `plutil` does on macOS 15.7.9, bugs
  included, and warn about the bugs. Their docs list the differences.
