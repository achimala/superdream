import simd
import Foundation

// Wind-up follows the move script. After damage the visible strike and recovery run at display cadence.
// Keep the follow-through alive when the next announcement arrives early.
struct BattleBeat {
  enum Move: String, CaseIterable {
    case pound, scratch, cut, tackle, leer, growl, absorb
    case glare
    case scaryFace = "scary face"
    case meanLook = "mean look"
    case sweetScent = "sweet scent"
    case featherDance = "featherdance"
    case tickle
    case payDay = "pay day"
    case present
    case eggBomb = "egg bomb"
    case doubleSlap = "double slap"
    case cometPunch = "comet punch"
    case beatUp = "beat up"
    case tailWhip = "tail whip"
    case rockTomb = "rock tomb"
    case rockThrow = "rock throw"
    case barrage, bonemerang
    case boneRush = "bone rush"
    case rockBlast = "rock blast"
    case quickAttack = "quick attack"
    case machPunch = "mach punch"
    case extremeSpeed = "extremespeed"
    case voltTackle = "volt tackle"
    case firePunch = "fire punch"
    case icePunch = "ice punch"
    case thunderPunch = "thunderpunch"
    case blazeKick = "blaze kick"
    case meteorMash = "meteor mash"
    case dynamicPunch = "dynamicpunch"
    case slash
    case metalClaw = "metal claw"
    case crossChop = "cross chop"
    case hyperFang = "hyper fang"
    case superFang = "super fang"
    case poisonFang = "poison fang"
    case viceGrip = "vicegrip"
    case guillotine
    case clamp
    case crabhammer
    case jumpKick = "jump kick"
    case hiJumpKick = "hi jump kick"
    case bounce
    case slam
    case submission
    case seismicToss = "seismic toss"
    case boneClub = "bone club"
    case dizzyPunch = "dizzy punch"
    case needleArm = "needle arm"
    case takeDown = "take down"
    case thrash
    case rage
    case skullBash = "skull bash"
    case thief
    case returnHit = "return"
    case frustration
    case covet
    case lick
    case constrict
    case smellingSalt = "smellingsalt"
    case struggle
    case reversal
    case revenge
    case endeavor
    case superpower
    case hornAttack = "horn attack"
    case hornDrill = "horn drill"
    case drillPeck = "drill peck"
    case megahorn
    case megaPunch = "mega punch"
    case megaKick = "mega kick"
    case rollingKick = "rolling kick"
    case stringShot = "string shot"
    case defenseCurl = "defense curl"
    case sandAttack = "sand-attack"
    case mudShot = "mud shot"
    case sandTomb = "sand tomb"
    case leechSeed = "leech seed"
    case stunSpore = "stun spore"
    case spikes
    case leechLife = "leech life"
    case mudSport = "mud sport"
    case harden, howl, block
    case recover
    case rest
    case twister
    case uproar
    case perishSong = "perish song"
    case dragonClaw = "dragon claw"
    case dragonDance = "dragon dance"
    case outrage = "outrage"
    case doubleEdge = "double edge"
    case swordsDance = "swords dance"
    case falseSwipe = "false swipe"
    case substitute = "substitute"
    case counter = "counter"
    case hydroCannon = "hydro cannon"
    case swift
    case dive
    case waterfall
    case shadowBall = "shadow ball"
    case astonish
    case flamethrower
    case fireSpin = "fire spin"
    case thunder
    case shockWave = "shock wave"
    case waterSpout = "water spout"
    case muddyWater = "muddy water"
    case sheerCold = "sheer cold"
    case hail
    case hydroPump = "hydro pump"
    case surf
    case calmMind = "calm mind"
    case meditate
    case metronome, assist
    case naturePower = "nature power"
    case solarBeam = "solar beam"
    case hyperBeam = "hyper beam"
    case iceBeam = "ice beam"
    case blizzard
    case rainDance = "rain dance"
    case sunnyDay = "sunny day"
    case confuseRay = "confuse ray"
    case hypnosis
    case kinesis, nightmare, spite
    case cosmicPower = "cosmic power"
    case rapidSpin = "rapid spin"
    case lightScreen = "light screen"
    case reflect
    case psychic
    case futureSight = "future sight"
    case nightShade = "night shade"
    case dreamEater = "dream eater"
    case doomDesire = "doom desire"
    case protect
    case flail
    case weatherBall = "weather ball"
    case waterPulse = "water pulse"
    case yawn
    case poisonPowder = "poisonpowder"
    case sleepPowder = "sleep powder"
    case spore
    case amnesia
    case rockSlide = "rock slide"
    case sandstorm
    case earthquake
    case fissure
    case ancientPower = "ancientpower"
    case magnitude
    case sacredFire = "sacred fire"
    case fireBlast = "fire blast"
    case flameWheel = "flame wheel"
    case fly
    case dragonBreath = "dragon breath"
    case wingAttack = "wing attack"
    case aerialAce = "aerial ace"
    case megaDrain = "mega drain"
    case gigaDrain = "giga drain"
    case facade
    case headbutt
    case rollout
    case powderSnow = "powder snow"
    case icyWind = "icy wind"
    case iceBall = "ice ball"
    case eruption
    case heatWave = "heat wave"
    case overheat
    case sonicBoom = "sonic boom"
    case supersonic
    case dig
    case strength
    case leafBlade = "leaf blade"
    case karateChop = "karate chop"
    case screech
    case whirlwind, smokescreen
    case cottonSpore = "cotton spore"
    case roar
    case thunderbolt
    case thunderWave = "thunder wave"
    case thunderShock = "thunder shock"
    case spark
    case tripleKick = "triple kick"
    case icicleSpear = "icicle spear"
    case lowKick = "low kick"
    case vitalThrow = "vital throw"
    case armThrust = "arm thrust"
    case rockSmash = "rock smash"
    case focusPunch = "focus punch"
    case bulkUp = "bulk up"
    case furyCutter = "fury cutter"
    case pursuit
    case mudSlap = "mud-slap"
    case bulletSeed = "bullet seed"
    case doubleKick = "double kick"
    case bide
    case gust, aeroblast
    case peck
    case focusEnergy = "focus energy"
    case confusion
    case waterGun = "water gun"
    case ember
    case furyAttack = "fury attack"
    case twineedle
    case pinMissile = "pin missile"
    case spikeCannon = "spike cannon"
    case poisonSting = "poison sting"
    case bite, crunch
    case doubleTeam = "double team"
    case agility
    case smog, sludge
    case razorLeaf = "razor leaf"
    case vineWhip = "vine whip"
    case willOWisp = "will o wisp"
    case dragonRage = "dragon rage"
    case whirlpool
    case bubble, octazooka, acid
    case bubbleBeam = "bubble beam"
    case wrap, bind, charge
    case explosion
    case selfDestruct = "self destruct"
    case toxic
    case sludgeBomb = "sludge bomb"
    case skyAttack = "sky attack"
    case knockOff = "knock off"
    case flash
    case magicalLeaf = "magical leaf"
    case attract
    case lovelyKiss = "lovely kiss"
    case sweetKiss = "sweet kiss"
    case charm
    case fakeTears = "fake tears"
    case taunt
    case swagger, encore, torment, flatter
    case fakeOut = "fake out"
    case faintAttack = "faint attack"
    case brickBreak = "brick break"
    case skyUppercut = "sky uppercut"
    case blastBurn = "blast burn"
    case airCutter = "air cutter"
    case razorWind = "razor wind"
    case petalDance = "petal dance"
    case silverWind = "silver wind"
    case steelWing = "steel wing"
    case shadowPunch = "shadow punch"
    case curse
    case frenzyPlant = "frenzy plant"
    case stomp
    case bodySlam = "body slam"
    case healBell = "heal bell"
    case refresh
    case painSplit = "pain split"
    case mimic, transform, sketch
    case mirrorMove = "mirror move"
    case skillSwap = "skill swap"
    case trick, snatch
    case rolePlay = "role play"
    case snore
    case sleepTalk = "sleep talk"
    case detect
    case endure
    case ironTail = "iron tail"
    case poisonTail = "poison tail"
    case morningSun = "morning sun"
    case moonlight
    case stockpile
    case spitUp = "spit up"
    case swallow
    case crushClaw = "crush claw"
    case furySwipes = "fury swipes"
    case psychoBoost = "psycho boost"
    case psybeam
    case psywave
    case mirrorCoat = "mirror coat"
    case lusterPurge = "luster purge"
    case mistBall = "mist ball"
    case extrasensory
    case safeguard
    case magicCoat = "magic coat"
    case barrier
    case mist
    case haze
    case waterSport = "water sport"
    case withdraw
    case acidArmor = "acid armor"
    case ironDefense = "iron defense"
    case sharpen
    case softboiled
    case milkDrink = "milk drink"
    case slackOff = "slack off"
    case wish
    case teleport
    case minimize
    case splash
    case batonPass = "baton pass"
    case conversion
    case conversion2 = "conversion 2"
    case psychUp = "psych up"
    case camouflage
    case recycle
    case followMe = "follow me"
    case helpingHand = "helping hand"
    case bellyDrum = "belly drum"
    case tailGlow = "tail glow"
    case destinyBond = "destiny bond"
    case grudge
    case imprison
    case growth, ingrain, synthesis, aromatherapy
    case auroraBeam = "aurora beam"
    case triAttack = "tri attack"
    case signalBeam = "signal beam"
    case sing
    case grassWhistle = "grasswhistle"
    case hyperVoice = "hyper voice"
    case metalSound = "metal sound"
    case zapCannon = "zap cannon"
    case hiddenPower = "hidden power"
    case secretPower = "secret power"
    case disable
    case poisonGas = "poison gas"
    case spiderWeb = "spider web"
    case mindReader = "mind reader"
    case foresight
    case lockOn = "lock-on"
    case odorSleuth = "odor sleuth"
    case memento
    case teeterDance = "teeter dance"

