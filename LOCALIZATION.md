# Languages

The library, settings, saves and Enhancements screens can appear in other languages. Simplified and Traditional Chinese are included. Games keep the language of their cartridge. The model browser and the enhanced game itself are still in English.

The app follows the device language. To change it, open **Settings** in the library and choose **Language**.

## Add a language

1. Copy [`zh-Hans.json`](ios/Console/Localization/zh-Hans.json) and name it after the language code, such as `fr.json`.
2. Set `code` and `nativeName`.
3. Translate each value in `ui`. The key is the English text. Keep every `%@`, which stands for a name or a number.
4. To try it without building, choose **Settings → Import language pack (.json)**. A label without a translation stays in English.

Put the file in `ios/Console/Localization` to include it in the app. Packs hold text written for this app, never text taken from a game.

## Use it in code

Wrap a label with `I18n.ui("Done")`. Use `I18n.format("Remove %@", name)` for a label with values. `ios/Tests/test_i18n.py` fails when an included pack lacks a label.
