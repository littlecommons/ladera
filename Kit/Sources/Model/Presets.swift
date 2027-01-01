import Foundation

/// Common equipment to pick from. The facts are the makers' own; what a maker doesn't say is left empty.
/// Whatever is picked becomes the person's own and can be changed, so a newer list never touches it.
/// The ids are fixed: the same thing picked on two phones is the same thing.
public struct Preset: Identifiable, Sendable {
    public let item: any Item
    /// Other words someone may look for it by.
    public let also: String
    public var id: UUID { item.id }
    public var name: String { item.title }

    public func matches(_ search: String) -> Bool {
        let all = "\(name) \(also)"
        return search.split(separator: " ").allSatisfy { all.localizedStandardContains($0) }
    }

    /// The one someone already has, picked here before or written by hand.
    public func mine(in items: [any Item]) -> (any Item)? {
        let same = items.filter { type(of: $0).kind == type(of: item).kind }
        return same.first { $0.id == id } ?? same.first { [$0.title, Self.model($0)].contains { $0?.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame } }
    }
    private static func model(_ i: any Item) -> String? { (i as? Brewer)?.model ?? (i as? Grinder)?.model ?? (i as? Accessory)?.model }

    public static let all: [Preset] = machines + brewers + grinders + accessories

    // MARK: Espresso machines

    public static let machines: [Preset] = {
        func machine(_ n: Int, _ name: String, _ also: String = "", basket: String?, notes: String? = nil, _ set: (inout Abilities) -> Void) -> Preset {
            var b = Brewer(name: name, use: .espresso); b.id = Seeds.id(1000 + n); b.model = name; b.basket = basket; b.notes = notes
            var a = Abilities(); set(&a); b.abilities = a; return Preset(item: b, also: also)
        }
        /// Pressure and the soft start are made by hand. The water comes from a kettle, so its temperature is chosen.
        func lever(_ a: inout Abilities, most: Double?, sensor: Bool = false, gauge: Bool = true) { a.setsTemperature = true; a.setsPressure = true; a.isLever = true; a.setsPreinfusion = true; a.hasGauge = gauge; a.takesSensor = sensor; a.most = most; a.takesKettle = true }
        return [
            machine(1, "Flair 58 Plus 2", "lever manual 58+", basket: "58 mm", notes: tr("heats its brew cylinder to 85, 90 or 95 °C")) { lever(&$0, most: 120, sensor: true); $0.temperature = Span(85, 95); $0.levels = [HeatLevel(tr("one light"), 85), HeatLevel(tr("two lights"), 90), HeatLevel(tr("three lights"), 95)] },
            machine(2, "Flair 49 Pro", "lever manual", basket: "49 mm") { lever(&$0, most: 55) },
            machine(3, "Flair Classic", "lever manual", basket: "40 mm") { lever(&$0, most: 40) },
            machine(4, "Flair 2GO", "lever manual travel", basket: "40 mm") { lever(&$0, most: 45) },
            machine(10, "Breville Bambino Plus", "Sage BES500 SES500", basket: "54 mm", notes: tr("called Sage in Britain and Europe. hold the cup button for a longer soft start")) { $0.setsPreinfusion = true },
            machine(11, "Breville Barista Express", "Sage BES870 SES875", basket: "54 mm", notes: tr("called Sage in Britain and Europe. hold the cup button for a longer soft start")) { $0.setsTemperature = true; $0.setsPreinfusion = true; $0.hasGauge = true },
            machine(12, "Breville Barista Pro", "Sage BES878 SES878", basket: "54 mm", notes: tr("called Sage in Britain and Europe. hold the cup button for a longer soft start")) { $0.setsTemperature = true; $0.setsPreinfusion = true },
            machine(13, "Breville Dual Boiler", "Sage BES920 SES920", basket: "58 mm", notes: tr("called Sage in Britain and Europe")) { $0.setsTemperature = true; $0.temperature = Span(86, 96); $0.setsPreinfusion = true; $0.hasGauge = true },
            machine(20, "Gaggia Classic E24", "Classic Pro", basket: "58 mm") { _ in },
            machine(21, "Rancilio Silvia", basket: "58 mm") { _ in },
            machine(22, "Lelit Bianca", "PL162T paddle", basket: "58 mm") { $0.setsTemperature = true; $0.setsPressure = true; $0.setsFlow = true; $0.setsPreinfusion = true; $0.preinfusion = Span(1, 20); $0.hasGauge = true; $0.takesSensor = true },
            machine(23, "Decent DE1", basket: nil) { $0.setsTemperature = true; $0.setsPressure = true; $0.pressure = Span(0, 12); $0.setsFlow = true; $0.setsPreinfusion = true; $0.hasGauge = true },
            machine(24, "Cafelat Robot", "lever manual", basket: "58 mm") { lever(&$0, most: nil, sensor: true, gauge: false); $0.pressure = Span(0, 8) },
            machine(25, "Cafelat Robot Barista", "lever manual gauge", basket: "58 mm") { lever(&$0, most: nil, sensor: true); $0.pressure = Span(0, 8) },
        ]
    }()

