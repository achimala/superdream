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
    func update(
      _ session: EmeraldPanels?, field: Bool = false,
      retain: ((UIView, @escaping () -> Void) -> Void)? = nil,
      arrive: ((UIView) -> Void)? = nil
    ) {
      // A panel losing ownership must receive its final nil update before
      // we can leave the hidden views alone. Explicit resets always run.
      let owner = session?.owner
      let empty = session?.visible == false
      if empty && clearedField == field { return }
      for screen in screens {
        let showing = screen.shows(owner)
        if showing {
          arrive?(screen)
          if let place, late.remove(ObjectIdentifier(screen)) != nil {
            screen.arrange(place.layout, available: place.available)
          }
        }
        (screen as? ContestEntryHUD)?.field = field
        if showing || screen.isHidden || retain == nil {
          screen.show(owner)
        } else {
          retain?(screen, { screen.show(nil as (any CartridgePanel)?) })
        }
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