    // Emerald move IDs are one-based. Keep this order independent of the
    // grouping of performances above and of cartridge label spelling.
    static func cartridge(_ id: Int32) -> Move? {
      guard id > 0, id <= byID.count else { return nil }
      return byID[Int(id) - 1]
    }
    private static let byID: [Move] = [
      .pound, .karateChop, .doubleSlap, .cometPunch, .megaPunch,  // 1
      .payDay, .firePunch, .icePunch, .thunderPunch, .scratch,  // 6
      .viceGrip, .guillotine, .razorWind, .swordsDance, .cut,  // 11
      .gust, .wingAttack, .whirlwind, .fly, .bind,  // 16
      .slam, .vineWhip, .stomp, .doubleKick, .megaKick,  // 21
      .jumpKick, .rollingKick, .sandAttack, .headbutt, .hornAttack,  // 26
      .furyAttack, .hornDrill, .tackle, .bodySlam, .wrap,  // 31
      .takeDown, .thrash, .doubleEdge, .tailWhip, .poisonSting,  // 36
      .twineedle, .pinMissile, .leer, .bite, .growl,  // 41
      .roar, .sing, .supersonic, .sonicBoom, .disable,  // 46
      .acid, .ember, .flamethrower, .mist, .waterGun,  // 51
      .hydroPump, .surf, .iceBeam, .blizzard, .psybeam,  // 56
      .bubbleBeam, .auroraBeam, .hyperBeam, .peck, .drillPeck,  // 61
      .submission, .lowKick, .counter, .seismicToss, .strength,  // 66
      .absorb, .megaDrain, .leechSeed, .growth, .razorLeaf,  // 71
      .solarBeam, .poisonPowder, .stunSpore, .sleepPowder, .petalDance,  // 76
      .stringShot, .dragonRage, .fireSpin, .thunderShock, .thunderbolt,  // 81
      .thunderWave, .thunder, .rockThrow, .earthquake, .fissure,  // 86
      .dig, .toxic, .confusion, .psychic, .hypnosis,  // 91
      .meditate, .agility, .quickAttack, .rage, .teleport,  // 96
      .nightShade, .mimic, .screech, .doubleTeam, .recover,  // 101
      .harden, .minimize, .smokescreen, .confuseRay, .withdraw,  // 106
      .defenseCurl, .barrier, .lightScreen, .haze, .reflect,  // 111
      .focusEnergy, .bide, .metronome, .mirrorMove, .selfDestruct,  // 116
      .eggBomb, .lick, .smog, .sludge, .boneClub,  // 121
      .fireBlast, .waterfall, .clamp, .swift, .skullBash,  // 126
      .spikeCannon, .constrict, .amnesia, .kinesis, .softboiled,  // 131
      .hiJumpKick, .glare, .dreamEater, .poisonGas, .barrage,  // 136
      .leechLife, .lovelyKiss, .skyAttack, .transform, .bubble,  // 141
      .dizzyPunch, .spore, .flash, .psywave, .splash,  // 146
      .acidArmor, .crabhammer, .explosion, .furySwipes, .bonemerang,  // 151
      .rest, .rockSlide, .hyperFang, .sharpen, .conversion,  // 156
      .triAttack, .superFang, .slash, .substitute, .struggle,  // 161
      .sketch, .tripleKick, .thief, .spiderWeb, .mindReader,  // 166
      .nightmare, .flameWheel, .snore, .curse, .flail,  // 171
      .conversion2, .aeroblast, .cottonSpore, .reversal, .spite,  // 176
      .powderSnow, .protect, .machPunch, .scaryFace, .faintAttack,  // 181
      .sweetKiss, .bellyDrum, .sludgeBomb, .mudSlap, .octazooka,  // 186
      .spikes, .zapCannon, .foresight, .destinyBond, .perishSong,  // 191
      .icyWind, .detect, .boneRush, .lockOn, .outrage,  // 196
      .sandstorm, .gigaDrain, .endure, .charm, .rollout,  // 201
      .falseSwipe, .swagger, .milkDrink, .spark, .furyCutter,  // 206
      .steelWing, .meanLook, .attract, .sleepTalk, .healBell,  // 211
      .returnHit, .present, .frustration, .safeguard, .painSplit,  // 216
      .sacredFire, .magnitude, .dynamicPunch, .megahorn, .dragonBreath,  // 221
      .batonPass, .encore, .pursuit, .rapidSpin, .sweetScent,  // 226
      .ironTail, .metalClaw, .vitalThrow, .morningSun, .synthesis,  // 231
      .moonlight, .hiddenPower, .crossChop, .twister, .rainDance,  // 236
      .sunnyDay, .crunch, .mirrorCoat, .psychUp, .extremeSpeed,  // 241
      .ancientPower, .shadowBall, .futureSight, .rockSmash, .whirlpool,  // 246
      .beatUp, .fakeOut, .uproar, .stockpile, .spitUp,  // 251
      .swallow, .heatWave, .hail, .torment, .flatter,  // 256
      .willOWisp, .memento, .facade, .focusPunch, .smellingSalt,  // 261
      .followMe, .naturePower, .charge, .taunt, .helpingHand,  // 266
      .trick, .rolePlay, .wish, .assist, .ingrain,  // 271
      .superpower, .magicCoat, .recycle, .revenge, .brickBreak,  // 276
      .yawn, .knockOff, .endeavor, .eruption, .skillSwap,  // 281
      .imprison, .refresh, .grudge, .snatch, .secretPower,  // 286
      .dive, .armThrust, .camouflage, .tailGlow, .lusterPurge,  // 291
      .mistBall, .featherDance, .teeterDance, .blazeKick, .mudSport,  // 296
      .iceBall, .needleArm, .slackOff, .hyperVoice, .poisonFang,  // 301
      .crushClaw, .blastBurn, .hydroCannon, .meteorMash, .astonish,  // 306
      .weatherBall, .aromatherapy, .fakeTears, .airCutter, .overheat,  // 311
      .odorSleuth, .rockTomb, .silverWind, .metalSound, .grassWhistle,  // 316
      .tickle, .cosmicPower, .waterSpout, .signalBeam, .shadowPunch,  // 321
      .extrasensory, .skyUppercut, .sandTomb, .sheerCold, .muddyWater,  // 326
      .bulletSeed, .aerialAce, .icicleSpear, .ironDefense, .block,  // 331
      .howl, .dragonClaw, .frenzyPlant, .bulkUp, .bounce,  // 336
      .mudShot, .poisonTail, .covet, .voltTackle, .magicalLeaf,  // 341
      .waterSport, .calmMind, .leafBlade, .dragonDance, .rockBlast,  // 346
      .shockWave, .waterPulse, .doomDesire, .psychoBoost,  // 351
    ]

