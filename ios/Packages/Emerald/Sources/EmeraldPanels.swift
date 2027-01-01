import UIKit

// The cartridge owns navigation. Only the decoder which currently recognizes
// a complete screen can route a tap. Always clear its pending commands when
// leaving that screen, including on pause or a switch to original presentation.
private protocol CartridgePanel: AnyObject {
  var visible: Bool { get }
  func sample()
  func reset()
  func input(_ pad: Pad) -> Pad
}


@MainActor private protocol PanelView: UIView {
  associatedtype Model: CartridgePanel
  func arrange(_ layout: Layout, available: CGRect)
  func update(_ model: Model?)
}


extension Braille: CartridgePanel {}
extension BrailleHUD: PanelView {}
extension Diploma: CartridgePanel {}
extension DiplomaHUD: PanelView {}
extension Healing: CartridgePanel { var visible: Bool { page != nil } }
extension HealingHUD: PanelView {}
extension BootService: CartridgePanel {}
extension BootServiceHUD: PanelView {}
extension BerryUpdate: CartridgePanel {}
extension BerryUpdateHUD: PanelView {}
extension MysteryGift: CartridgePanel {}
extension MysteryGiftHUD: PanelView {}
extension Verdanturf: CartridgePanel {}
extension VerdanturfHUD: PanelView {}
extension SavePrompt: CartridgePanel {}
extension SavePromptHUD: PanelView {}
extension Evolution: CartridgePanel {}
extension EvolutionHUD: PanelView {}
extension NPCTrade: CartridgePanel {}
extension NPCTradeHUD: PanelView {}
extension HallOfFame: CartridgePanel {}
extension HallHUD: PanelView {}
extension HallReplay: CartridgePanel { var visible: Bool { page != nil } }
extension HallReplayHUD: PanelView {}
extension ContestResults: CartridgePanel { var visible: Bool { page != nil } }
extension ContestResultsHUD: PanelView {}
extension DexSearch: CartridgePanel { var visible: Bool { page != nil } }
extension DexSearchHUD: PanelView {}
extension DexViewer: CartridgePanel {}
extension DexViewerHUD: PanelView {}
extension SellMenu: CartridgePanel { var visible: Bool { page != nil } }
extension SellMenuHUD: PanelView {}
extension MoveDeleter: CartridgePanel {}
extension MoveDeleterHUD: PanelView {}
extension LearnMove: CartridgePanel { var visible: Bool { page != nil } }
extension LearnMoveHUD: PanelView {}
extension HitResult: CartridgePanel { var visible: Bool { page != nil } }
extension HitResultHUD: PanelView {}
extension ConditionFX: CartridgePanel { var visible: Bool { page != nil } }
extension ConditionFXHUD: PanelView {}
extension MatchCall: CartridgePanel { var visible: Bool { page != nil } }
extension MatchCallHUD: PanelView {}
extension Berry: CartridgePanel { var visible: Bool { page != nil } }
extension BerryHUD: PanelView {}
extension BerryCase: CartridgePanel { var visible: Bool { page != nil } }
extension BerryCaseHUD: PanelView {}
extension BerryBlender: CartridgePanel { var visible: Bool { page != nil } }
extension BerryBlenderHUD: PanelView {}
extension Feeding: CartridgePanel { var visible: Bool { page != nil } }
extension FeedingHUD: PanelView {}
extension Factory: CartridgePanel { var visible: Bool { page != nil } }
extension FactoryHUD: PanelView {}
extension Decorations: CartridgePanel { var visible: Bool { page != nil } }
extension DecorationHUD: PanelView {}
extension ContestAppeal: CartridgePanel { var visible: Bool { page != nil } }
extension ContestAppealHUD: PanelView {}
extension DayCare: CartridgePanel { var visible: Bool { page != nil } }
extension DayCareHUD: PanelView {}
extension ContestEntry: CartridgePanel {}
extension ContestEntryHUD: PanelView {}
extension Hatch: CartridgePanel { var visible: Bool { page != nil } }
extension HatchHUD: PanelView {}
extension GameCorner: CartridgePanel { var visible: Bool { page != nil } }
extension GameCornerHUD: PanelView {}
extension PowderJar: CartridgePanel { var visible: Bool { page != nil } }
extension PowderJarHUD: PanelView {}
extension GlassWorkshop: CartridgePanel { var visible: Bool { page != nil } }
extension GlassWorkshopHUD: PanelView {}
extension StoreLift: CartridgePanel { var visible: Bool { page != nil } }
extension StoreLiftHUD: PanelView {}
extension SlotMachine: CartridgePanel { var visible: Bool { page != nil } }
extension SlotMachineHUD: PanelView {}
extension Roulette: CartridgePanel { var visible: Bool { page != nil } }
extension RouletteHUD: PanelView {}
extension Lottery: CartridgePanel { var visible: Bool { page != nil } }
extension LotteryHUD: PanelView {}
extension DexEntry: CartridgePanel {}
extension DexEntryHUD: PanelView {}
extension MuseumDesk: CartridgePanel {}
extension MuseumDeskHUD: PanelView {}
extension NavPages: CartridgePanel { var visible: Bool { page != nil } }
extension NavPagesHUD: PanelView {}
extension TunnelPrompt: CartridgePanel { var visible: Bool { page != nil } }
extension TunnelHUD: PanelView {}
extension FrontierPass: CartridgePanel {}
extension FrontierPassHUD: PanelView {}
extension Dome: CartridgePanel { var visible: Bool { page != nil } }
extension DomeHUD: PanelView {}
extension TrainerHill: CartridgePanel { var visible: Bool { page != nil } }
extension TrainerHillHUD: PanelView {}
extension FrontierRecords: CartridgePanel { var visible: Bool { page != nil } }
extension FrontierRecordsHUD: PanelView {}
extension FlyMap: CartridgePanel { var visible: Bool { page != nil } }
extension FlyHUD: PanelView {}
extension MailPreview: CartridgePanel { var visible: Bool { page != nil } }
extension MailPreviewHUD: PanelView {}
extension ContestGallery: CartridgePanel { var visible: Bool { page != nil } }
extension ContestGalleryHUD: PanelView {}
extension ContestPainting: CartridgePanel { var visible: Bool { page != nil } }
extension ContestPaintingHUD: PanelView {}
extension PCItems: CartridgePanel { var visible: Bool { page != nil } }
extension PCItemsHUD: PanelView {}
extension EasyChat: CartridgePanel { var visible: Bool { page != nil } }
extension EasyChatHUD: PanelView {}
extension MauvilleMan: CartridgePanel {}
extension MauvilleManHUD: PanelView {}
extension PartnerSelect: CartridgePanel {}
extension PartnerSelectHUD: PanelView {}
final class EmeraldPanels {
  // One registration owns both halves. A screen cannot be drawn without its
  // decoder or claim input without a corresponding view.
  private struct Binding {
    let model: () -> any CartridgePanel
    let makeView: @MainActor () -> any PanelView
    init<H: PanelView>(_ model: @escaping () -> H.Model, _ view: @escaping @MainActor () -> H) {
      self.model = model
      self.makeView = view
    }
  }

