import Testing

/// Listy's unit tests. They use Swift Testing, so `swift test` runs on a Mac with only the Command Line Tools, which
/// include Swift Testing but not XCTest.
///
/// Every suite sits inside this one, which runs one test at a time: some tests point Listy's data folder at a
/// temporary one while they run, and none should see another's. Each suite also runs on the main actor, the way
/// XCTest ran them.
@Suite(.serialized) enum ListyUnitTests {}