    // BPEE compresses long labels into a 12-character field. For example
    // Thunder Shock is printed as THUNDERSHOCK. Preserve caption spelling.
    private static let names: [String: Move] = Dictionary(
      uniqueKeysWithValues: allCases.map { ($0.rawValue.filter { $0.isLetter || $0.isNumber }, $0) })
    static func printed(_ name: Substring) -> Move? {
      let key = name.prefix { $0.isLetter || $0.isNumber || $0.isWhitespace || $0 == "-" }
        .lowercased().filter { $0.isLetter || $0.isNumber }
      return names[key]
    }
  }
  let move: Move
  let side: Float
  var age: Float = 0
  var contact: Float? = nil
  var knockout = false
  var missed = false
  var thicketReleased: Bool?
  var doomCasting = false
  var razorGathering = false
  private var printed = false
  #if !PILOT_ADAPTER
    var trickPockets = (own: true, other: true)
  #endif
  var precedingHits = 0
  var scriptMove: Int32 = 0
  private var scriptAge: Float = 0

  // Frames on screen since the start, for whatever must keep running at
  // display speed while the performance itself is stretched.
  private(set) var live: Float = 0
  private(set) var planned = false
  /// The clock for flicker, drift and other endless motion.
  var running: Float { planned ? live : performanceAge + max(0, contact ?? 0) }
  private var pace: StrikePace?
  // The share of the wait for the cartridge's hit that is over. It runs at
  // display speed, so something always gathers however long the wait is.
  private var progress: Float = 0
  var strain: Float {
    guard planned, !missed, !status else { return 0 }
    return progress * progress * (1 - smooth(contact ?? 0, 0, 11))
  }
  // After the first jolt a last blow may run slower than life, so that the
  // fall meets the end of the cartridge's health bar.
  var tempo: Float = 1
  // Only the fall of a fighter whose health bar took longer than the blow.
  var collapse = false

  // The age at which a performance is fully loaded, and where its release
  // begins. Contact should find it there.
  private var ripe: Float {
    switch move {
    case .absorb: return 222
    case .rockTomb: return 241
    case .rockThrow: return 114
    case .pound, .tackle, .scratch, .cut: return 122
    case .quickAttack, .machPunch: return 144
    // Their last cue, so that nothing is over while the cartridge still winds up.
    case .surf, .aeroblast: return 150
    case .leafBlade: return 172
    case .frenzyPlant: return 166
    case .outrage: return 182
    case .blastBurn: return 194
    default: return 200
    }
  }
  private var knee: Float {
    switch move {
    case .absorb, .rockTomb: return 0
    case .rockThrow, .pound, .tackle, .scratch, .cut: return 48
    case .quickAttack, .machPunch: return 60
    default: return 104
    }
  }
  /// Longer than this and the wind-up would drag. Start it later instead.
  static let patience: Float = 236

  // `due` is the number of frames until the cartridge's own hit. Without it,
  // in the rescue on Route 101, the health edge is the only sign.
  mutating func advanceAnnouncement(currentMove: Int32, due: Float? = nil) {
    live += 1
    scriptAge += 1
    if let due {
      planned = true
      #if !PILOT_ADAPTER
        if doomCasting && holdDoom(currentMove, due) { return }
      #endif
      guard scriptMove != 0, scriptMove == currentMove, !missed, !status else {
        age += 1
        return
      }
      progress = max(progress, live / (live + max(0, due)))
      if pace == nil { pace = StrikePace(age: age, ripe: ripe, due: due) }
      age = pace!.step(age, knee: knee, ripe: ripe, due: due)
      return
    }
    guard !planned, scriptMove != 0, scriptMove == currentMove, !missed, !status,
      move != .rockTomb, move != .rockThrow, move != .absorb, scriptAge <= 480
    else {
      age += 1
      return
    }
    age += 1 - 0.976 * smooth(age, 182, 202)
  }

  mutating func recover() {
    live += 1
    contact = contact.map { $0 + ($0 < 8 ? 1 : tempo) }
  }

  init(move: Move, side: Float, age: Float = 0, contact: Float? = nil, knockout: Bool = false) {
    self.move = move
    doomCasting = move == .doomDesire && contact == nil
    self.side = side
    self.age = age
    self.contact = contact
    self.knockout = knockout
  }