  private static let registry: [Binding] = [
    Binding({ HallOfFame() }, { HallHUD() }),
    Binding({ HallReplay() }, { HallReplayHUD() }),
    Binding({ Braille() }, { BrailleHUD() }),
    Binding({ Diploma() }, { DiplomaHUD() }),
    Binding({ ContestResults() }, { ContestResultsHUD() }),
    Binding({ PartnerSelect(includeRegistrationTransitions: true) }, { PartnerSelectHUD() }),
    Binding({ TunnelPrompt() }, { TunnelHUD() }),
    Binding({ FrontierPass() }, { FrontierPassHUD() }),
    Binding({ Dome() }, { DomeHUD() }),
    Binding({ TrainerHill() }, { TrainerHillHUD() }),
    Binding({ FrontierRecords() }, { FrontierRecordsHUD() }),
    Binding({ FlyMap() }, { FlyHUD() }),
    Binding({ MailPreview() }, { MailPreviewHUD() }),
    Binding({ ContestGallery() }, { ContestGalleryHUD() }),
    Binding({ ContestPainting() }, { ContestPaintingHUD() }),
    Binding({ PCItems() }, { PCItemsHUD() }),
    Binding({ EasyChat() }, { EasyChatHUD() }),
    Binding({ MauvilleMan() }, { MauvilleManHUD() }),
    Binding({ NavPages() }, { NavPagesHUD() }),
    Binding({ MuseumDesk() }, { MuseumDeskHUD() }),
    Binding({ DexEntry() }, { DexEntryHUD() }),
    Binding({ Berry() }, { BerryHUD() }),
    Binding({ BerryCase() }, { BerryCaseHUD() }),
    Binding({ BerryBlender() }, { BerryBlenderHUD() }),
    Binding({ Feeding() }, { FeedingHUD() }),
    Binding({ Factory() }, { FactoryHUD() }),
    Binding({ Decorations() }, { DecorationHUD() }),
    Binding({ ContestAppeal() }, { ContestAppealHUD() }),
    Binding({ DayCare() }, { DayCareHUD() }),
    Binding({ ContestEntry() }, { ContestEntryHUD() }),
    Binding({ Hatch() }, { HatchHUD() }),
    Binding({ GameCorner() }, { GameCornerHUD() }),
    Binding({ PowderJar() }, { PowderJarHUD() }),
    Binding({ GlassWorkshop() }, { GlassWorkshopHUD() }),
    Binding({ StoreLift() }, { StoreLiftHUD() }),
    Binding({ SlotMachine() }, { SlotMachineHUD() }),
    Binding({ Roulette() }, { RouletteHUD() }),
    Binding({ Lottery() }, { LotteryHUD() }),
    Binding({ MatchCall() }, { MatchCallHUD() }),
    Binding({ ConditionFX() }, { ConditionFXHUD() }),
    Binding({ HitResult() }, { HitResultHUD() }),
    Binding({ MoveDeleter() }, { MoveDeleterHUD() }),
    Binding({ LearnMove() }, { LearnMoveHUD() }),
    Binding({ SellMenu() }, { SellMenuHUD() }),
    Binding({ DexViewer() }, { DexViewerHUD() }),
    Binding({ DexSearch() }, { DexSearchHUD() }),
    Binding({ Evolution() }, { EvolutionHUD() }),
    Binding({ NPCTrade() }, { NPCTradeHUD() }),
    Binding({ BootService() }, { BootServiceHUD() }),
    Binding({ BerryUpdate() }, { BerryUpdateHUD() }),
    Binding({ MysteryGift() }, { MysteryGiftHUD() }),
    Binding({ Verdanturf() }, { VerdanturfHUD() }),
    Binding({ SavePrompt() }, { SavePromptHUD() }),
    Binding({ Healing() }, { HealingHUD() }),
  ]
  private let panels = registry.map { $0.model() }
  private var owner: (any CartridgePanel)?
  var visible: Bool { owner != nil }
  // Compare only stable navigation state. A printer, animation or timer
  // may update while a finger is down without changing the highlighted row.
  enum MenuCursor: Equatable {
    case sell(SellPage), save(SavePage), hold(ObjectIdentifier, Int)
    case panel(ObjectIdentifier, String)
  }

