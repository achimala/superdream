"""Run with python3 -B test_names.py on macOS. No cartridge or dataset needed."""
import csv
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

from generate_names import catalog

ROOT = Path(__file__).resolve().parent


class NameCatalog(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)

    def table(self, name, *rows):
        with (self.root / (name + '.csv')).open('w', newline='', encoding='utf-8') as stream:
            csv.writer(stream).writerows(rows)

    def test_multiple_indices_per_item(self):
        self.table('languages', ['id', 'identifier'], [12, 'zh-hans'])
        for kind in ('pokemon_species', 'move'):
            self.table(kind + '_names', [kind + '_id', 'local_language_id', 'name'])
        self.table('item_names', ['item_id', 'local_language_id', 'name'],
                   [17, 12, '道具'], [18, 12, '其他'])
        rows = [(13, 3, 17), (13, 3, 17), (14, 3, 17), (15, 3, 17),
                (15, 3, 18), (16, 4, 17), (14, 4, 18)]
        for order in (rows, rows[::-1]):
            with self.subTest(order=order):
                self.table('item_game_indices', ['game_index', 'generation_id', 'item_id'], *order)
                self.assertEqual(catalog(self.root), {'zh-hans': {'item13': '道具', 'item14': '道具'}})

    def test_lookup(self):
        root = self.root

        self.table('languages', ['id', 'identifier'], [12, 'zh-hans'], [4, 'zh-hant'])
        self.table('item_game_indices', ['game_index', 'generation_id', 'item_id'],
                   [13, 3, 17], [20, 4, 17], [261, 3, 465], [261, 3, 476])
        for kind, entries in [
            ('pokemon_species', [(258, 12, '伙伴'), (258, 4, '夥伴'), (387, 12, 'later')]),
            ('move', [(258, 12, '招式'), (355, 12, 'later')]),
            ('item', [(17, 12, '道具'), (465, 12, 'ambiguous')]),
        ]:
            self.table(kind + '_names', [kind + '_id', 'local_language_id', 'name'], *entries)
        data = catalog(root)
        self.assertEqual(data['zh-hans'], {'species258': '伙伴', 'move258': '招式', 'item13': '道具'})
        swift = root / 'main.swift'
        swift.write_text('enum EmeraldCatalog { static let json = ' +
                         json.dumps(json.dumps(data, ensure_ascii=False), ensure_ascii=False) +
                         ' }\n' + """
import Foundation
let tables = try JSONDecoder().decode([String: [String: String]].self,
                                      from: Data(EmeraldCatalog.json.utf8))
precondition(EmeraldNames.select(tables, preferences: ["zh-TW"]) == tables["zh-hant"])
precondition(EmeraldNames.select(tables, preferences: ["en-US", "zh-CN"]).isEmpty)
precondition(EmeraldNames.select(tables, preferences: ["ru", "zh-SG"]) == tables["zh-hans"])
precondition(EmeraldNames.rescue(283, original: "Partner 3") == "伙伴")
precondition(EmeraldNames.display(.species(258), original: "Partner", nickname: "Save") == "Save")
precondition(EmeraldNames.display(.move(258), original: "Move 1") == "招式")
precondition(EmeraldNames.display(.item(13), original: "Item") == "道具")
precondition(EmeraldNames.display(.item(261), original: "Original") == "Original")
""", encoding='utf-8')
        binary = root / 'names'
        subprocess.run(['swiftc', ROOT / 'Sources/EmeraldNames.swift', swift,
                        '-o', binary], check=True)
        subprocess.run([binary, '-AppleLanguages', '(zh-Hans)'], check=True)


if __name__ == '__main__':
    unittest.main()