  // The rescue reads the message buffer before printing. Duel starts only
  // after the final glyph. Recover that lead smoothly so the physical strike
  // arrives on the HP write without cutting straight to the loaded pose.
  var performanceAge: Float {
    guard printed else { return age }
    let lead: Float
    switch move {
    case .pound, .tackle, .scratch, .cut: lead = 80
    case .rockTomb: lead = 63
    // StrikePace already takes Quick Attack to 144 at the blink. Adding
    // the printer lead here would park the body at full extension at age 85.
    case .quickAttack where planned && !missed: return age
    case .rockThrow, .quickAttack: lead = 58
    default: return age
    }
    return age + lead * smooth(age, 0, move == .rockTomb ? 183 : 75)
  }
  var status: Bool {
    switch move {
    case .mimic, .mirrorMove, .transform, .sketch: return true
    case .trick, .rolePlay, .snatch: return true
    case .metronome, .naturePower, .assist: return true
    case .lovelyKiss, .sweetKiss, .charm, .fakeTears: return true
    case .mindReader, .foresight, .lockOn, .odorSleuth: return true
    case .swagger, .encore, .torment, .flatter: return true
    case .safeguard, .magicCoat, .barrier: return true
    case .mist, .haze, .waterSport: return true
    case .withdraw, .acidArmor, .ironDefense, .sharpen: return true
    case .softboiled, .milkDrink, .slackOff, .wish: return true
    case .teleport, .minimize, .splash, .batonPass: return true
    case .leechSeed, .stunSpore, .spikes: return true
    case .conversion, .conversion2, .psychUp, .camouflage, .recycle: return true
    case .followMe, .helpingHand, .bellyDrum, .tailGlow: return true
    case .destinyBond, .grudge, .imprison: return true
    case .growth, .ingrain, .synthesis, .aromatherapy: return true
    case .doomDesire: return doomCasting
    case .razorWind: return razorGathering
    case .disable, .poisonGas, .spiderWeb: return true
    case .sing, .grassWhistle, .metalSound: return true
    case .poisonPowder, .sleepPowder, .spore: return true
    case .kinesis, .nightmare, .spite: return true
    case .glare, .scaryFace, .meanLook: return true
    case .memento, .teeterDance: return true
    case .sweetScent, .featherDance, .tickle: return true
    case .perishSong, .tailWhip: return true
    case .doubleTeam, .agility: return true
    case .whirlwind, .smokescreen, .cottonSpore: return true
    case .willOWisp, .charge: return true
    case .leer, .growl, .recover, .rest, .hail, .calmMind, .meditate, .rainDance, .sunnyDay, .confuseRay, .hypnosis, .cosmicPower, .lightScreen, .reflect, .protect, .yawn, .amnesia, .sandstorm, .supersonic, .screech, .roar, .thunderWave, .bulkUp, .focusEnergy, .defenseCurl, .stringShot, .sandAttack, .harden, .howl, .block, .mudSport, .dragonDance, .swordsDance, .substitute, .toxic, .flash, .attract, .taunt, .curse, .healBell, .refresh, .skillSwap:
      return true
    case .sleepTalk, .detect, .endure, .morningSun, .moonlight, .stockpile, .swallow: return true
    default: return false
    }
  }
  var ranged: Bool {
    switch move {
    case .payDay, .present, .eggBomb: return true
    case .beatUp: return true
    case .icicleSpear: return true
    case .hyperVoice: return true
    case .bubble, .octazooka, .acid: return true
    case .uproar: return true
    case .smog, .sludge: return true
    case .razorLeaf, .vineWhip, .dragonRage, .whirlpool, .bubbleBeam: return true
    case .wrap, .bind, .explosion, .selfDestruct: return true
    case .absorb, .rockTomb, .rockThrow: return true
    case .twineedle, .pinMissile, .spikeCannon: return true
    case .barrage, .bonemerang, .rockBlast: return true
    case .poisonSting: return true
    case .waterGun, .ember: return true
    case .confusion: return true
    case .powderSnow, .icyWind: return true
    case .gust, .aeroblast: return true
    case .mudShot, .sandTomb: return true
    case .mudSlap, .bulletSeed: return true
    case .thunderShock: return true
    case .thunderbolt: return true
    case .sonicBoom: return true
    case .eruption, .heatWave: return true
    case .overheat: return true
    case .megaDrain, .gigaDrain: return true
    case .dragonBreath: return true
    case .fireBlast, .sacredFire: return true
    case .fissure, .ancientPower: return true
    case .earthquake, .magnitude: return true
    case .rockSlide, .sandstorm: return true
    case .yawn: return true
    case .zapCannon, .hiddenPower, .secretPower: return true
    case .weatherBall, .waterPulse: return true
    case .nightShade, .dreamEater, .doomDesire: return true
    case .psychic, .futureSight: return true
    case .confuseRay, .hypnosis: return true
    case .auroraBeam, .triAttack, .signalBeam: return true
    case .iceBeam, .blizzard: return true
    case .solarBeam, .hyperBeam: return true
    case .hydroPump, .surf: return true
    case .sheerCold, .hail: return true
    case .waterSpout, .muddyWater: return true
    case .thunder, .shockWave: return true
    case .flamethrower, .fireSpin: return true
    case .shadowBall: return true
    case .twister, .swift: return true
    case .hydroCannon: return true
    case .sludgeBomb, .magicalLeaf: return true
    case .blastBurn, .frenzyPlant: return true
    case .airCutter, .shadowPunch: return true
    case .razorWind, .petalDance, .silverWind: return true
    case .painSplit: return true
    case .snore, .spitUp: return true
    case .psychoBoost: return true
    case .mirrorCoat, .lusterPurge, .mistBall, .extrasensory: return true
    case .psybeam, .psywave: return true
    default: return status
    }
  }
  var targetsSelf: Bool {
    switch move {
    case .snatch: return true
    case .metronome, .naturePower, .assist: return true
    case .razorWind: return razorGathering
    case .safeguard, .magicCoat, .barrier: return true
    case .mist, .haze, .waterSport: return true
    case .withdraw, .acidArmor, .ironDefense, .sharpen: return true
    case .softboiled, .milkDrink, .slackOff, .wish: return true
    case .teleport, .minimize, .splash, .batonPass: return true
    case .conversion, .conversion2, .psychUp, .camouflage, .recycle: return true
    case .followMe, .helpingHand, .bellyDrum, .tailGlow: return true
    case .destinyBond, .grudge, .imprison: return true
    case .growth, .ingrain, .synthesis, .aromatherapy: return true
    case .doubleTeam, .agility: return true
    case .charge: return true
    case .harden, .defenseCurl, .recover, .rest, .calmMind, .meditate, .rainDance, .sunnyDay, .cosmicPower, .lightScreen, .reflect, .protect, .amnesia, .bulkUp, .focusEnergy, .howl, .mudSport, .dragonDance, .swordsDance, .substitute, .healBell, .refresh: return true
    case .sleepTalk, .detect, .endure, .morningSun, .moonlight, .stockpile, .swallow: return true
    default: return false
    }
  }
  var charging: Float { smooth(age, 32, 99) * (1 - smooth(age, 104, 128)) }
  var launch: Float { smooth(performanceAge, 108, 180) }
  // A confirmed hit unlocks the last few frames of the strike. Delay the
  // victim and the spark together so a late ROM result cannot leave actors touching.
  var impact: Float {
    contact.map { $0 - (move == .tackle && side < 0 ? 5 : move == .pound ? 4 : 0) } ?? -1
  }
  var smash: Float { smooth(contact ?? 0, 0, 5) }
  var load: Float { smooth(performanceAge, 24, 79) * (1 - smooth(performanceAge, 92, 112)) }
  var takeoff: Float { min(1, max(0, (performanceAge - 107) / 65)) }
  var spring: Float { 4 * takeoff * (1 - takeoff) }
  var returnTime: Float { min(1, max(0, (impact - 8) / 19)) }
  var recoilTime: Float { min(1, max(0, (impact - 2) / 14)) }
  var landing: Float { sin(.pi * smooth(impact, 23, 36)) }
  var resolve: Float {
    #if PILOT_ADAPTER
    // The pilot admits only the first encounter's contact moves, Growl and Leer.
    if missed { return smooth(age, 97, 144) }
    if status { return smooth(age, 150, 211) }
    #else
    if detonates { return novaResolve }
    if missed { return smooth(age, 97, 144) }
    if move == .absorb {
      return contact == nil ? smooth(age, 362, 425) : smooth(impact, 88, 134)
    }
    if move == .willOWisp { return smooth(age, statusDuration - 34, statusDuration - 3) }
    if status { return smooth(age, statusDuration - 65, statusDuration - 4) }
    if move == .razorLeaf || move == .vineWhip { return smooth(impact, razorSpan - 24, razorSpan - 1) }
    if move == .dragonRage { return smooth(impact, cinderSpan - 24, cinderSpan - 1) }
    if move == .whirlpool || move == .bubbleBeam { return smooth(impact, vortexSpan - 26, vortexSpan - 1) }
    if move == .wrap || move == .bind { return smooth(impact, bindSpan - 26, bindSpan - 1) }
    if move == .smog || move == .sludge { return smooth(impact, Self.smogSpan - 24, Self.smogSpan - 1) }
    if move == .magicalLeaf { return smooth(impact, Self.shineSpan - 24, Self.shineSpan - 1) }
      if move == .eruption { return smooth(impact, 35, 60) }
    if move == .blastBurn { return smooth(impact, hellfireSpan - 26, hellfireSpan - 1) }
    if move == .frenzyPlant { return smooth(impact, ancientSpan - 26, ancientSpan - 1) }
    if move == .painSplit { return smooth(impact, 26, 58) }
    if move == .snore { return smooth(impact, Self.snoreSpan - 24, Self.snoreSpan - 1) }
    if move == .spitUp { return smooth(impact, 30, 64) }
    if move == .crushClaw || move == .furySwipes { return smooth(impact, clutchSpan - 26, clutchSpan - 1) }
    if move == .psychoBoost { return smooth(impact, strikeSpan - 26, strikeSpan - 1) }
    if move == .psybeam || move == .psywave { return smooth(impact, gleamSpan - 26, gleamSpan - 1) }
    if move == .rockTomb || move == .rockThrow {
      return smooth(impact, 12, move == .rockTomb ? 53 : 40)
    }
    #endif
    return smooth(impact, 7, 37)
  }
  var gait: Float { (performanceAge - 92) * (.pi * 2 / 39) }
  var gallop: Float {
    smooth(performanceAge, 83, 102) * (1 - smooth(performanceAge, 183, 209)) * (1 - smash)
  }

