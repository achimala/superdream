import Foundation

/// Only pass app-authored labels here. Names and dialogue belong to the cartridge.
/// Keep the English key for control identifiers and command dispatch.
enum EmeraldLabels {
  private static let translations = table(for: Locale.preferredLanguages)

  static func text(_ key: String) -> String {
    translations[key] ?? key
  }

  static func table(for preferences: [String]) -> [String: String] {
    for identifier in preferences {
      let language = Locale.Language(identifier: identifier)
      switch language.languageCode?.identifier {
      case "en": return [:]
      case "zh" where language.script?.identifier == "Hans": return simplifiedChinese
      default: continue
      }
    }
    return [:]
  }

  private static let simplifiedChinese = [
    // Movement and field actions
    "Menu": "菜单", "Game library": "游戏库", "Original screen": "原版画面",
    "Registered item": "已登记的道具", "Move": "移动",
    "Drag to walk. Push further to run.": "拖动行走，拖远一些即可奔跑。",
    "Step north": "向上走一步", "Step south": "向下走一步",
    "Step west": "向左走一步", "Step east": "向右走一步", "Check ahead": "调查前方",
    "Check": "调查", "Talk": "对话", "Read": "阅读", "Pick up": "拾取",
    "Open": "打开", "PC": "电脑", "Watch": "观看", "Play": "游玩", "Hop": "跳跃",
    "Plant": "种植", "Water": "浇水", "Pick": "采摘", "Cut": "居合斩",
    "Rock Smash": "碎岩", "Strength": "怪力", "Surf": "冲浪",
    "Waterfall": "攀瀑", "Dive": "潜水", "Surface": "浮出水面",

    // Start menu and bag
    "Pokédex": "宝可梦图鉴", "Pokémon": "宝可梦", "Bag": "背包", "PokéNav": "宝可导航",
    "Save": "保存", "Option": "设置", "Retire": "弃权", "Rest": "休息", "Exit": "退出",
    "Items": "道具", "Poké Balls": "精灵球", "TMs & HMs": "招式学习器",
    "Berries": "树果", "Key Items": "重要物品",
    "Use": "使用", "Toss": "丢弃", "Register": "登记", "Give": "给予",
    "Walk": "步行", "Deselect": "取消登记", "Check Tag": "查看标签",
    "Confirm": "确认", "Show": "出示", "Cancel": "取消", "OK": "确定",
    "Move stack": "移动道具", "Close bag": "关闭背包", "Cancel move": "取消移动",
    "Previous items": "上一页道具", "More items": "更多道具", "Keep the items": "保留道具",
    "Speed up text": "加快文字显示", "You can’t catch a trainer’s Pokémon.": "不能捕捉其他训练家的宝可梦。",

    // Battle commands
    "Fight": "战斗", "Run": "逃跑", "Yes": "是", "No": "否", "Continue": "继续",
    "Choose a partner": "选择伙伴", "Choose a move": "选择招式",
    "Auto move": "自动出招", "Touch and hold to reorder": "长按调整顺序",
  ]
}