  var menuCursor: MenuCursor? {
    guard let owner else { return nil }
    func cursor(_ key: String) -> MenuCursor { .panel(ObjectIdentifier(owner), key) }
    switch owner {
    case let m as SellMenu:
      guard let p = m.page, p.ready, !p.talking,
        p.mode == SellBrowse || p.mode == SellQuantity || p.mode == SellConfirm else { return nil }
      return .sell(p)
    case let m as SavePrompt:
      guard let p = m.page, p.choice >= 0 else { return nil }
      return .save(p)
    case let m as PCItems:
      guard let p = m.page, p.ready, p.browsing || p.mode == PCQuantity || p.mode == PCConfirm
      else { return nil }
      if p.mode == PCConfirm { return .hold(ObjectIdentifier(owner), p.choice) }
      return cursor("\(p.mode)/\(p.operation)/\(p.pocket)/\(p.cursor)/\(p.quantity)/\(p.choice)/\(p.revision)")
    case let m as NavPages:
      guard let p = m.page, p.ready, !p.closing else { return nil }
      return cursor("\(p.kind)/\(p.cursor)/\(p.member)/\(p.selected)/\(p.category)")
    case let m as DexSearch:
      guard let p = m.state, p.ready else { return nil }
      return cursor("\(p.mode)/\(p.tab)/\(p.field)/\(p.cursor)/\(p.menu)")
    case let m as DexViewer:
      guard let p = m.state, p.ready, !p.leaving else { return nil }
      return cursor("\(p.species)/\(p.size)/\(p.cry)")
    case let m as FlyMap:
      guard let p = m.page, p.ready, !p.moving, p.phase == FlyPicking else { return nil }
      return cursor("\(p.cursor)")
    case let m as BerryCase:
      guard m.ready, let p = m.page, p.message.isEmpty || p.action >= 0 else { return nil }
      return cursor("\(p.mode)/\(p.cursor)/\(p.action)/\(p.source)")
    case let m as Feeding:
      guard let p = m.page else { return nil }
      switch p.mode {
      case .pick, .confirm: return cursor("\(p.mode)/\(p.index)")
      default: return nil
      }
    case let m as PartnerSelect:
      guard let p = m.page, !p.departing else { return nil }
      return cursor("\(p.phase)/\(p.slot)/\(p.cursor)")
    case let m as LearnMove:
      guard let p = m.page, p.ready, p.mode != LearnMessage else { return nil }
      return cursor("\(p.mode)/\(p.slot)/\(p.cursor)/\(p.candidate)")
    case let m as EasyChat:
      guard m.ready, let p = m.page else { return nil }
      return cursor("\(p.kind)/\(p.mode)/\(p.slot)/\(p.action)/\(p.top)/\(p.cursor)/\(p.choice)")
    case let m as MatchCall:
      guard let p = m.page, p.ready, !p.waiting, !p.closing, !p.ringing else { return nil }
      return cursor("\(p.mode)/\(p.cursor)")
    case let m as Dome:
      guard let p = m.page, p.state.ready else { return nil }
      return cursor("\(p.state.round)/\(p.state.card)/\(p.focus)")
    case let m as FrontierPass:
      guard let p = m.page, p.ready, !p.closing else { return nil }
      return cursor("\(p.map)/\(p.focus)/\(p.row)")
    case let m as ContestGallery:
      guard let p = m.page, p.state.ready, p.state.choice >= 0 else { return nil }
      return cursor("\(p.state.category)/\(p.state.choice)")
    case let m as HallReplay:
      guard let p = m.page, p.state.ready else { return nil }
      return cursor("\(p.state.page)/\(p.state.cursor)")
    case let m as MoveDeleter:
      guard let p = m.page, p.ready, !m.loading else { return nil }
      return cursor("\(p.slot)/\(p.cursor)/\(p.contest)")
    case let m as FrontierRecords:
      guard let p = m.page, p.ready else { return nil }
      return cursor("\(p.category)/\(p.openLevel)")
    case let m as Verdanturf:
      if let p = m.save.page { return p.choice >= 0 ? .save(p) : nil }
      if let p = m.dialogue.page, p.choice >= 0 { return cursor("dialogue/\(p.choice)/\(p.text)") }
      return m.cursor >= 0 ? cursor("topic/\(m.cursor)") : nil
    case let m as MysteryGift:
      guard let p = m.page, p.state.ready, p.state.count > 0 else { return nil }
      return cursor("\(p.state.cursor)/\(p.state.count)")
    case let m as BootService:
      guard let p = m.page, p.state.ready, p.editing || p.erasing else { return nil }
      if p.erasing || p.cursor == 5 { return .hold(ObjectIdentifier(owner), p.cursor) }
      return cursor("\(p.cursor)")
    case let m as DayCare:
      guard let p = m.page, m.ready else { return nil }
      return cursor("\(p.cursor)")
    case let m as StoreLift:
      guard let p = m.page, p.cursor >= 0 else { return nil }
      return cursor("\(p.origin)/\(p.cursor)")
    case let m as TunnelPrompt:
      guard let p = m.page else { return nil }
      return cursor("\(p.slot)/\(p.cursor)/\(p.prompt)")
    case let m as GameCorner:
      guard let p = m.page, p.ready, p.mode != CornerNotice else { return nil }
      return cursor("\(p.mode)/\(p.cursor)")
    case let m as GlassWorkshop:
      guard let p = m.page, p.ready, p.cursor >= 0 else { return nil }
      return cursor("\(p.cursor)")
    case let m as MuseumDesk:
      guard let p = m.page, p.choice >= 0 else { return nil }
      return cursor("\(p.choice)/\(p.message)")
    case let m as Factory:
      guard let p = m.page, p.ready else { return nil }
      return cursor("\(p.mode)/\(p.slot)/\(p.cursor)")
    case let m as MauvilleMan:
      guard let p = m.page, p.ready, !p.performing else { return nil }
      return cursor("\(p.mode)/\(p.cursor)")
    case let m as PowderJar:
      guard let p = m.page, p.ready, p.cursor >= 0 else { return nil }
      return cursor("\(p.mode)/\(p.list)/\(p.cursor)")
    case let m as Decorations:
      guard let p = m.page, p.ready else { return nil }
      return cursor("\(p.mode)/\(p.cursor)")
    case let m as ContestEntry:
      guard let p = m.page, p.menu, !p.fading else { return nil }
      return cursor("\(p.phase)/\(p.cursor)")
    case let m as ContestAppeal:
      guard let p = m.page, p.choosing else { return nil }
      return cursor("\(p.round)/\(p.cursor)")
    case let m as Lottery:
      guard let p = m.page, p.enabled, p.choice >= 0 else { return nil }
      return cursor("\(p.choice)")
    case let m as Hatch:
      guard let p = m.page, p.ready, p.choice >= 0 else { return nil }
      return cursor("\(p.phase)/\(p.choice)")
    case let m as BerryBlender:
      guard let p = m.page, p.ready, p.phase == BlendAgain else { return nil }
      return cursor("\(p.choice)")
    case let m as SlotMachine:
      guard let p = m.page, p.enabled(.yes), p.choice >= 0 else { return nil }
      return cursor("\(p.phase)/\(p.choice)")
    case let m as Roulette:
      guard let p = m.page, p.ready, p.phase == WheelReplay, p.choice >= 0 else { return nil }
      return cursor("\(p.phase)/\(p.choice)")
    case let m as Berry:
      guard let p = m.page, p.ready else { return nil }
      return cursor("\(p.index)/\(p.id)")
    default: return nil
    }
  }