  var finish: Float { smooth(impact, 7, 30) }
  var force: Float {
    if move == .tailWhip { return 0 }
    #if !PILOT_ADAPTER
    if move == .absorb { return 0.86 * siphon + 0.53 * restore }
    if let strength = techniqueForce { return strength }
    #endif
    return status ? smooth(age, 66, 94) * (1 - smooth(age, 157, 208)) : 0
  }
  func crest(_ i: Int) -> Float {
    min(1, max(0, (age - 59 - Float(i) * 24) / 88))
  }
  var pressure: Float {
    if move == .tailWhip { return TailWhip(self).watch * 0.62 }
    #if !PILOT_ADAPTER
    if move == .absorb { return siphon * 0.83 }
    if let strength = techniquePressure { return strength }
    #endif
    guard status else { return 0 }
    if move == .leer { return smooth(age, 110, 127) * (1 - smooth(age, 146, 190)) }
    // The mouth advances into the clearing as the attacker leans forward.
    let distance: Float = 2.6 - (side < 0 ? 0.72 : 0.39) - force * 0.17
    var response: Float = 0
    for i in 0..<3 {
      let x = crest(i) * 3.1 - distance
      response += smooth(x, -0.24, 0.10) * (1 - smooth(x, 0.10, 0.96)) * (1 - Float(i) * 0.13)
    }
    return response
  }
  #if !PILOT_ADAPTER
  var active: Bool {
    if detonates { return novaActive }
    if missed { return age < 145 }
    if move == .absorb {
      // Includes the second half of the cartridge drain animation. Damage
      // lands about 269–304 frames after the final glyph prints.
      return contact == nil ? age < 426 : impact < 135
    }
    if status { return age < statusDuration }
      if move == .doomDesire && contact == nil { return age < 400 }
    if move == .razorLeaf || move == .vineWhip { return contact == nil ? age < 264 : impact < razorSpan }
    if move == .dragonRage { return contact == nil ? age < 264 : impact < cinderSpan }
    if move == .whirlpool || move == .bubbleBeam { return contact == nil ? age < 264 : impact < vortexSpan }
    if move == .wrap || move == .bind { return contact == nil ? age < 264 : impact < (knockout ? 90 : bindSpan) }
    if move == .smog || move == .sludge { return contact == nil ? age < 264 : impact < (knockout ? 90 : Self.smogSpan) }
    if move == .magicalLeaf { return contact == nil ? age < 264 : impact < (knockout ? 90 : Self.shineSpan) }
      if move == .eruption { return contact == nil ? age < 264 : impact < (knockout ? 90 : 61) }
    if move == .blastBurn { return contact == nil ? age < 264 : impact < hellfireSpan }
    if move == .frenzyPlant { return contact == nil ? age < 264 : impact < ancientSpan }
    if move == .painSplit { return contact == nil ? age < 264 : impact < (knockout ? 90 : 60) }
    if move == .snore { return contact == nil ? age < 264 : impact < (knockout ? 90 : Self.snoreSpan) }
    if move == .spitUp { return contact == nil ? age < 264 : impact < (knockout ? 90 : 66) }
    if move == .crushClaw || move == .furySwipes { return contact == nil ? age < 264 : impact < (knockout ? 90 : clutchSpan) }
    if move == .psychoBoost { return contact == nil ? age < 264 : impact < strikeSpan }
    if move == .psybeam || move == .psywave { return contact == nil ? age < 264 : impact < gleamSpan }
    if move == .rockTomb || move == .rockThrow {
      return contact == nil ? age < 382 : impact < (knockout ? 90 : move == .rockTomb ? 56 : 44)
    }
    return contact.map { _ in impact < (knockout ? 90 : 38) } ?? (age < 264)
  }
    static func announcement(_ text: String, side: Float? = nil) -> BattleBeat? {
      if let reveal = doomArrival(text) { return reveal }
      guard let i = text.range(of: " used "),
        let move = Move.printed(text[i.upperBound...])
      else { return nil }
    let foe = text.hasPrefix("Wild ") || text.hasPrefix("Foe ")
    return announcement(move, side: side ?? (foe ? -1 : 1), timed: side != nil)
  }
  static func announcement(_ move: Move, side: Float, timed: Bool = true) -> BattleBeat {
    var beat = BattleBeat(move: move, side: side)
    beat.printed = timed
    return beat
  }
  #endif
  /// Part of a take, which moves the bodies itself. The skeletons still read the clock.
  var staged = false
  /// A take's own clock for a skeleton made for that move.
  var own: Float?
  /// Frames since the bar came to rest, for the same skeleton.
  var rest: Float = -1000
  // A small counterturn, one fast change of foot and a much smaller return.
  // Sample the same sweep down the chain so the end is still travelling
  // when the hips stop. No contact clock on a stat move.
  struct TailWhip {
    let age, side, dip, watch, tuck: Float

    init(_ beat: BattleBeat) {
      age = beat.age
      side = beat.side
      let clock = beat.timeline
      dip = clock.envelope(.announce, 5, 28, 31, 46)
        + 0.46 * clock.envelope(.announce, 46, 54, 55, 72)
      watch = beat.missed ? 0 : clock.envelope(.announce, 49, 61, 77, 107)
      tuck = beat.missed ? 0 : clock.envelope(.announce, 58, 73, 81, 119)
    }

    func sweep(_ lag: Float) -> Float {
      let t = age - lag
      return -0.61 * smooth(t, 7, 32) + 1.61 * smooth(t, 33, 49)
        - 1.30 * smooth(t, 51, 70) + 0.30 * smooth(t, 72, 98)
    }

    func apply(_ p: inout Pose, casting: Bool) {
      let across = V2(0.6, 0.8) * side
      if casting {
        let hip = sweep(0)
        p.position += across * (0.078 * hip)
        p.yaw -= 0.29 * hip + 0.155 * sweep(8)
        p.tilt += 0.059 * dip
        p.action.x += 0.065 * dip
        // Field's unskinned wag also banks the body. Let the tip trail
        // the turn, but keep the bank small enough for a tall silhouette.
        p.action.z += 0.115 * sweep(10)
      } else {
        p.yaw += 0.22 * watch
        p.tilt += 0.104 * tuck - 0.041 * watch
        p.action.x += 0.046 * tuck
        p.action.z -= 0.062 * tuck
      }
    }
  }

