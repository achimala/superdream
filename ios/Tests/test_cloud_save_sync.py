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