  @MainActor func navigation(in sheets: [UIView]) -> MenuSwipe? {
    guard let owner, let hud = sheets.first(where: { !$0.isHidden }) else { return nil }
    let id = String(describing: ObjectIdentifier(owner))
    switch owner {
    case let m as SellMenu:
      guard let p = m.page, let h = hud as? SellMenuHUD else { return nil }
      if p.mode == SellBrowse { return MenuSwipe("sell\(p.pocket)", p.cursor, count: p.rows.count) }
      if p.mode == SellConfirm { return MenuSwipe("sale\(p.cursor)", p.choice, h.swipeItems) }
    case let m as SavePrompt:
      guard let p = m.page, let h = hud as? SavePromptHUD else { return nil }
      return MenuSwipe("save\(p.mode)", p.choice, h.swipeItems)
    case let m as PCItems:
      if let p = m.page, p.browsing {
        return MenuSwipe("pc\(p.operation)/\(p.pocket)", p.cursor, count: p.rows.count)
      }
    case let m as LearnMove:
      guard let p = m.page, let h = hud as? LearnMoveHUD else { return nil }
      if p.recall { return MenuSwipe("recall", p.cursor, count: p.moves.count) }
      return MenuSwipe("learn\(p.mode)/\(p.slot)", p.cursor,
        p.team ? h.swipeCards : p.question ? h.swipeAnswers : h.swipeItems)
    case let m as MoveDeleter:
      if let p = m.page { return MenuSwipe("delete\(p.slot)", p.cursor, count: p.moves.count + 1) }
    case let m as PartnerSelect:
      guard let p = m.page, let h = hud as? PartnerSelectHUD else { return nil }
      return MenuSwipe("partner\(p.phase)", p.cursor, p.roster ? h.swipeCards : h.swipeItems)
    case let m as BerryCase:
      guard let p = m.page, let h = hud as? BerryCaseHUD else { return nil }
      if p.modal { return MenuSwipe("block\(p.cursor)", p.action, h.swipeItems) }
      return MenuSwipe(id, p.cursor, count: p.blocks.count + 1)
    case let m as Factory:
      guard let p = m.page, let h = hud as? FactoryHUD else { return nil }
      return h.swipeMenu(p)
    case let m as FrontierPass:
      guard let p = m.page, p.map, let h = hud as? FrontierPassHUD else { return nil }
      return MenuSwipe(id, p.row, h.swipeItems)
    case let m as MatchCall:
      guard let p = m.page, !p.rows.isEmpty, let h = hud as? MatchCallHUD else { return nil }
      return MenuSwipe("call\(p.mode)", p.cursor, h.swipeItems)
    case let m as ContestEntry:
      guard let p = m.page, let h = hud as? ContestEntryHUD else { return nil }
      return MenuSwipe("entry\(p.phase)", p.cursor, h.swipeItems)
    case let m as ContestAppeal:
      guard let p = m.page, let h = hud as? ContestAppealHUD else { return nil }
      return MenuSwipe("appeal\(p.round)", p.cursor, h.swipeItems)
    case let m as Decorations:
      guard let p = m.page, let h = hud as? DecorationHUD else { return nil }
      return MenuSwipe("decor\(p.mode)", p.cursor, h.swipeItems)
    case let m as GlassWorkshop:
      guard let p = m.page, let h = hud as? GlassWorkshopHUD else { return nil }
      return MenuSwipe(id, p.cursor, h.swipeItems)
    case let m as StoreLift:
      guard let p = m.page, let h = hud as? StoreLiftHUD else { return nil }
      return MenuSwipe(id, p.cursor, h.swipeItems)
    case let m as GameCorner:
      guard let p = m.page, let h = hud as? GameCornerHUD else { return nil }
      return MenuSwipe("corner\(p.mode)", p.cursor, h.swipeItems)
    case let m as PowderJar:
      guard let p = m.page, let h = hud as? PowderJarHUD else { return nil }
      return MenuSwipe("powder\(p.mode)/\(p.list)", p.cursor, h.swipeItems)
    case let m as DayCare:
      guard let p = m.page, let h = hud as? DayCareHUD else { return nil }
      return MenuSwipe(id, p.cursor, h.swipeItems)
    case let m as MuseumDesk:
      guard let p = m.page, let h = hud as? MuseumDeskHUD else { return nil }
      return MenuSwipe(id, Int(p.choice), h.swipeItems)
    case let m as DexSearch:
      guard let p = m.page, let h = hud as? DexSearchHUD else { return nil }
      switch p.mode {
      case DexOptions: return MenuSwipe("filter\(p.field)", p.choice, h.swipeItems)
      case DexResults: return MenuSwipe("results", p.cursor, count: p.count, route: .paged)
      case DexShortcuts: return MenuSwipe("resultsMenu", p.menu, count: 5)
      default: return nil
      }
    case let m as Feeding:
      guard let p = m.page, let h = hud as? FeedingHUD else { return nil }
      switch p.mode {
      case .pick: return MenuSwipe("feed", p.index, h.swipeItems)
      case .confirm(let i): return MenuSwipe("feedAnswer", i, h.swipeItems)
      default: return nil
      }
    case let m as TunnelPrompt:
      guard let p = m.page, let h = hud as? TunnelHUD else { return nil }
      return MenuSwipe(id, p.cursor, h.swipeItems)
    case let m as Lottery:
      guard let p = m.page, let h = hud as? LotteryHUD else { return nil }
      return MenuSwipe(id, p.choice, h.swipeItems)
    case let m as BerryBlender:
      guard let p = m.page, let h = hud as? BerryBlenderHUD else { return nil }
      return MenuSwipe(id, p.choice, h.swipeItems)
    case let m as Hatch:
      guard let p = m.page, let h = hud as? HatchHUD else { return nil }
      return MenuSwipe(id, p.choice, h.swipeItems)
    case let m as ContestGallery:
      guard let p = m.page else { return nil }
      let frames = Dictionary(uniqueKeysWithValues: p.answers.indices.map { ($0, p.answer($0, in: hud.bounds)) })
      return MenuSwipe(id, Int(p.state.choice), frames: frames)
    case let m as MauvilleMan:
      if let p = m.page { return MenuSwipe("mauville\(p.mode)", p.cursor, count: p.total) }
    case let m as Verdanturf:
      if m.cursor >= 0 { return MenuSwipe("topics", m.cursor, count: m.topics.count) }
    case let m as NavPages:
      if let p = m.page, p.menu || p.listing {
        return MenuSwipe("nav\(p.kind)", p.cursor, count: p.count)
      }
    default: break
    }
    return nil
  }

