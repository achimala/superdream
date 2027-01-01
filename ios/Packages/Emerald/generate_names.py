"""Write an optional personal Emerald catalog to stdout from local PokéAPI CSVs."""
import argparse
import csv
import json
from collections import defaultdict
from pathlib import Path


def rows(root, name):
    with (root / (name + '.csv')).open(encoding='utf-8-sig', newline='') as stream:
        yield from csv.DictReader(stream)


def catalog(root):
    locales = {row['id']: row['identifier'] for row in rows(root, 'languages')
               if row['identifier'] in ('zh-hans', 'zh-hant', 'ja', 'ko', 'fr', 'de', 'it', 'es')}
    indices = defaultdict(set)
    for row in rows(root, 'item_game_indices'):
        index = int(row['game_index'])
        if row['generation_id'] == '3' and 1 <= index <= 376:
            indices[index].add(int(row['item_id']))
    # Multiple games share Generation III. Keep the cartridge label if ambiguous.
    # One item can still have several distinct, unambiguous game indices.
    items = defaultdict(list)
    for index, ids in indices.items():
        if len(ids) == 1:
            items[next(iter(ids))].append(index)
    result = defaultdict(dict)
    for kind, table, limit in [('species', 'pokemon_species', 386),
                               ('move', 'move', 354), ('item', 'item', 376)]:
        for row in rows(root, table + '_names'):
            locale = locales.get(row['local_language_id'])
            number = int(row[table + '_id'])
            label = row['name'].strip()
            if not locale or not label or not label.isprintable():
                continue
            numbers = items.get(number, ()) if kind == 'item' else (number,)
            for index in numbers:
                if 0 < index <= limit:
                    result[locale][kind + str(index)] = label
    if not result:
        raise ValueError('No supported Emerald names found')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('csv_directory', type=Path)
    data = json.dumps(catalog(parser.parse_args().csv_directory), ensure_ascii=False,
                      sort_keys=True, separators=(',', ':'))
    print('// Personal catalog generated from PokéAPI CSVs. Keep out of source control.')
    print('enum EmeraldCatalog {')
    print('  static let json = ' + json.dumps(data, ensure_ascii=False))
    print('}')