  func apply(_ p: inout Pose, actor: Float) {
    if staged { return }
    #if !PILOT_ADAPTER
      if missed {
        switch move {
        case .mimic, .mirrorMove, .transform, .sketch: return
        case .trick, .rolePlay, .snatch: return
        case .metronome, .naturePower, .assist: return
        case .safeguard, .magicCoat, .barrier: return
        case .mist, .haze, .waterSport: return
        case .withdraw, .acidArmor, .ironDefense, .sharpen: return
        case .softboiled, .milkDrink, .slackOff, .wish: return
        case .teleport, .minimize, .splash, .batonPass: return
        case .conversion, .conversion2, .psychUp, .camouflage, .recycle: return
        case .followMe, .helpingHand, .bellyDrum, .tailGlow: return
        case .destinyBond, .grudge, .imprison: return
        case .growth, .ingrain, .synthesis, .aromatherapy: return
        default: break
        }
      }
    #endif
    if move == .tailWhip {
      TailWhip(self).apply(&p, casting: actor == side)
      return
    }
    if !missed {
      perform(&p, actor: actor)
      steel(&p, actor: actor)
      return
    }
    // Keep contact dormant. The defender slips outside the line of attack
    // and the attacker has to take an extra step to regain its balance.
    let dodge = smooth(age, 49, 85) * (1 - smooth(age, 96, 138))
    let lateral = V2(0.6, 0.8) * side
    if actor != side {
      p.position += lateral * (0.52 * dodge)
      p.lift += 0.12 * sin(.pi * smooth(age, 48, 95))
      p.yaw += 0.46 * dodge
      p.tilt -= 0.13 * dodge
      return
    }
    let base = p
    perform(&p, actor: actor)
    let weight = 1 - resolve
    let turn = p.yaw - base.yaw
    p.position = base.position + (p.position - base.position) * weight
    p.yaw = base.yaw + atan2f(sin(turn), cos(turn)) * weight
    p.tilt *= weight
    p.action *= weight
    p.lift *= weight
    p.flash *= weight
    if !ranged {
      p.position -= lateral * (0.19 * dodge)
      p.lift += 0.14 * sin(.pi * resolve)
    }
  }
  // Over the authored performance: the attacker shifts its weight and shakes
  // harder as its blow comes due, and the target sinks into a guard.
  private func steel(_ p: inout Pose, actor: Float) {
    let k = strain
    guard k > 0.002 else { return }
    if actor == side {
      p.tilt += k * (0.034 * sin(live * 0.113) + 0.010 * sin(live * 0.83))
      p.yaw += k * (0.040 * sin(live * 0.071 + 1) + 0.012 * sin(live * 0.97))
      p.action.x += k * (0.030 + 0.020 * sin(live * 0.113 + 1.2))
      p.action.z += k * 0.030 * sin(live * 0.071)
    } else {
      p.tilt -= k * (0.030 + 0.012 * sin(live * 0.093))
      p.action.x += k * (0.036 + 0.012 * sin(live * 0.093 + 2))
      p.yaw += k * 0.022 * sin(live * 0.061)
    }
  }
  private func perform(_ p: inout Pose, actor: Float) {
    let attack = actor == side
    let forward = V2(0.8, -0.6) * actor
    let t = impact
    #if PILOT_ADAPTER
    if move == .scratch && poseSlash(&p, forward: forward, casting: attack) { return }
    #else
    if move == .absorb {
      absorbPose(&p, forward: forward, casting: attack)
      return
    }
    let handled: Bool
    switch move {
      case .leechSeed, .stunSpore, .spikes:
        handled = poseThicket(&p, forward: forward, casting: attack)
      case .trick:
        posePocketTrick(&p, forward, attack)
        return
      case .rolePlay:
        poseUnderstudy(&p, forward, attack)
        return
      case .snatch:
        if attack { poseSleeveSnatch(&p, forward) }
        return
      case .metronome, .naturePower, .assist:
        if attack { poseBorrowedCall(&p, forward) }
        return
      case .glare:
        poseGlare(&p, forward, attack)
        return
      case .scaryFace:
        poseScaryFace(&p, forward, attack)
        return
      case .meanLook:
        poseMeanLook(&p, forward, attack)
        return
      case .mindReader:
        poseMindReader(&p, forward, attack)
        return
      case .foresight:
        poseForesight(&p, forward, attack)
        return
      case .lockOn:
        poseLockOn(&p, forward, attack)
        return
      case .odorSleuth:
        poseOdorSleuth(&p, forward, attack)
        return
      case .memento:
        poseMemento(&p, forward, attack)
        return
      case .teeterDance:
        poseTeeterDance(&p, forward, attack)
        return
      case .growth, .ingrain, .synthesis, .aromatherapy:
        handled = poseRooting(&p, forward: forward, casting: attack)
      case .destinyBond, .grudge, .imprison:
        if attack { posePact(&p, forward) }
        return
      case .followMe, .helpingHand, .bellyDrum, .tailGlow:
        if attack { poseAttention(&p, forward) }
        return
      case .conversion, .conversion2, .psychUp, .camouflage, .recycle:
        if attack { poseAdaptation(&p, forward) }
        return
      case .teleport, .minimize, .splash, .batonPass:
        if attack { poseTransit(&p, forward) }
        return
      case .softboiled, .milkDrink, .slackOff, .wish:
        if attack { poseRespite(&p, forward) }
        return
      case .withdraw, .acidArmor, .ironDefense, .sharpen:
        if attack { poseCarapace(&p, forward) }
        return
      case .mist, .haze, .waterSport:
        if attack { poseSquall(&p, forward) }
        return
      case .safeguard, .magicCoat, .barrier:
        if attack { posePalisade(&p, forward) }
        return
      case .poisonPowder:
        posePoisonSweep(&p, forward, attack)
        return
      case .sleepPowder:
        poseSleepLoft(&p, forward, attack)
        return
      case .spore:
        poseSporeStamp(&p, forward, attack)
        return
      case .furyAttack, .twineedle, .pinMissile, .spikeCannon:
        handled = poseSkyJavelin(&p, forward: forward, casting: attack)
      case .disable:
        poseDisable(&p, forward, attack)
        return
      case .poisonGas:
        posePoisonGas(&p, forward, attack)
        return
      case .spiderWeb:
        poseSpiderWeb(&p, forward, attack)
        return
      case .mudShot:
        poseMudShot(&p, forward, attack)
        return
      case .sandTomb:
        poseSandTomb(&p, forward, attack)
        return
      case .leechLife:
        poseLeechLife(&p, forward, attack)
        return
      case .payDay, .present, .eggBomb:
        handled = poseCoinParcel(&p, forward: forward, casting: attack)
    case .poisonSting, .bite, .crunch: handled = poseFang(&p, forward: forward, casting: attack)
    case .razorLeaf, .vineWhip: handled = poseRazor(&p, forward: forward, casting: attack)
    case .willOWisp, .dragonRage: handled = poseCinder(&p, forward: forward, casting: attack)
      case .bubble, .octazooka, .acid: handled = poseMeniscus(&p, forward: forward, casting: attack)
    case .whirlpool, .bubbleBeam: handled = poseVortex(&p, forward: forward, casting: attack)
    case .wrap, .bind: handled = poseBind(&p, forward: forward, casting: attack)
    case .charge: handled = poseStatic(&p, forward: forward, casting: attack)
    case .explosion, .selfDestruct: handled = poseNova(&p, forward: forward, casting: attack)
    case .ember, .waterGun: handled = poseElement(&p, forward: forward, casting: attack)
    case .focusEnergy, .confusion: handled = posePsyche(&p, forward: forward, casting: attack)
    case .gust, .peck, .aeroblast: handled = poseGale(&p, forward: forward, casting: attack)
    case .doubleKick, .bide: handled = poseCounter(&p, forward: forward, casting: attack)
      case .barrage, .bonemerang, .boneRush, .rockBlast:
        poseTumbler(&p, forward: forward, casting: attack)
        return
    case .mudSlap, .bulletSeed: handled = poseVolley(&p, forward: forward, casting: attack)
    case .scratch, .cut: handled = poseSlash(&p, forward: forward, casting: attack)
    case .furyCutter, .pursuit: handled = poseFlurry(&p, forward: forward, casting: attack)
    case .focusPunch, .bulkUp: handled = poseResolve(&p, forward: forward, casting: attack)
      case .doubleSlap:
        poseCrossSlap(&p, casting: attack)
        return
      case .cometPunch:
        poseCometDrive(&p, casting: attack)
        return
      case .beatUp:
        posePackCall(&p, casting: attack)
        return
    case .armThrust, .rockSmash: handled = poseThrust(&p, forward: forward, casting: attack)
      case .tripleKick:
        posePivotKick(&p, forward: forward, casting: attack)
        return
      case .icicleSpear:
        poseSpearCast(&p, forward: forward, casting: attack)
        return
    case .lowKick, .vitalThrow: handled = poseScuffle(&p, forward: forward, casting: attack)
    case .thunderShock, .spark: handled = poseDynamo(&p, forward: forward, casting: attack)
    case .thunderbolt, .thunderWave: handled = poseBolts(&p, forward: forward, casting: attack)
      case .whirlwind: handled = poseCrosswind(&p, forward, attack)
      case .smokescreen: handled = poseSootScreen(&p, forward, attack)
      case .cottonSpore: handled = poseCottonDrift(&p, forward, attack)
    case .screech, .roar: handled = poseShriek(&p, forward: forward, casting: attack)
    case .leafBlade, .karateChop: handled = poseCrescent(&p, forward: forward, casting: attack)
    case .dig, .strength: handled = poseSubmerge(&p, forward: forward, casting: attack)
    case .sonicBoom, .supersonic: handled = poseMagnetic(&p, forward: forward, casting: attack)
      case .eruption, .heatWave: handled = posePyroclast(&p, forward: forward, casting: attack)
    case .overheat: handled = poseOverheat(&p, forward: forward, casting: attack)
      case .powderSnow, .icyWind, .iceBall:
        handled = poseRimeDrift(&p, forward: forward, casting: attack)
    case .rollout: handled = poseRicochet(&p, forward: forward, casting: attack)
    case .facade, .headbutt: handled = poseFacade(&p, forward: forward, casting: attack)
    case .megaDrain, .gigaDrain: handled = poseDrain(&p, forward: forward, casting: attack)
    case .wingAttack, .aerialAce: handled = poseFeather(&p, forward: forward, casting: attack)
    case .fly, .dragonBreath: handled = poseSoar(&p, forward: forward, casting: attack)
    case .fireBlast, .flameWheel: handled = poseInferno(&p, forward: forward, casting: attack)
      case .fissure: handled = poseGreatRift(&p, forward: forward, casting: attack)
      case .ancientPower: handled = poseMegalith(&p, forward: forward, casting: attack)
    case .earthquake, .magnitude: handled = poseQuake(&p, forward: forward, casting: attack)
    case .rockSlide, .sandstorm: handled = poseAvalanche(&p, forward: forward, casting: attack)
    case .yawn, .amnesia: handled = poseRestless(&p, forward: forward, casting: attack)
      case .zapCannon, .hiddenPower, .secretPower:
        handled = poseAuraFold(&p, forward: forward, casting: attack)
    case .weatherBall, .waterPulse: handled = poseForecast(&p, forward: forward, casting: attack)
    case .protect, .flail: handled = poseBarrier(&p, forward: forward, casting: attack)
      case .nightShade, .dreamEater, .doomDesire:
        handled = poseNightfall(&p, forward: forward, casting: attack)
    case .psychic, .futureSight: handled = poseMind(&p, forward: forward, casting: attack)
    case .lightScreen, .reflect: handled = poseVeil(&p, forward: forward, casting: attack)
    case .cosmicPower, .rapidSpin: handled = poseOrbit(&p, forward: forward, casting: attack)
      case .kinesis:
        poseBentSight(&p, forward, attack)
        return
      case .nightmare:
        poseSleepWeight(&p, forward, attack)
        return
      case .spite:
        poseGrudgePull(&p, forward, attack)
        return
    case .confuseRay, .hypnosis: handled = poseMirage(&p, forward: forward, casting: attack)
    case .rainDance, .sunnyDay: handled = poseStormfront(&p, forward: forward, casting: attack)
      case .auroraBeam, .triAttack, .signalBeam:
        handled = poseRefraction(&p, forward: forward, casting: attack)
    case .iceBeam, .blizzard: handled = poseIcefield(&p, forward: forward, casting: attack)
    case .solarBeam, .hyperBeam, .sacredFire: handled = poseHelios(&p, forward: forward, casting: attack)
    case .calmMind, .meditate: handled = poseMindEye(&p, forward: forward, casting: attack)
    case .hydroPump, .surf: handled = poseDrench(&p, forward: forward, casting: attack)
    case .sheerCold, .hail: handled = poseFrost(&p, forward: forward, casting: attack)
    case .waterSpout, .muddyWater: handled = poseFlood(&p, forward: forward, casting: attack)
    case .thunder, .shockWave: handled = poseTempest(&p, forward: forward, casting: attack)
    case .flamethrower, .fireSpin: handled = poseSteam(&p, forward: forward, casting: attack)
    case .shadowBall, .astonish: handled = posePhantom(&p, forward: forward, casting: attack)
    case .dive, .waterfall: handled = poseDescent(&p, forward: forward, casting: attack)
    case .twister, .swift: handled = poseCyclone(&p, forward: forward, casting: attack)
    case .uproar, .perishSong: handled = poseLastCry(&p, forward: forward, casting: attack)
    case .recover, .rest: handled = poseRemedy(&p, forward: forward, casting: attack)
    case .dragonClaw, .dragonDance: handled = poseWyvern(&p, forward: forward, casting: attack)
    case .outrage, .doubleEdge: handled = poseFury(&p, forward: forward, casting: attack)
    case .swordsDance, .falseSwipe: handled = poseSaber(&p, forward: forward, casting: attack)
    case .substitute, .counter: handled = poseBulwark(&p, forward: forward, casting: attack)
    case .hydroCannon: handled = poseCannon(&p, forward: forward, casting: attack)
    case .toxic, .sludgeBomb: handled = poseVenom(&p, forward: forward, casting: attack)
    case .skyAttack, .knockOff: handled = poseRaptor(&p, forward: forward, casting: attack)
    case .flash, .magicalLeaf: handled = poseShine(&p, forward: forward, casting: attack)
      case .lovelyKiss, .sweetKiss, .charm, .fakeTears:
        poseCoquetry(&p, forward: forward, casting: attack)
        return
    case .attract, .taunt: handled = poseHeart(&p, forward: forward, casting: attack)
      case .swagger:
        swaggerStrut(&p, forward, attack)
        return
      case .encore:
        encoreCurtainCall(&p, forward, attack)
        return
      case .torment:
        tormentCheck(&p, forward, attack)
        return
      case .flatter:
        flatterSalute(&p, forward, attack)
        return
    case .fakeOut, .faintAttack: handled = poseSlip(&p, forward: forward, casting: attack)
    case .brickBreak, .skyUppercut: handled = poseCleave(&p, forward: forward, casting: attack)
    case .blastBurn: handled = poseHellfire(&p, forward: forward, casting: attack)
    case .airCutter, .steelWing: handled = poseComet(&p, forward: forward, casting: attack)
      case .razorWind: handled = poseWindShear(&p, forward, attack)
      case .petalDance: handled = posePetalTurn(&p, forward, attack)
      case .silverWind: handled = poseScaleFan(&p, forward, attack)
    case .shadowPunch, .curse: handled = poseSpirit(&p, forward: forward, casting: attack)
    case .frenzyPlant: handled = poseAncient(&p, forward: forward, casting: attack)
    case .stomp, .bodySlam: handled = poseRumble(&p, forward: forward, casting: attack)
    case .healBell, .refresh: handled = poseClarity(&p, forward: forward, casting: attack)
      case .mimic, .mirrorMove, .transform, .sketch:
        poseImpressionQuill(&p, forward, casting: attack)
        return
    case .painSplit, .skillSwap: handled = poseExchange(&p, forward: forward, casting: attack)
    case .snore, .sleepTalk: handled = poseDrowse(&p, forward: forward, casting: attack)
    case .detect, .endure: handled = poseWard(&p, forward: forward, casting: attack)
    case .ironTail, .poisonTail: handled = poseSerpent(&p, forward: forward, casting: attack)
    case .morningSun, .moonlight: handled = poseCorona(&p, forward: forward, casting: attack)
    case .stockpile, .spitUp, .swallow: handled = poseHunger(&p, forward: forward, casting: attack)
    case .crushClaw, .furySwipes: handled = poseClutch(&p, forward: forward, casting: attack)
    case .psychoBoost: handled = poseStrike(&p, forward: forward, casting: attack)
      case .mirrorCoat, .lusterPurge, .mistBall, .extrasensory:
        handled = poseEonRefraction(&p, forward: forward, casting: attack)
    case .psybeam, .psywave: handled = poseGleam(&p, forward: forward, casting: attack)
    case .doubleTeam, .agility: handled = posePoise(&p, forward: forward, casting: attack)
      case .sing, .grassWhistle, .hyperVoice, .metalSound:
        handled = poseCadence(&p, forward: forward, casting: attack)
      case .sweetScent: handled = poseSweetScent(&p, forward, attack)
      case .featherDance: handled = poseFeatherDance(&p, forward, attack)
      case .tickle: handled = poseTickle(&p, forward, attack)
    case .smog, .sludge: handled = poseSmog(&p, forward: forward, casting: attack)
    default: handled = false
    }
    if handled { return }
    if applyTechnique(&p, forward: forward, casting: attack) { return }
    #endif
    if status {
      let cry = move == .growl
      let pulse = force * sin(age * 0.19)
      if attack {
        p.tilt = 0.27 * charging - force * (cry ? 0.26 : -0.11) + pulse * 0.06
        p.action.x = 0.21 * charging
        p.action.y = force
        p.position += forward * (force * 0.17)
      } else {
        let shove = pressure
        p.tilt = -shove * 0.32
        p.position -= forward * (0.29 * shove)
        p.action.x = shove * 0.19
      }
      return
    }
    if !attack {
      guard t >= 0 else {
        p.action.x = 0.09 * launch
        return
      }
      // The body moves away fastest just after contact, then catches
      // its weight on the hind foot before pushing back to the mark.
      let kick = 1 - (1 - recoilTime) * (1 - recoilTime)
      let settle = smooth(t, 18, 35)
      let arc = 4 * recoilTime * (1 - recoilTime)
      p.position -= forward * ((actor > 0 ? 0.43 : 0.51) * (kick - settle))
      p.lift = (actor > 0 ? 0.16 : 0.24) * arc + sin(.pi * settle) * 0.105
      p.tilt = -0.26 * arc + 0.16 * sin(.pi * settle)
      p.action.z = -0.34 * arc
      p.action.x = 0.24 * (1 - smooth(t, 4, 12)) + 0.22 * sin(.pi * smooth(t, 27, 41))
      p.flash = 0.36 * (1 - smooth(t, 3, 10))
      if knockout {
        p.flash += smooth(t, 32, 61)
        p.lift += smooth(t, 33, 78) * 0.57
        p.scale *= 1 - smooth(t, 50, 78)
      }
      return
    }
    let age = performanceAge
    let ready = smooth(age, 23, 89) * (1 - smooth(age, 105, 141))
    let stay = 1 - finish
    let strike = smooth(t, 0, 5) * stay
    let rebound = sin(.pi * finish)
    let travel = smooth(age, 99, 176) * stay
    let air = sin(.pi * smooth(age, 114, 177)) * stay
    let surge = smooth(age, 140, 181) * stay
    var reach = 0.79 * travel + 0.77 * surge - 0.24 * ready + 0.13 * strike
    p.lift = 0.27 * rebound
    switch move {
    case .pound:
      // Constant horizontal velocity during the leap. Hold the palm
      // above the defender until the cartridge commits the blow.
      let flight = takeoff * stay
      let back = 4 * returnTime * (1 - returnTime)
      reach = (1.08 * flight + 0.28 * smash * stay) - 0.047 * load
      p.lift = 0.54 * spring * stay * (1 - smash) + 0.225 * back
      p.yaw += -0.32 * spring * stay + 0.14 * smash * stay
      p.tilt = 0.16 * spring * stay - 0.12 * back
    case .tackle:
      if side < 0 {
        // Stagger the two changes of direction around the paw plants.
        let bank = sin((age - 91) * 0.072) * gallop
        let bound = (1 - cos(gait)) * 0.5
        p.position += V2(0.6, 0.8) * (bank * 0.20)
        p.yaw += 0.37 * cos((age - 91) * 0.072) * gallop
        p.lift = 0.135 * bound * gallop + 0.055 * strike + 0.16 * rebound
        reach = (1.04 * smooth(age, 88, 197) + 0.45 * smash) * stay - 0.065 * ready + 0.04 * strike
      } else {
        p.lift += 0.47 * air + 0.12 * strike
        p.tilt = ready * 0.26 - air * 0.18 + strike * 0.22
      }
    default: break
    }
    p.position += forward * reach
  }
}

func smooth(_ x: Float, _ a: Float, _ b: Float) -> Float {
  let t = min(1, max(0, (x - a) / (b - a)))
  return t * t * (3 - 2 * t)
}

// Spreads the wind-up over the frames that are left. The coil takes most of
// the stretch, the release stays close to its authored speed so it has force.
private struct StrikePace {
  private let release: Float
  private var speed: Float?

  init(age: Float, ripe: Float, due: Float) {
    let ratio = max(0.01, ripe - age) / max(1, due)
    release = powf(ratio, ratio > 1 ? 0.75 : 0.5)
  }

  mutating func step(_ age: Float, knee: Float, ripe: Float, due: Float) -> Float {
    let goal: Float
    if due < 1 {
      // The blow is late. Lean into it, never stop and never go past it.
      goal = max(0, ripe + 7 - age) * 0.05
    } else {
      let coil = max(0, knee - age), rest = max(0, ripe - max(age, knee))
      let tail = rest / release
      goal = coil > 0 && due > tail + 2 ? coil / (due - tail) : (coil + rest) / due
    }
    let now = speed.map { $0 + (goal - $0) * 0.22 } ?? goal
    speed = now
    return age + min(7, now)
  }
}