  var replacesBattleHUD: Bool {
    owner is LearnMove || owner is Evolution || owner is DexEntry || owner is BerryCase
  }

  func reset() {
    for model in panels { model.reset() }
    owner = nil
  }

  func sample() {
    let previous = owner
    owner = nil
    for model in panels {
      model.sample()
      if model.visible {
        owner = model
        break
      }
    }
    if previous !== owner { previous?.reset() }
  }

  func input(_ pad: Pad) -> Pad { owner?.input(pad) ?? pad }

  @MainActor final class Views {
    private let screens = registry.map { $0.makeView() }
    private var clearedField: Bool?
    // A hidden panel still draws itself anew for each new size. All of them together would
    // hold up the first pictures of a flip, so they wait until they are about to be seen.
    private var place: (layout: Layout, available: CGRect)?, late = Set<ObjectIdentifier>()
    func install(in view: UIView) {
      for screen in screens { view.addSubview(screen) }
    }
    func arrange(_ layout: Layout, available: CGRect) {
      clearedField = nil
      place = (layout, available)
      for screen in screens {
        if screen.isHidden { late.insert(ObjectIdentifier(screen)); continue }
        late.remove(ObjectIdentifier(screen))
        screen.arrange(layout, available: available)
      }
    }
    func update(_ session: EmeraldPanels?, field: Bool = false) {
      // A panel losing ownership must receive its final nil update before
      // we can leave the hidden views alone. Explicit resets always run.
      let empty = session?.visible == false
      if empty && clearedField == field { return }
      for screen in screens {
        if let place, screen.shows(session?.owner), late.remove(ObjectIdentifier(screen)) != nil {
          screen.arrange(place.layout, available: place.available)
        }
        (screen as? ContestEntryHUD)?.field = field
        screen.show(session?.owner)
      }
      clearedField = empty && screens.allSatisfy { $0.isHidden } ? field : nil
    }
  }
}

extension PanelView {
  fileprivate func shows(_ owner: (any CartridgePanel)?) -> Bool { owner is Model }
  fileprivate func show(_ owner: (any CartridgePanel)?) {
    update(owner as? Model)
  }
}
