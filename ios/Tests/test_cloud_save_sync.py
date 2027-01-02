"""Exercise MIT PlatformKit CloudSaveSync directly on macOS via swiftc."""
from pathlib import Path
import subprocess
import tempfile
import unittest

IOS = Path(__file__).resolve().parents[1]

PROBE = r"""
import Foundation

@main
struct CloudSyncProbe {
  static func fail(_ msg: String) -> Never {
    FileHandle.standardError.write(Data(("FAIL: " + msg + "\n").utf8))
    exit(1)
  }

  static func expect(_ cond: Bool, _ msg: String) {
    if !cond { fail(msg) }
  }

  static func main() {
    let args = CommandLine.arguments
    guard args.count >= 3 else { fail("missing local and remote dir args") }
    let localDir = URL(fileURLWithPath: args[1], isDirectory: true)
    let remoteDir = URL(fileURLWithPath: args[2], isDirectory: true)
    let slot = "deadbeef0123456789abcdef0123456789abcdef"

    // Reset bookmark before test
    CloudSaveSync.shared.disconnect()
    expect(!CloudSaveSync.shared.isConfigured || CloudSaveSync.shared.isAutomaticICloud, "unexpected state after disconnect")

    // Configure folder using temp remoteDir
    do {
      try CloudSaveSync.shared.configureFolder(remoteDir)
    } catch {
      fail("configureFolder failed: \(error)")
    }
    expect(CloudSaveSync.shared.folderName == remoteDir.lastPathComponent, "folderName mismatch")

    // 1. Push local save to empty remote
    let localSav = localDir.appendingPathComponent(slot + ".sav")
    let remoteSav = remoteDir.appendingPathComponent(slot + ".sav")
    try! Data("local-v1".utf8).write(to: localSav)
    let s1 = CloudSaveSync.shared.syncAll(localDir: localDir)
    expect(s1.pushed >= 1, "expected push >= 1, got \(s1.pushed)")
    expect((try? Data(contentsOf: remoteSav)) == Data("local-v1".utf8), "remote should match local-v1")

    // 2. Identical sync should be a no-op
    let stSame = CloudSaveSync.shared.inspectSlot(slot: slot, localDir: localDir)
    expect(stSame.identical, "expected identical slot status")
    let s2 = CloudSaveSync.shared.syncAll(localDir: localDir)
    expect(s2.pulled == 0 && s2.pushed == 0, "expected no-op sync")

    // 3. Newer remote save should be pulled safely
    try! Data("remote-v2".utf8).write(to: remoteSav)
    let future = Date().addingTimeInterval(30)
    try! FileManager.default.setAttributes([.modificationDate: future], ofItemAtPath: remoteSav.path)
    expect(CloudSaveSync.shared.hasNewerRemote(slot: slot, localDir: localDir), "hasNewerRemote should be true")
    let pulled = CloudSaveSync.shared.pullIfNewer(slot: slot, localDir: localDir)
    expect(pulled, "pullIfNewer should return true")
    expect((try? Data(contentsOf: localSav)) == Data("remote-v2".utf8), "local should be updated to remote-v2")

    // 4. Divergent progress: phone has newer battery .sav, cloud has newer Quick Resume
    //    and older battery .sav -> MUST NOT overwrite either side, and MUST preserve both versions.
    let fm = FileManager.default
    let base = Date().addingTimeInterval(100)
    let divSlot = "1111111111111111111111111111111111111111"
    let lDivSav = localDir.appendingPathComponent(divSlot + ".sav")
    let lDivState = localDir.appendingPathComponent(divSlot + "-v1.state")
    let rDivSav = remoteDir.appendingPathComponent(divSlot + ".sav")
    let rDivState = remoteDir.appendingPathComponent(divSlot + "-v1.state")

    try! Data("phone-newer-battery".utf8).write(to: lDivSav)
    try! fm.setAttributes([.modificationDate: base.addingTimeInterval(40)], ofItemAtPath: lDivSav.path)
    try! Data("phone-older-resume".utf8).write(to: lDivState)
    try! fm.setAttributes([.modificationDate: base.addingTimeInterval(10)], ofItemAtPath: lDivState.path)

    try! Data("cloud-older-battery".utf8).write(to: rDivSav)
    try! fm.setAttributes([.modificationDate: base.addingTimeInterval(20)], ofItemAtPath: rDivSav.path)
    try! Data("cloud-newer-resume".utf8).write(to: rDivState)
    try! fm.setAttributes([.modificationDate: base.addingTimeInterval(60)], ofItemAtPath: rDivState.path)

    expect(!CloudSaveSync.shared.hasNewerRemote(slot: divSlot, localDir: localDir),
           "divergent slot must not claim strictly newer remote")
    let sDiv = CloudSaveSync.shared.syncAll(localDir: localDir)
    expect(sDiv.pulled == 0 && sDiv.pushed == 0 && sDiv.conflicts == 1,
           "expected conflict=1 without overwrite, got pulled=\(sDiv.pulled) pushed=\(sDiv.pushed) conflicts=\(sDiv.conflicts)")
    expect((try? Data(contentsOf: lDivSav)) == Data("phone-newer-battery".utf8),
           "phone newer battery save was rolled back!")
    expect((try? Data(contentsOf: lDivState)) == Data("phone-older-resume".utf8),
           "phone resume should stay untouched on divergence")
    expect((try? Data(contentsOf: rDivSav)) == Data("cloud-older-battery".utf8),
           "cloud battery should stay untouched on divergence")
    expect((try? Data(contentsOf: rDivState)) == Data("cloud-newer-resume".utf8),
           "cloud newer resume should stay untouched on divergence")

    let conflictsRoot = localDir.appendingPathComponent("SyncBackups/conflicts", isDirectory: true)
    let conflictDirs = (try? fm.contentsOfDirectory(at: conflictsRoot, includingPropertiesForKeys: nil)) ?? []
    expect(!conflictDirs.isEmpty, "expected preserved conflict snapshot under SyncBackups/conflicts")
    let snap = conflictDirs[0]
    expect((try? Data(contentsOf: snap.appendingPathComponent("local/\(divSlot).sav"))) == Data("phone-newer-battery".utf8),
           "missing preserved local battery save")
    expect((try? Data(contentsOf: snap.appendingPathComponent("remote/\(divSlot)-v1.state"))) == Data("cloud-newer-resume".utf8),
           "missing preserved remote resume state")

    // 5. Failure copying the second file MUST roll back the first file so no torn pair remains.
    let failSlot = "2222222222222222222222222222222222222222"
    let lFailSav = localDir.appendingPathComponent(failSlot + ".sav")
    let lFailState = localDir.appendingPathComponent(failSlot + "-v1.state")
    let rFailSav = remoteDir.appendingPathComponent(failSlot + ".sav")
    let rFailState = remoteDir.appendingPathComponent(failSlot + "-v1.state")

    try! Data("orig-local-sav".utf8).write(to: lFailSav)
    try! fm.setAttributes([.modificationDate: base], ofItemAtPath: lFailSav.path)
    // Make local -v1.state a non-empty directory so atomic write to the second file fails!
    try! fm.createDirectory(at: lFailState, withIntermediateDirectories: true)
    try! Data("blocker".utf8).write(to: lFailState.appendingPathComponent("block"))

    try! Data("new-remote-sav".utf8).write(to: rFailSav)
    try! fm.setAttributes([.modificationDate: base.addingTimeInterval(90)], ofItemAtPath: rFailSav.path)
    try! Data("new-remote-state".utf8).write(to: rFailState)
    try! fm.setAttributes([.modificationDate: base.addingTimeInterval(90)], ofItemAtPath: rFailState.path)

    let failedPull = CloudSaveSync.shared.pullIfNewer(slot: failSlot, localDir: localDir)
    expect(!failedPull, "pullIfNewer must report failure when second file copy fails")
    expect((try? Data(contentsOf: lFailSav)) == Data("orig-local-sav".utf8),
           "first file (.sav) was NOT rolled back after second file copy failure!")

    // Clean up UserDefaults bookmark
    CloudSaveSync.shared.disconnect()
    print("OK")
  }
}
"""


class CloudSaveSyncTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = tempfile.TemporaryDirectory()
        root = Path(cls.work.name)
        probe_src = root / "CloudSyncProbe.swift"
        probe_src.write_text(PROBE, encoding="utf-8")
        cls.probe = root / "cloud_sync_probe"
        subprocess.run(
            [
                "swiftc",
                "-module-cache-path",
                str(root / "modules"),
                str(IOS / "Platform/Engine/CloudSaveSync.swift"),
                str(probe_src),
                "-o",
                str(cls.probe),
            ],
            check=True,
        )

    @classmethod
    def tearDownClass(cls):
        cls.work.cleanup()

    def test_sync_push_noop_and_pull(self):
        with tempfile.TemporaryDirectory() as td:
            local_dir = Path(td) / "local"
            remote_dir = Path(td) / "remote"
            local_dir.mkdir()
            remote_dir.mkdir()
            res = subprocess.run(
                [str(self.probe), str(local_dir), str(remote_dir)],
                text=True,
                capture_output=True,
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertEqual(res.stdout.strip(), "OK")


if __name__ == "__main__":
    unittest.main()