    // MARK: Brewers

    public static let brewers: [Preset] = {
        func brewer(_ n: Int, _ name: String, _ also: String = "", size: String? = nil, filter: String? = nil, material: String? = nil, drain: Brewer.Drain? = .open, holds: Double? = nil, notes: String? = nil) -> Preset {
            var b = Brewer(name: name, use: .filter); b.id = Seeds.id(2000 + n); b.model = name; b.size = size; b.filter = filter; b.material = material; b.drain = drain; b.holds = holds; b.notes = notes; return Preset(item: b, also: also + " dripper")
        }
        let folds = tr("takes cone paper, or wave paper, which drains faster")
        return [
            brewer(1, "Hario V60 01", "cone", size: "01", filter: tr("V60 paper 01")), brewer(2, "Hario V60 02", "cone", size: "02", filter: tr("V60 paper 02")), brewer(3, "Hario V60 03", "cone", size: "03", filter: tr("V60 paper 03")),
            brewer(4, "Hario Switch 02", "cone valve immersion", size: "02", filter: tr("V60 paper 02"), drain: .valve, holds: 200), brewer(5, "Hario Switch 03", "cone valve immersion", size: "03", filter: tr("V60 paper 03"), drain: .valve, holds: 360),
            brewer(10, "Kalita Wave 155", "flat bottom", size: "155", filter: tr("Wave paper 155")), brewer(11, "Kalita Wave 185", "flat bottom", size: "185", filter: tr("Wave paper 185")),
            brewer(20, "Origami S", size: "S", notes: folds), brewer(21, "Origami M", size: "M", notes: folds),
            brewer(30, "Chemex 3 cup", size: tr("3 cup"), filter: tr("Chemex paper for 3 cups"), material: tr("glass")), brewer(31, "Chemex 6 cup", size: tr("6 cup"), filter: tr("Chemex paper"), material: tr("glass")), brewer(32, "Chemex 8 cup", size: tr("8 cup"), filter: tr("Chemex paper"), material: tr("glass")), brewer(33, "Chemex 10 cup", size: tr("10 cup"), filter: tr("Chemex paper"), material: tr("glass")),
            brewer(70, "Melitta 1x2", "wedge cone number 2", size: "2", filter: tr("wedge paper number 2")), brewer(71, "Melitta 1x4", "wedge cone number 4", size: "4", filter: tr("wedge paper number 4")),
            brewer(50, "Clever Dripper", "immersion valve wedge", drain: .onCup, notes: tr("opens when it stands on a cup. wedge paper: number 2 for the one with 300 ml, number 4 for 500 ml")),
            brewer(40, "AeroPress", "plunger immersion", filter: tr("AeroPress paper"), drain: .plunger), brewer(42, "AeroPress Go", "plunger immersion travel", size: "Go", filter: tr("AeroPress paper"), drain: .plunger, holds: 235), brewer(41, "AeroPress XL", "plunger immersion", size: "XL", filter: tr("AeroPress XL paper"), drain: .plunger),
            brewer(60, "Orea O1", "flat bottom", size: "O1", filter: tr("155 or small flat paper"), material: tr("plastic")), brewer(61, "Orea O2", "flat bottom", size: "O2", filter: tr("185 or large flat paper"), material: tr("plastic")), brewer(62, "Orea V4", "flat bottom"),
        ]
    }()

