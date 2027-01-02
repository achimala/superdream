"""Exercise the same local autosave store used by the iOS player."""
from pathlib import Path
import subprocess
import tempfile
import unittest


class Autosaves(unittest.TestCase):
    def test_rotation_and_restore(self):
        source = Path(__file__).resolve().parents[1] / "Console/Library/SaveBackup.swift"
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            probe = folder / "main.swift"
            probe.write_text(r"""
import CryptoKit
import Darwin
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let rom = root.appendingPathComponent("game.gba")
let data = Data(repeating: 42, count: 512)
try data.write(to: rom)
let id = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
var store = try SaveBackup(root: root, rom: rom, digest: id, slot: id)
let battery = root.appendingPathComponent(id + ".sav")
let resume = root.appendingPathComponent(id + "-v1.state")
let states = (0...4).map { Data([UInt8($0)]) }
if CommandLine.arguments.last == "recover" {
  try store.recover()
  let restored = try store.inventory()
  precondition(restored.current.battery == SaveBackup.Stamp(data))
  precondition(restored.current.resume == SaveBackup.Stamp(states[0]))
  precondition(restored.records.isEmpty)
  precondition(restored.autosaves.map(\.state) == [states[4], states[3], states[2]])
  exit(0)
}
try data.write(to: battery)
let original = try FileManager.default.attributesOfItem(atPath: battery.path)[.systemFileNumber] as! NSNumber
try states[0].write(to: resume)
let previews = [nil, nil, nil, Data([33]), Data([44])]
for i in 1...4 { try store.storeAutosave(states[i], preview: previews[i]) }
let before = try store.inventory()
precondition(before.autosaves.map(\.state) == [states[4], states[3], states[2]])
precondition(before.autosaves.map(\.preview) == [previews[4], previews[3], nil])
precondition(before.current.resume == SaveBackup.Stamp(states[0]) && before.records.isEmpty)
if CommandLine.arguments.last == "interrupt" {
  // Exit before the normal error handler can roll back the journal.
  store.onStep = { if $0 == .invalidated { _exit(73) } }
}
try store.restoreAutosave(before.autosaves[1], replacing: before.current)
let after = try store.inventory()
precondition(after.current.resume == SaveBackup.Stamp(states[3]))
precondition(after.records.first?.saved == before.current)
let inode = try FileManager.default.attributesOfItem(atPath: battery.path)[.systemFileNumber] as! NSNumber
precondition(original == inode && after.current.battery == SaveBackup.Stamp(data))
do {
  try store.restoreAutosave(before.autosaves[0], replacing: before.current)
  fatalError("accepted stale revision")
} catch SaveBackup.Failure.changed {}
try data.write(to: root.appendingPathComponent("SaveBackups/\(id)/auto-1"))
let damaged = try store.inventory()
precondition(damaged.unreadable == 1 && damaged.autosaves.count == 2)
""")
            subprocess.run(["swiftc", source, probe, "-o", folder / "probe"], check=True)
            exe = folder / "probe"
            subprocess.run([exe], cwd=folder, check=True)
            with tempfile.TemporaryDirectory() as isolated:
                root = Path(isolated)
                interrupted = subprocess.run([exe, "interrupt"], cwd=root)
                self.assertEqual(interrupted.returncode, 73)
                battery, = root.glob("*.sav")
                original = battery.stat().st_ino
                self.assertFalse(list(root.glob("*-v1.state")))
                pending = root / "SaveBackups" / battery.stem / ".pending"
                self.assertTrue(pending.is_dir())
                self.assertFalse((pending / "newBattery").exists())
                subprocess.run([exe, "recover"], cwd=root, check=True)
                self.assertFalse(pending.exists())
                self.assertEqual(battery.stat().st_ino, original)
                self.assertEqual(battery.read_bytes(), bytes([42]) * 512)
                self.assertEqual((root / (battery.stem + "-v1.state")).read_bytes(), bytes([0]))
