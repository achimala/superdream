// Host-only check of the same terrain path compiled into Emerald.
import Foundation

@main
enum RegionProbe {
    static func main() {
        do {
            let data = FileHandle.standardInput.readDataToEndOfFile()
            let cart = try TerrainCartridge(data)
            let region = cart.region
            var results = [String: String]()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            for site in TerrainCartridge.Site.allCases {
                do {
                    let reading = try cart.load(site)
                    // Ignore pointer relocation but compare cells, collision,
                    // borders, actors, warps and links as one semantic unit.
                    var fields = try JSONSerialization.jsonObject(with: encoder.encode(reading)) as! [String: Any]
                    fields.removeValue(forKey: "layoutAddress")
                    fields.removeValue(forKey: "eventsAddress")
                    results[site.id] = digest(try JSONSerialization.data(withJSONObject: fields, options: .sortedKeys))
                } catch {
                    results[site.id] = "failed"
                }
            }
            let report: [String: Any] = [
                "code": region.code, "groups": region.groups, "layouts": region.layouts,
                "banks": Dictionary(uniqueKeysWithValues: region.banks.map { ($0.value.rawValue, $0.key) }),
                "terrain": results,
            ]
            FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: report, options: .sortedKeys))
        } catch {
            FileHandle.standardError.write(Data("\(error)\n".utf8))
            exit(1)
        }
    }
}