    // MARK: Grinders

    public static let grinders: [Preset] = {
        func grinder(_ n: Int, _ name: String, _ also: String = "", _ size: Double? = nil, _ shape: String? = nil, dial: String? = nil, speed: Span? = nil, varies: Bool = false, notes: String? = nil) -> Preset {
            var g = Grinder(name: name); g.id = Seeds.id(3000 + n); g.model = name; g.burrDiameter = size; g.burrGeometry = shape; g.settingReference = dial; g.adjustableSpeed = varies || speed != nil; g.speedRange = speed; g.notes = notes
            return Preset(item: g, also: also)
        }
        let df = tr("numbers on a dial without steps. where zero is differs from one grinder to the next"), names = "Turin MiiCoffee"
        return [
            grinder(1, "DF54", names, 54, tr("flat"), dial: df), grinder(2, "DF64", names, 64, tr("flat"), dial: df), grinder(3, "DF64V", names, 64, tr("flat"), dial: df, varies: true),
            grinder(4, "DF83", names, 83, tr("flat"), dial: df), grinder(5, "DF83V", names, 83, tr("flat"), dial: df, varies: true),
            grinder(10, "Niche Zero", "", 63, tr("conical"), dial: tr("numbers on a dial without steps. about 10 to 20 for espresso and 35 to 50 for a V60, says the maker")),
            grinder(20, "Baratza Encore", "", 40, tr("conical")), grinder(21, "Baratza Encore ESP", "", 40, tr("conical"), dial: tr("40 steps: 1 to 20 are small ones for espresso, 21 to 40 larger ones for filter")),
            grinder(30, "Fellow Ode Gen 2", "", 64, tr("flat"), dial: tr("1 is the finest and 11 the coarsest, 31 settings in all"), notes: tr("not for espresso, says the maker")),
            grinder(40, "1Zpresso K-Ultra", "hand", nil, tr("conical"), dial: tr("10 numbers and 100 clicks a turn")), grinder(41, "1Zpresso J-Ultra", "hand", 48, tr("conical"), dial: tr("10 numbers and 100 clicks a turn")), grinder(42, "1Zpresso ZP6 Special", "hand", nil, tr("conical"), dial: tr("9 numbers and 90 clicks a turn")),
            grinder(50, "Comandante C40 MK4", "hand", nil, tr("conical"), dial: tr("clicks from zero, where the burrs touch. 7 to 13 for espresso and 18 to 35 for pour-over, says the maker")),
            grinder(60, "Timemore Sculptor 064S II", "", 64, tr("flat"), dial: tr("16 marks on one turn, without steps"), speed: Span(800, 1600)),
            grinder(70, "Eureka Mignon Specialità", "", 55, tr("flat")),
        ]
    }()

    // MARK: Accessories

