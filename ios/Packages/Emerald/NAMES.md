# Optional Emerald display names

A source checkout uses cartridge labels. For a personal build, supply the
PokéAPI CSV directory containing languages.csv, pokemon_species_names.csv,
move_names.csv, item_names.csv and item_game_indices.csv. The generator
takes local files only. See the [data layout](https://github.com/PokeAPI/pokeapi/tree/master/data/v2/csv)
and [PokéAPI terms and notices](https://github.com/PokeAPI/pokeapi/blob/master/LICENSE.md).
Respect applicable rights to the data and names. Keep generated files private.

From a clean, disposable checkout at the repository root, run the following
before building. The generated file replaces an empty tracked stub. Do not
commit or distribute the generated file or its inventory changes.

```sh
package=ios/Packages/Emerald
mkdir -p .local
python3 -B "$package/generate_names.py" /path/to/csv > .local/catalog.swift &&
  cp .local/catalog.swift "$package/Sources/EmeraldCatalog.swift" &&
  python3 -B tools/check_source.py --refresh
```

At launch, the first available language in iOS preferences wins. Supported
catalogs include Simplified Chinese, Traditional Chinese, Japanese, Korean,
French, German, Italian and Spanish. English selects existing labels.
Missing records retain the original string. No network or CSV parsing is
needed on the device.

This is a display aid for supported Emerald layouts. It does not decode
dialogue, change the ROM, add compatible ROMs or enable screens which the
game reader could not validate. Personal nicknames take priority on the
player's single-battle plate. The bag keeps composite and special rows,
including TM/HM labels. Each Generation III index pointing to a single item is
kept, even if several indices point to the same item. An index pointing to
multiple items falls back to the cartridge label.

The standard iOS test run includes the synthetic CSV and Swift lookup tests.
To run just these tests on macOS, use
`python3 -B -m unittest discover -v ios/Tests -p test_emerald_names.py`.
