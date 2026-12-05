import Foundation

/// Generates random training tasks for every topic of the Matheprobe.
struct TaskGenerator {

    // ---------- helpers ----------

    /// Random number with `digits` digits; with prob. `zeroChance` a zero digit is forced in.
    private func randomNumber(digits: Int, zeroChance: Double = 0.5) -> Int {
        for _ in 0..<50 {
            var n = Int.random(in: 1...9)
            for _ in 1..<digits { n = n * 10 + Int.random(in: 0...9) }
            if zeroChance <= 0 || String(n).contains("0") { return n }
        }
        // fallback: insert a zero
        var s = String(randomNumber(digits: digits, zeroChance: 0))
        let pos = s.index(s.startIndex, offsetBy: Int.random(in: 0..<(s.count - 1)) + 1)
        s.insert("0", at: pos)
        return Int(s)!
    }

    private func digitAt(_ n: Int, _ place: Int) -> Int { (n / place) % 10 }

    /// Number split into its place-value addends, e.g. "600000+30000+5000+200+9".
    private func decompose(_ n: Int) -> String {
        var parts: [String] = []
        var rest = n
        var place = 100_000_000
        while place >= 1 {
            let d = rest / place
            if d > 0 { parts.append(String(d * place)) }
            rest %= place
            place /= 10
        }
        return parts.joined(separator: "+")
    }

    /// 635209 -> "635 209"
    static func formatNumber(_ n: Int) -> String {
        let s = String(n)
        let fromRight = s.count % 3
        var sb = ""
        for (i, c) in s.enumerated() {
            if i != 0 && (i - fromRight) % 3 == 0 { sb.append(" ") }
            sb.append(c)
        }
        return sb
    }

    func generate(topic: Topic) -> Task {
        switch topic {
        case .zahlDiktat: return zahlendiktat()
        case .zerlegen: return zerlegen()
        case .stellentafel: return stellentafel()
        case .zahlenstrahl: return zahlenstrahl()
        case .rechenstrich: return rechenstrich()
        case .plaettchen: return plaettchen()
        case .sachaufgaben: return sachaufgabe()
        }
    }

    func generateSession(topic: Topic, count: Int = 10) -> [Task] {
        (0..<count).map { _ in generate(topic: topic) }
    }

    // ---------- 1. Zahlendiktat ----------

    private func zahlendiktat() -> Task {
        let digits = Int.random(in: 4...6)
        let n = randomNumber(digits: digits, zeroChance: 0.6)
        return Task(
            topic: .zahlDiktat,
            prompt: "Schreibe diese Zahl in Ziffern:",
            details: [NumberToWords.words(n)],
            hint: "Trenne die Zahl in Blöcke zu dreien. Die Nullen als Platzhalter nicht vergessen!",
            kind: .number,
            expected: [String(n)]
        )
    }

    // ---------- 2. Zahl zerlegen ----------

    private func zerlegen() -> Task {
        if Bool.random() {
            let n = randomNumber(digits: 6, zeroChance: 0.5)
            return Task(
                topic: .zerlegen,
                prompt: "Zerlege die Zahl in ihre Stellenwerte (Plusaufgabe):",
                details: ["\(TaskGenerator.formatNumber(n))  =  ?"],
                hint: "Schreibe alle Teile mit + getrennt, z. B. 600000+30000+5000+200+9",
                kind: .summe,
                expected: [decompose(n)]
            )
        } else {
            let parts = decompose(randomNumber(digits: 6, zeroChance: 0.5))
                .split(separator: "+").map { Int($0)! }
            let sum = parts.reduce(0, +)
            return Task(
                topic: .zerlegen,
                prompt: "Schreibe die Zahl auf (Plusaufgabe → Ziffernzahl):",
                details: [parts.map(String.init).joined(separator: " + ")],
                hint: "Setze die Stellenwerte zusammen und achte auf die Nullen als Platzhalter.",
                kind: .number,
                expected: [String(sum)]
            )
        }
    }

    // ---------- 3. Stellentafel ----------

    private func stellentafel() -> Task {
        let labels = ["HT", "ZT", "T", "H", "Z", "E"]
        let places = [100_000, 10_000, 1_000, 100, 10, 1]
        if Bool.random() {
            let n = randomNumber(digits: 6, zeroChance: 0.5)
            return Task(
                topic: .stellentafel,
                prompt: "Trage die Zahl in die Stellentafel ein:",
                details: [TaskGenerator.formatNumber(n)],
                hint: "Jede Ziffer kommt in ihre Spalte. Ohne Plättchen = 0.",
                kind: .slots,
                slotLabels: labels,
                expected: places.map { String(digitAt(n, $0)) }
            )
        } else {
            let n = randomNumber(digits: 6, zeroChance: 0.5)
            let table = zip(labels, places).map { "\( $0 )  \(digitAt(n, $1))" }
            return Task(
                topic: .stellentafel,
                prompt: "Lies die Zahl an der Stellentafel ab:",
                details: table,
                hint: "Setze die Ziffern von links (HT) nach rechts (E) hintereinander.",
                kind: .number,
                expected: [String(n)]
            )
        }
    }