    public static let accessories: [Preset] = {
        func thing(_ n: Int, _ name: String, _ use: Accessory.Use, _ also: String, notes: String? = nil) -> Preset {
            var a = Accessory(name: name, use: use); a.id = Seeds.id(4000 + n); a.model = name; a.notes = notes; return Preset(item: a, also: also)
        }
        /// What goes into a portafilter. The plain ones only have a size, so they fit whatever somebody has.
        func puck(_ n: Int, _ name: String, _ use: Accessory.Use, _ size: Double, _ also: String = "", inner: Double? = nil, doses: Span? = nil, notes: String? = nil) -> Preset {
            var a = Accessory(name: name, use: use); a.id = Seeds.id(4000 + n); a.model = name; a.diameter = size; a.innerDiameter = inner; a.doses = doses; a.notes = notes; return Preset(item: a, also: also)
        }
        let step = "58mm 49mm step-down stepdown portafilter filter"
        let dial = tr("its dial goes from 0 to 9. the disc stands still at 0 and 1, and 9 is the fastest")
        return [
            puck(60, tr("step-down basket"), .basket, 58, step, inner: 49),
            puck(61, "S Works step-down 58/49-20", .basket, 58, step + " sworks billet basket", inner: 49, doses: Span(8, 15), notes: tr("takes 49 mm paper at the bottom, and a 49.7 mm tamper")),
            puck(62, "S Works step-down 58/49-28", .basket, 58, step + " sworks billet basket", inner: 49, doses: Span(12, 20), notes: tr("takes 49 mm paper at the bottom, and a 49.7 mm tamper")),
            puck(63, "Introvert step-down basket", .basket, 58, step, inner: 49),
            puck(64, "Flair 58 high-flow basket", .basket, 58, "portafilter filter"), puck(65, "Flair 58 low-flow basket", .basket, 58, "portafilter filter"),
            puck(66, tr("58 mm basket"), .basket, 58, "58mm portafilter filter"), puck(67, tr("54 mm basket"), .basket, 54, "54mm portafilter filter"),
            puck(70, tr("49 mm paper filter"), .paperFilter, 49, "49mm espresso puck paper"), puck(71, tr("58 mm paper filter"), .paperFilter, 58, "58mm espresso puck paper"), puck(72, tr("54 mm paper filter"), .paperFilter, 54, "54mm espresso puck paper"),
            puck(80, tr("honeycomb screen"), .puckScreen, 58, "58mm puck screen top filter contact shower hexagon"), puck(81, "MisChief honeycomb puck screen", .puckScreen, 58, "58mm top filter contact shower mischiefworkshop", notes: tr("0.8 mm thick")),
            puck(82, tr("58 mm puck screen"), .puckScreen, 58, "58mm top filter mesh contact shower"), puck(83, tr("49 mm puck screen"), .puckScreen, 49, "49mm top filter mesh contact shower"), puck(84, "Flair 58 puck screen", .puckScreen, 58, "58mm top filter mesh"),
            thing(1, "Cremaloop Metal", .slowFeeder, "slow feeder", notes: dial), thing(2, "Cremaloop Ultra", .slowFeeder, "slow feeder", notes: dial), thing(3, "Cremaloop Pro V2", .slowFeeder, "slow feeder", notes: dial), thing(4, "Cremaloop Pro V1", .slowFeeder, "slow feeder"),
            thing(20, "DiFluid R2 Extract", .tdsMeter, "tds strength refractometer"), thing(21, "DiFluid RS Extract", .tdsMeter, "tds strength refractometer"), thing(22, "Atago PAL-COFFEE", .tdsMeter, "tds strength refractometer"),
            thing(23, "VST LAB Coffee III", .tdsMeter, "tds strength refractometer"), thing(24, "HM Digital RCM-1000BT", .tdsMeter, "tds strength refractometer"), thing(25, "Anton Paar SmartRef", .tdsMeter, "tds strength refractometer"),
            thing(40, "Agtron E20CP-III", .colorMeter, "roast color colour"), thing(41, "Lighttells CM-100+", .colorMeter, "roast color colour agtron"), thing(42, "RoastRite RA-720BF", .colorMeter, "roast color colour agtron"),
            thing(43, "ColorTrack", .colorMeter, "roast color colour agtron"), thing(44, "DiFluid Omni", .colorMeter, "roast color colour agtron"), thing(45, "CoffMeter A1", .colorMeter, "roast color colour agtron"),
        ]
    }()
}
