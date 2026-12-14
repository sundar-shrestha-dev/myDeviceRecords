import SwiftUI

enum InventoryProductPhotos {
    static func assetName(for device: Device) -> String? {
        switch device.model {
        case .iPhone18Pro, .iPhone18ProMax:
            switch device.color {
            case .black, .silver, .glacier, .burgundy:
                return "iphone18-" + device.color.rawValue
            default: return nil
            }
        case .galaxyS26Ultra: return "galaxy-s26-ultra"
        case .galaxyS25Ultra: return "galaxy-s25-ultra"
        default:
            guard device.make == .samsung, device.model == .other else { return nil }
            let name = device.catalogModel?.lowercased().filter { $0.isLetter || $0.isNumber }
            switch name {
            case "galaxyzfold6", "samsunggalaxyzfold6": return "galaxy-z-fold6"
            case "galaxyzfold5", "samsunggalaxyzfold5": return "galaxy-z-fold5"
            default: return nil
            }
        }
    }
}

struct DevicePhotoCreditsView: View {
    var body: some View {
        List {
            Text("Resized Wikimedia Commons photos. Each photo retains its listed license.")
            VStack(alignment: .leading) {
                if let source = URL(string: "https://commons.wikimedia.org/wiki/File:IPhone_18_Pro_Max_black_rear.jpg") {
                    Link("iphone18-black · 茅野ふたば", destination: source)
                }
                if let license = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/") {
                    Link("CC BY-SA 4.0", destination: license).font(.caption)
                }
            }
            VStack(alignment: .leading) {
                if let source = URL(string: "https://commons.wikimedia.org/wiki/File:Apple_iPhone_18_Pro_(2026-11-13)_2.jpg") {
                    Link("iphone18-silver · Olgierd Rudak", destination: source)
                }
                if let license = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/") {
                    Link("CC BY-SA 4.0", destination: license).font(.caption)
                }
            }
            VStack(alignment: .leading) {
                if let source = URL(string: "https://commons.wikimedia.org/wiki/File:IPhone_18_Pro_(Glacier_model)_-_4.jpg") {
                    Link("iphone18-glacier · Kyu3a", destination: source)
                }
                if let license = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/") {
                    Link("CC BY-SA 4.0", destination: license).font(.caption)
                }
            }
            VStack(alignment: .leading) {
                if let source = URL(string: "https://commons.wikimedia.org/wiki/File:IPhone_18_Pro_Max_(burgundy_model)_-_3.jpg") {
                    Link("iphone18-burgundy · Kyu3a", destination: source)
                }
                if let license = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/") {
                    Link("CC BY-SA 4.0", destination: license).font(.caption)
                }
            }
            VStack(alignment: .leading) {
                if let source = URL(string: "https://commons.wikimedia.org/wiki/File:Galaxy_S26_Ultra_-_2.jpg") {
                    Link("galaxy-s26-ultra · Kyu3a", destination: source)
                }
                if let license = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/") {
                    Link("CC BY-SA 4.0", destination: license).font(.caption)
                }
            }
            VStack(alignment: .leading) {
                if let source = URL(string: "https://commons.wikimedia.org/wiki/File:Samsung_Galaxy_S25_Ultra_Titanium_Silverblue.jpg") {
                    Link("galaxy-s25-ultra · Alvis Jean", destination: source)
                }
                if let license = URL(string: "https://creativecommons.org/licenses/by/4.0/") {
                    Link("CC BY 4.0", destination: license).font(.caption)
                }
            }
            VStack(alignment: .leading) {
                if let source = URL(string: "https://commons.wikimedia.org/wiki/File:Samsung_Galaxy_Z_Fold_6_(3).jpg") {
                    Link("galaxy-z-fold6 · Miyako Fujimiya", destination: source)
                }
                if let license = URL(string: "https://creativecommons.org/licenses/by/4.0/") {
                    Link("CC BY 4.0", destination: license).font(.caption)
                }
            }
            VStack(alignment: .leading) {
                if let source = URL(string: "https://commons.wikimedia.org/wiki/File:Samsung_Galaxy_Fold_5.jpg") {
                    Link("galaxy-z-fold5 · Vasonesiku", destination: source)
                }
                if let license = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/") {
                    Link("CC BY-SA 4.0", destination: license).font(.caption)
                }
            }
        }
        .navigationTitle("Device Photo Credits")
    }
}