    // ---------- 4. Zahlenstrahl ----------

    private func zahlenstrahl() -> Task {
        switch Int.random(in: 0..<5) {
        case 0:
            let n = randomNumber(digits: 6)
            return Task(
                topic: .zahlenstrahl,
                prompt: "Vorgänger und Nachfolger:",
                details: ["Vorgänger von \(TaskGenerator.formatNumber(n))", "Nachfolger von \(TaskGenerator.formatNumber(n))"],
                kind: .slots,
                slotLabels: ["Vorgänger", "Nachfolger"],
                expected: [String(n - 1), String(n + 1)]
            )
        case 1:
            let n = randomNumber(digits: 6)
            let rem = n % 1000
            let low = rem == 0 ? n - 1000 : n - rem
            let high = rem == 0 ? n + 1000 : low + 1000
            return Task(
                topic: .zahlenstrahl,
                prompt: "Die Nachbarzahlen (Tausender) von \(TaskGenerator.formatNumber(n)):",
                kind: .slots,
                slotLabels: ["links", "rechts"],
                expected: [String(low), String(high)]
            )
        case 2:
            let n = randomNumber(digits: 6)
            let rem = n % 10_000
            let low = rem == 0 ? n - 10_000 : n - rem
            let high = rem == 0 ? n + 10_000 : low + 10_000
            return Task(
                topic: .zahlenstrahl,
                prompt: "Die Nachbarzahlen (Zehntausender) von \(TaskGenerator.formatNumber(n)):",
                kind: .slots,
                slotLabels: ["links", "rechts"],
                expected: [String(low), String(high)]
            )
        case 3:
            let step = [500, 1000, 2000, 10_000].randomElement()!
            let start = (1 + Int.random(in: 0..<90)) * step
            return Task(
                topic: .zahlenstrahl,
                prompt: "Ergänze die Zahlen an der Linie (gleichbleibende Schrittweite):",
                details: ["\(TaskGenerator.formatNumber(start))  ·  \(TaskGenerator.formatNumber(start + step))  ·  ?  ·  \(TaskGenerator.formatNumber(start + 3 * step))  ·  ?"],
                hint: "Rechne immer die gleiche Schrittweite dazu.",
                kind: .slots,
                slotLabels: ["3.", "5."],
                expected: [String(start + 2 * step), String(start + 4 * step)]
            )
        default:
            let n = randomNumber(digits: 6, zeroChance: 0.3)
            return Task(
                topic: .zahlenstrahl,
                prompt: "Nachfolger:",
                details: ["Was kommt nach \(TaskGenerator.formatNumber(n))?"],
                kind: .number,
                expected: [String(n + 1)]
            )
        }
    }

    // ---------- 5. Rechenstrich ----------

    private func rechenstrich() -> Task {
        if Bool.random() {
            // schrittweise Addition: zweiten Zahler in H, Z, E zerlegen
            let a = 100 + Int.random(in: 0..<900)
            let b = 100 + Int.random(in: 0..<900)
            var steps: [(plus: Int, ergebnis: Int)] = []
            var cur = a
            for place in [100, 10, 1] {
                let d = (b / place) % 10
                if d > 0 {
                    let plus = d * place
                    cur += plus
                    steps.append((plus, cur))
                }
            }
            var details = ["\(a) + \(b)"]
            var path = String(a)
            for s in steps { path += "  →  +\(s.plus)  →  ?" }
            details.append(path)
            return Task(
                topic: .rechenstrich,
                prompt: "Rechne Schritt für Schritt am Rechenstrich (Zerlegung des zweiten Zahlers):",
                details: details,
                hint: "Erst die Hunderter, dann die Zehner, dann die Einer dazuzählen.",
                kind: .slots,
                slotLabels: steps.indices.map { "Zwischenstand \($0 + 1)" },
                expected: steps.map { String($0.ergebnis) }
            )
        } else {
            // ergänzen bis zum nächsten vollen Tausender
            let a = 200 + Int.random(in: 0..<4600)
            let target = (a / 1000 + 1) * 1000
            var steps: [(plus: Int, ergebnis: Int)] = []
            var cur = a
            let toTen = (10 - a % 10) % 10
            if toTen > 0 { cur += toTen; steps.append((toTen, cur)) }
            let toHundred = (100 - cur % 100) % 100
            if toHundred > 0 { cur += toHundred; steps.append((toHundred, cur)) }
            let toThousand = target - cur
            if toThousand > 0 { steps.append((toThousand, target)) }
            var details = ["\(a) + ? = \(target)"]
            var path = String(a)
            for s in steps { path += "  →  +\(s.plus)  →  ?" }
            details.append(path)
            return Task(
                topic: .rechenstrich,
                prompt: "Ergänze bis zum nächsten vollen Tausender:",
                details: details,
                hint: "Erst auf den nächsten Zehner, dann auf den nächsten Hunderter, dann auf den nächsten Tausender.",
                kind: .slots,
                slotLabels: steps.indices.map { "Schritt \($0 + 1)" },
                expected: steps.map { String($0.ergebnis) }
            )
        }
    }

