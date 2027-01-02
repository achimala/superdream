"""Exercise the real save manager on macOS with synthetic bytes in a temporary folder."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

IOS = Path(__file__).resolve().parents[1]
PROBE = r"""
import Foundation
import CryptoKit

func expect(_ ok: Bool, _ message: String) {
  if !ok { fatalError(message) }
}

func testProfiles() throws {
  let fm = FileManager.default
  let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString, isDirectory: true)
  try fm.createDirectory(at: root, withIntermediateDirectories: false)
  defer { try? fm.removeItem(at: root) }
  let rom = root.appendingPathComponent("fixture.gba")
  let fixture = Data(repeating: 7, count: 1024)
  try fixture.write(to: rom)
  let digest = Insecure.SHA1.hash(data: fixture).map { String(format: "%02x", $0) }.joined()
  let files = PlayerFiles(root: root, digest: digest)
  let suite = "test.players." + UUID().uuidString
  let defaults = UserDefaults(suiteName: suite)!
  defer { defaults.removePersistentDomain(forName: suite) }
  func store(_ url: URL) throws -> SaveBackup {
    try SaveBackup(root: url, rom: rom, digest: digest, slot: digest)
  }
  func seed(_ dir: URL, _ byte: UInt8) throws {
    try Data(repeating: byte, count: 8192).write(to: dir.appendingPathComponent(digest + ".sav"))
    try Data(repeating: byte, count: 1024).write(to: dir.appendingPathComponent(digest + "-v1.state"))
  }
  try seed(root, 11)
  let original = try store(root)
  try original.backup()
  let before = try original.inventory()
  let players = try files.all()
  expect(players.count == 1 && players[0].id == nil, "Missing original")
  expect(try files.lastPlayed(in: defaults) == players[0], "Single player should resume")
  let one = try files.save(name: "Alex", renaming: players[0])
  expect(try files.directory(for: one) == root, "Moved original")
  let two = try files.save(name: "Taylor")
  expect(try files.lastPlayed(in: defaults) == nil, "Guessed a player on upgrade")
  files.remember(two, in: defaults)
  let b = try files.directory(for: two)
  expect(b != root, "Aliased original")
  let second = try store(b)
  let empty = try second.inventory()
  expect(empty.current.battery == nil && empty.current.resume == nil && empty.records.isEmpty, "Inherited progress")
  try seed(b, 22)
  try second.backup()
  let saved = try second.inventory()
  expect(saved.records.count == 1 && saved.current != before.current, "Shared backup history")
  let renamed = try files.save(name: "Sam", renaming: two)
  let reopened = PlayerFiles(root: root, digest: digest)
  expect(try reopened.all() == [one, renamed], "Lost names")
  expect(try reopened.lastPlayed(in: defaults) == renamed, "Rename lost the selected player")
  let otherGame = PlayerFiles(root: root, digest: String(repeating: "1", count: 40))
  expect(try otherGame.lastPlayed(in: defaults) == players[0], "Shared selection across games")
  reopened.remember(one, in: defaults)
  expect(try files.lastPlayed(in: defaults) == one, "Could not return to original player")
  expect(try reopened.directory(for: renamed) == b, "Rename moved progress")
  do { _ = try files.save(name: " sam "); fatalError("Duplicate") }
  catch PlayerFiles.NameError.duplicate {}
  do { _ = try files.save(name: " "); fatalError("Blank name") }
  catch PlayerFiles.NameError.invalid {}
  let third = try files.save(name: "Robin")
  expect(try files.lastPlayed(in: defaults) == one, "Creating a profile changed the selection")
  let c = try files.directory(for: third)
  expect(c != b && c != root, "Shared path")
  try seed(b, 33)
  try second.restore(saved.records[0], replacing: second.inventory().current, includeResume: true)
  expect(try second.inventory().current == saved.current, "Restore failed")
  let after = try original.inventory()
  expect(before.current == after.current && before.records == after.records, "Original changed")
  files.remember(third, in: defaults)
  try fm.removeItem(at: c)
  expect(try reopened.lastPlayed(in: defaults) == nil, "Missing player selected another save")
  do { _ = try files.directory(for: third); fatalError("Missing directory redirected") }
  catch {}
  print("Passed player isolation, rename, restart, backup, restore and missing directory tests.")
}
try testProfiles()
"""


@unittest.skipUnless(sys.platform == "darwin", "The app uses Darwin file APIs")
class PlayerTests(unittest.TestCase):
    def test_player_isolation(self):
        with tempfile.TemporaryDirectory() as path:
            root = Path(path)
            main = root / "main.swift"
            main.write_text(PROBE)
            binary = root / "players"
            subprocess.run(["xcrun", "--sdk", "macosx", "swiftc",
                            IOS / "Console/Library/SaveBackup.swift", main, "-o", binary],
                           check=True)
            subprocess.run([binary], check=True)
