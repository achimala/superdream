// Scope by tileset and full ten-bit ID. The same low bits can identify
// grass, a doorstep or a piece of furniture. Never infer collision here.
struct TileKey {
    enum Bank: String {
        case lilycove = "Lilycove", cottage = "Cottage"
        case general = "General", petalburg = "Petalburg", rustboro = "Rustboro"
        case building = "Building", home = "BrendansMaysHouse", lab = "Lab"
        case truck = "InsideOfTruck", center = "PokemonCenter"
        case stone = "RustboroGym", hall = "PetalburgGym"
    }
    let bank: Bank
    let code: Int
    let safari: Bool
    var label: String { "\(bank.rawValue)/\(code)" }

    init(bank: Bank?, code: Int, safari: Bool = false, cottage: Bool = false) throws {
        guard let bank, bank != .cottage || cottage, bank != .lilycove || safari else {
            throw TerrainError("unsupported tileset")
        }
        self.safari = safari
        self.bank = bank
        self.code = code
    }

    func resolve(behavior: Int, collision: Int, layer: Int) -> TerrainSurface.Kind? {
        let solid = collision != 0
        // Restrict these interpretations to the six connected park layouts.
        // Do not enable additional dynamic keys on the badge journey.
        if safari {
            switch bank {
            case .lilycove:
                switch code {
                case 0x310: return solid && behavior == 0x87 ? .sign : nil
                case 0x318: return !solid && behavior == 0 ? .grass : nil
                case 0x319: return behavior == 0x10 ? .water : nil
                case 0x312...0x314, 0x316, 0x31d, 0x31e:
                    return !solid && [0xd4, 0xd6].contains(behavior) ? .bridge : nil
                case 0x317, 0x31f, 0x323: return !solid && behavior == 0xd1 ? .sand : nil
                case 0x327: return !solid && behavior == 0 ? .grass : nil
                case 0x2b3...0x2b6, 0x315, 0x31a, 0x320...0x322: return solid ? .ledge : nil
                case 0x251...0x252, 0x25a, 0x282, 0x287, 0x28d, 0x28f,
                     0x31b...0x31c, 0x336...0x337: return solid ? .fence : nil
                case 0x32d: return behavior == 0x69 && solid ? .door : nil
                case 0x324...0x326, 0x328...0x32a, 0x32f...0x333, 0x338...0x339, 0x342, 0x344:
                    return solid ? .structure : .canopy
                default: return nil
                }
            case .general:
                switch code {
                case 0x68, 0x6a, 0x70, 0x76...0x78, 0x82, 0x8f, 0x95...0x96: return solid ? .ledge : nil
                case 0x71: return behavior == 0x0c && !solid ? .grass : nil
                case 0xe0, 0xe2, 0x15a...0x15b: return solid ? .rock : nil
                case 0xe8: return behavior == 0xd0 && !solid ? .sand : nil
                case 0x1de...0x1df, 0x1ee...0x1f1: return solid && layer == 0 ? .forest : nil
                case 0xb3, 0xb9, 0xbb...0xbc: return behavior == 0x13 ? .water : nil
                case 0xcc, 0xd0, 0xd2, 0x1f6...0x1f7: return [0x10,0x15,0x16].contains(behavior) ? .water : nil
                default: break
                }
            default: return nil
            }
        }
        switch bank {
        case .cottage:
            // Domestic tiles share low bits with several unrelated banks.
            // Classify by the full ID and retain the cartridge's collision.
            switch code {
            case 0x210, 0x211: return !solid && behavior == 0x65 ? .threshold : nil
            case 0x2f6: return !solid && behavior == 0x60 ? .threshold : nil
            case 0x201, 0x221, 0x229, 0x240, 0x244, 0x259, 0x2a8, 0x2b6...0x2b7,
                 0x2c1...0x2c2, 0x2ce...0x2cf, 0x2d6, 0x2f3...0x2f4, 0x2fd...0x2fe,
                 0x306...0x307, 0x318, 0x31b, 0x320, 0x323:
                return !solid && behavior == 0 ? .floor : nil
            case 0x215...0x217, 0x21d...0x21f, 0x2a0, 0x2b1...0x2b2, 0x2b9...0x2ba,
                 0x2be...0x2bf, 0x2c6...0x2c7, 0x2e3...0x2e4, 0x2eb...0x2ef,
                 0x2f5, 0x2f7, 0x316...0x317:
                return solid ? .wall : nil
            case 0x24e...0x24f, 0x256...0x257, 0x25f, 0x2ae...0x2af, 0x2b3, 0x30e...0x30f:
                return solid ? .fixture : nil
            default: return nil
            }
        case .lilycove: return nil
        case .general:
            switch code {
            case 1, 2, 0x0e...0x0f, 0x1d, 0xaf, 0xcf, 0xd3...0xd4: return .grass
            case 3, 0x1b: return .sign
            case 4, 0x10b...0x10d, 0x14b...0x14d: return .decoration
            case 0x0d, 0x1c6...0x1c7: return behavior == 2 ? .tallGrass : nil
            case 0x16...0x17, 0xc6...0xc7, 0x1ce...0x1cf, 0x1e8...0x1e9,
                 0x1ec...0x1ed, 0x1f2...0x1f5, 0x1fc...0x1fd: return solid ? .forest : .canopy
            case 0x1d4...0x1d7, 0x1dc...0x1dd, 0x1e4...0x1e7:
                guard behavior == 0, layer == 0 else { return nil }
                return solid ? .forest : .canopy
            case 0x6e...0x6f, 0x72...0x75, 0x79...0x7d, 0x85...0x89, 0x8d...0x8e,
                 0x90...0x91, 0xd5...0xd6, 0xfe...0xff: return .ledge
            case 0x71, 0x149, 0x17b: return .rock
            case 0xa1, 0xb0...0xc2, 0xc8...0xca, 0xd1, 0xd8...0xda, 0x11b,
                 0x123, 0x12b...0x12c, 0x145, 0x170...0x174, 0x178...0x179,
                 0x181, 0x188...0x192, 0x198...0x19a, 0x1fe...0x1ff:
                return [0x10,0x15,0x16].contains(behavior) ? .water : nil
            case 0x193: return .bridge
            case 0x124, 0x13d: return .sand
            case 0x5e, 0x110...0x115, 0x118...0x11a, 0x120...0x122, 0x128...0x12a,
                 0x130, 0x1d0...0x1d2, 0x1d8...0x1da, 0x1e0...0x1e2: return .path
            case 0xa9, 0xce, 0x131, 0x150...0x159, 0x164...0x165, 0x16c...0x16d,
                 0x175...0x177, 0x17a, 0x17c...0x17e, 0x182, 0x184: return .rock
            case 0x21, 0x41, 0x61, 0x1cd: return behavior == 0x69 ? .door : nil
            case 0x07...0x0b, 0x10...0x13, 0x18...0x1a, 0x20...0x22, 0x28...0x43,
                 0x48...0x5b, 0x60...0x63, 0x1aa...0x1cc: return .structure
            default: return nil
            }
        case .petalburg:
            switch code {
            case 0x201, 0x23c...0x23f, 0x244, 0x250...0x253: return .path
            case 0x206, 0x207, 0x285: return solid ? .forest : .canopy
            case 0x245...0x246, 0x24c...0x24e, 0x254...0x266: return .fence
            case 0x248...0x249, 0x287: return behavior == 0x69 ? .door : nil
            case 0x271...0x272, 0x279, 0x27b: return solid ? .ledge : .grass
            case 0x288...0x289, 0x28c...0x28e: return .decoration
            case 0x208...0x23b, 0x240...0x243, 0x24a...0x24b, 0x26c...0x286, 0x28f: return .structure
            default: return nil
            }
        case .rustboro:
            switch code {
            case 0x203...0x204, 0x30f: return .path
            case 0x205, 0x206, 0x207: return solid ? .forest : .canopy
            case 0x208...0x20f, 0x276, 0x333...0x335, 0x33d, 0x345, 0x34d: return .water
            case 0x344, 0x346, 0x347, 0x34c, 0x34e...0x351: return .bridge
            case 0x21f, 0x22f, 0x262, 0x282, 0x2b5: return [0x60,0x69].contains(behavior) ? .door : nil
            case 0x212...0x2b7: return .structure
            case 0x306...0x307, 0x30e, 0x316...0x317, 0x32e...0x32f: return solid ? .fence : .path
            case 0x2bb...0x352: return solid ? .fence : .paving
            default: return nil
            }
        case .building, .home, .lab, .truck, .center, .stone, .hall:
            if bank == .building {
                guard (1...7).contains(code) else { return nil }
            } else {
                let maximum: Int
                switch bank {
                case .home: maximum = 0x2c3
                case .lab: maximum = 0x29a
                case .truck: maximum = 0x224
                case .center: maximum = 0x291
                case .stone: maximum = 0x237
                case .hall: maximum = 0x2df
                default: return nil
                }
                guard (0x201...maximum).contains(code) else { return nil }
            }
            if (0x60...0x6f).contains(behavior) { return .threshold }
            if !solid { return .floor }
            switch (bank, code) {
            case (.stone, 0x205...0x207), (.stone, 0x20d...0x20f), (.stone, 0x215...0x217),
                 (.stone, 0x21f), (.stone, 0x227): return .wall
            case (.stone, _): return .pillar
            case (.hall, 0x248): return .pillar
            case (.hall, _), (.home, 0x21e...0x21f), (.home, 0x226), (.home, 0x26e),
                 (.lab, 0x208...0x213), (.center, 0x208...0x217), (.truck, 0x201...0x205),
                 (.truck, 0x209), (.truck, 0x211), (.truck, 0x219), (.truck, 0x220...0x224): return .wall
            default: return .fixture
            }
        }
    }
}