    // ---------- 6. Plättchen an der Stellentafel ----------

    private func plaettchen() -> Task {
        let n = randomNumber(digits: 6, zeroChance: 0.4)
        switch Int.random(in: 0..<3) {
        case 0: // Hunderter dazulegen
            let k = 1 + Int.random(in: 0..<3)
            return Task(
                topic: .plaettchen,
                prompt: "Du legst die Zahl \(TaskGenerator.formatNumber(n)) in der Stellentafel. Danach legst du \(k) Hunderterplättchen in die Spalte H dazu. Welche Zahl liegt jetzt auf der Stellentafel?",
                hint: "Hunderterplättchen = 100. Addiere \(k) × 100.",
                expected: [String(n + 100 * k)]
            )
        case 1: // Zehner wegnehmen
            let z = digitAt(n, 10)
            if z == 0 { return plaettchen() }
            let k = 1 + Int.random(in: 0..<z)
            return Task(
                topic: .plaettchen,
                prompt: "Du legst die Zahl \(TaskGenerator.formatNumber(n)). Nimmst du \(k) Zehnerplättchen aus der Spalte Z weg? Welche Zahl liegt jetzt auf der Stellentafel?",
                hint: "Zehnerplättchen = 10. Subtrahiere \(k) × 10.",
                expected: [String(n - 10 * k)]
            )
        default: // Tausender weg, Hunderter dazu
            let t = digitAt(n, 1000)
            if t == 0 { return plaettchen() }
            let k = 1 + Int.random(in: 0..<t)
            let h = 1 + Int.random(in: 0..<9)
            return Task(
                topic: .plaettchen,
                prompt: "Du legst die Zahl \(TaskGenerator.formatNumber(n)). Nimmst du \(k) Tausenderplättchen aus der Spalte T weg und legst \(h) Hunderterplättchen in die Spalte H dazu? Welche Zahl liegt jetzt auf der Stellentafel?",
                hint: "Weg: \(k) × 1000. Dazu: \(h) × 100.",
                expected: [String(n - 1000 * k + 100 * h)]
            )
        }
    }

    // ---------- 7. Sachaufgaben ----------

    private func sachaufgabe() -> Task {
        let cities = ["München", "Berlin", "Hamburg", "Köln", "Frankfurt", "Stuttgart", "Leipzig", "Dresden"]
        switch Int.random(in: 0..<3) {
        case 0:
            let a = 200_000 + Int.random(in: 0..<800_000)
            let b = 100_000 + Int.random(in: 0..<800_000)
            let c1 = cities.randomElement()!
            var c2 = cities.randomElement()!
            while c2 == c1 { c2 = cities.randomElement()! }
            return Task(
                topic: .sachaufgaben,
                prompt: "\(c1) hat \(TaskGenerator.formatNumber(a)) Einwohner. \(c2) hat \(TaskGenerator.formatNumber(b)) Einwohner. Wie viele Einwohner haben \(c1) und \(c2) zusammen?",
                hint: "Addiere beide Einwohnerzahlen.",
                expected: [String(a + b)]
            )
        case 1:
            let soll = 500_000 + Int.random(in: 0..<2_000_000)
            let hat = 100_000 + Int.random(in: 0..<(soll - 100_000))
            return Task(
                topic: .sachaufgaben,
                prompt: "Für einen Schulausflug sollen \(TaskGenerator.formatNumber(soll)) Euro eingesammelt werden. Die Schule hat bereits \(TaskGenerator.formatNumber(hat)) Euro eingenommen. Wie viel Euro fehlen noch?",
                hint: "Rechne: Soll − bereits eingenommen.",
                expected: [String(soll - hat)]
            )
        default:
            let gesamt = 300_000 + Int.random(in: 0..<400_000)
            let tag1 = 50_000 + Int.random(in: 0..<150_000)
            let tag2 = 50_000 + Int.random(in: 0..<150_000)
            return Task(
                topic: .sachaufgaben,
                prompt: "Ein Buchhalter muss \(TaskGenerator.formatNumber(gesamt)) Rechnungen prüfen. Am ersten Tag prüft er \(TaskGenerator.formatNumber(tag1)), am zweiten Tag \(TaskGenerator.formatNumber(tag2)) Rechnungen. Wie viele muss er noch prüfen?",
                hint: "Zuerst die beiden Tage addieren, dann vom Total abziehen.",
                expected: [String(gesamt - tag1 - tag2)]
            )
        }
    }
}