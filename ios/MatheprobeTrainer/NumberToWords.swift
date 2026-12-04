import Foundation

/// German number-to-words for 0 … 999 999, used by the Zahlendiktat trainer.
enum NumberToWords {

    private static let ones = [
        "", "eins", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn",
        "elf", "zwölf", "dreizehn", "vierzehn", "fünfzehn", "sechzehn", "siebzehn", "achtzehn", "neunzehn"
    ]

    private static let tens = ["", "", "zwanzig", "dreißig", "vierzig", "fünfzig", "sechzig", "siebzig", "achtzig", "neunzig"]

    /// 1 … 999 without any separator, e.g. 408 -> "vierhundertacht".
    private static func group(_ n: Int) -> String {
        let h = n / 100
        let r = n % 100
        var sb = ""
        if h > 0 { sb += (h == 1 ? "ein" : ones[h]) + "hundert" }
        if r > 0 {
            if r < 20 {
                sb += ones[r]
            } else {
                let e = r % 10
                if e > 0 { sb += (e == 1 ? "ein" : ones[e]) + "und" }
                sb += tens[r / 10]
            }
        }
        return sb
    }

    static func words(_ n: Int) -> String {
        precondition(n >= 0 && n <= 999_999)
        if n == 0 { return "null" }
        let millionen = n / 1_000_000
        let tausend = (n / 1_000) % 1_000
        let rest = n % 1_000
        var sb = ""
        if millionen > 0 {
            sb += millionen == 1 ? "eine Million" : group(millionen) + " Millionen"
        }
        if tausend > 0 {
            sb += tausend == 1 ? "tausend" : group(tausend) + "tausend"
        }
        if rest > 0 { sb += group(rest) }
        return sb
    }
}