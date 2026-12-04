package com.chanuk.mathe.data

/** German number-to-words for 0 … 999 999, used by the Zahlendiktat trainer. */
object NumberToWords {

    private val ones = listOf(
        "", "eins", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn",
        "elf", "zwölf", "dreizehn", "vierzehn", "fünfzehn", "sechzehn", "siebzehn", "achtzehn", "neunzehn"
    )

    private val tens = listOf("", "", "zwanzig", "dreißig", "vierzig", "fünfzig", "sechzig", "siebzig", "achtzig", "neunzig")

    /** 1 … 999 without any separator, e.g. 408 -> "vierhundertacht". */
    private fun group(n: Int): String {
        val h = n / 100
        val r = n % 100
        val sb = StringBuilder()
        if (h > 0) sb.append(if (h == 1) "ein" else ones[h]).append("hundert")
        if (r > 0) {
            if (r < 20) {
                sb.append(ones[r])
            } else {
                val e = r % 10
                if (e > 0) sb.append(if (e == 1) "ein" else ones[e]).append("und")
                sb.append(tens[r / 10])
            }
        }
        return sb.toString()
    }

    fun words(n: Long): String {
        require(n in 0..999_999)
        if (n == 0L) return "null"
        val millionen = (n / 1_000_000).toInt()
        val tausend = ((n / 1_000) % 1_000).toInt()
        val rest = (n % 1_000).toInt()
        val sb = StringBuilder()
        if (millionen > 0) {
            sb.append(if (millionen == 1) "eine Million" else group(millionen) + " Millionen")
        }
        if (tausend > 0) {
            if (tausend == 1) sb.append("tausend") else sb.append(group(tausend)).append("tausend")
        }
        if (rest > 0) sb.append(group(rest))
        return sb.toString()
    }
}