package com.chanuk.mathe.data

import kotlin.random.Random

/** Generates random training tasks for every topic of the Matheprobe. */
class TaskGenerator(private val rnd: Random = Random.Default) {

    fun generate(topic: Topic): Task = when (topic) {
        Topic.ZAHDIKTAT -> zahlendiktat()
        Topic.ZERLEGEN -> zerlegen()
        Topic.STELLENTAFEL -> stellentafel()
        Topic.ZAHLENSTRAHL -> zahlenstrahl()
        Topic.RECHENSTRICH -> rechenstrich()
        Topic.PLAETTCHEN -> plaettchen()
        Topic.SACHAUFGABEN -> sachaufgabe()
    }

    fun generateSession(topic: Topic, count: Int = 10): List<Task> = List(count) { generate(topic) }

    // ---------- helpers ----------

    /** Random number with `digits` digits; with prob. `zeroChance` a zero digit is forced in. */
    private fun randomNumber(digits: Int, zeroChance: Double = 0.5): Long {
        repeat(50) {
            var n = (1 + rnd.nextInt(9)).toLong()
            for (i in 1 until digits) n = n * 10 + rnd.nextInt(10)
            if (zeroChance <= 0.0 || n.toString().any { it == '0' }) return n
        }
        // fallback: insert a zero
        val s = randomNumber(digits, 0.0).toString()
        val pos = rnd.nextInt(s.length - 1) + 1
        return (s.substring(0, pos) + "0" + s.substring(pos)).toLong()
    }

    private fun digitAt(n: Long, place: Long): Int = ((n / place) % 10).toInt()

    /** Number split into its place-value addends, e.g. "600000+30000+5000+200+9". */
    private fun decompose(n: Long): String {
        val parts = mutableListOf<String>()
        var rest = n
        var place = 100_000_000L
        while (place >= 1) {
            val d = rest / place
            if (d > 0) parts.add((d * place).toString())
            rest %= place
            place /= 10
        }
        return parts.joinToString("+")
    }

    // ---------- 1. Zahlendiktat ----------

    private fun zahlendiktat(): Task {
        val digits = 4 + rnd.nextInt(3) // 4 … 6 digits
        val n = randomNumber(digits, zeroChance = 0.6)
        return Task(
            topic = Topic.ZAHDIKTAT,
            prompt = "Schreibe diese Zahl in Ziffern:",
            details = listOf(NumberToWords.words(n)),
            hint = "Trenne die Zahl in Blöcke zu dreien. Die Nullen als Platzhalter nicht vergessen!",
            kind = TaskKind.NUMBER,
            expected = listOf(n.toString())
        )
    }

    // ---------- 2. Zahl zerlegen ----------

    private fun zerlegen(): Task = if (rnd.nextBoolean()) {
        val n = randomNumber(6, zeroChance = 0.5)
        Task(
            topic = Topic.ZERLEGEN,
            prompt = "Zerlege die Zahl in ihre Stellenwerte (Plusaufgabe):",
            details = listOf(formatNumber(n) + "  =  ?"),
            hint = "Schreibe alle Teile mit + getrennt, z. B. 600000+30000+5000+200+9",
            kind = TaskKind.SUMME,
            expected = listOf(decompose(n))
        )
    } else {
        val parts = decompose(randomNumber(6, zeroChance = 0.5)).split("+").map { it.toLong() }
        val sum = parts.sum()
        Task(
            topic = Topic.ZERLEGEN,
            prompt = "Schreibe die Zahl auf (Plusaufgabe → Ziffernzahl):",
            details = listOf(parts.joinToString(" + ")),
            hint = "Setze die Stellenwerte zusammen und achte auf die Nullen als Platzhalter.",
            kind = TaskKind.NUMBER,
            expected = listOf(sum.toString())
        )
    }

    // ---------- 3. Stellentafel ----------

    private fun stellentafel(): Task {
        val labels = listOf("HT", "ZT", "T", "H", "Z", "E")
        val places = listOf(100_000L, 10_000L, 1_000L, 100L, 10L, 1L)
        return if (rnd.nextBoolean()) {
            val n = randomNumber(6, zeroChance = 0.5)
            Task(
                topic = Topic.STELLENTAFEL,
                prompt = "Trage die Zahl in die Stellentafel ein:",
                details = listOf(formatNumber(n)),
                hint = "Jede Ziffer kommt in ihre Spalte. Ohne Plättchen = 0.",
                kind = TaskKind.SLOTS,
                slotLabels = labels,
                expected = places.map { digitAt(n, it).toString() }
            )
        } else {
            val n = randomNumber(6, zeroChance = 0.5)
            val table = labels.zip(places).map { (l, p) -> "$l  ${digitAt(n, p)}" }
            Task(
                topic = Topic.STELLENTAFEL,
                prompt = "Lies die Zahl an der Stellentafel ab:",
                details = table,
                hint = "Setze die Ziffern von links (HT) nach rechts (E) hintereinander.",
                kind = TaskKind.NUMBER,
                expected = listOf(n.toString())
            )
        }
    }

    // ---------- 4. Zahlenstrahl ----------

    private fun zahlenstrahl(): Task {
        return when (rnd.nextInt(5)) {
            0 -> {
                val n = randomNumber(6)
                Task(
                    topic = Topic.ZAHLENSTRAHL,
                    prompt = "Vorgänger und Nachfolger:",
                    details = listOf("Vorgänger von ${formatNumber(n)}", "Nachfolger von ${formatNumber(n)}"),
                    kind = TaskKind.SLOTS,
                    slotLabels = listOf("Vorgänger", "Nachfolger"),
                    expected = listOf((n - 1).toString(), (n + 1).toString())
                )
            }
            1 -> {
                val n = randomNumber(6)
                val rem = n % 1000
                val low = if (rem == 0L) n - 1000 else n - rem
                val high = if (rem == 0L) n + 1000 else low + 1000
                Task(
                    topic = Topic.ZAHLENSTRAHL,
                    prompt = "Die Nachbarzahlen (Tausender) von ${formatNumber(n)}:",
                    kind = TaskKind.SLOTS,
                    slotLabels = listOf("links", "rechts"),
                    expected = listOf(low.toString(), high.toString())
                )
            }
            2 -> {
                val n = randomNumber(6)
                val rem = n % 10_000
                val low = if (rem == 0L) n - 10_000 else n - rem
                val high = if (rem == 0L) n + 10_000 else low + 10_000
                Task(
                    topic = Topic.ZAHLENSTRAHL,
                    prompt = "Die Nachbarzahlen (Zehntausender) von ${formatNumber(n)}:",
                    kind = TaskKind.SLOTS,
                    slotLabels = listOf("links", "rechts"),
                    expected = listOf(low.toString(), high.toString())
                )
            }
            3 -> {
                val step = listOf(500L, 1000L, 2000L, 10_000L).random(rnd)
                val start = (1 + rnd.nextInt(90)) * step
                Task(
                    topic = Topic.ZAHLENSTRAHL,
                    prompt = "Ergänze die Zahlen an der Linie (gleichbleibende Schrittweite):",
                    details = listOf(
                        formatNumber(start) + "  ·  " + formatNumber(start + step) + "  ·  ?  ·  " +
                            formatNumber(start + 3 * step) + "  ·  ?"
                    ),
                    hint = "Rechne immer die gleiche Schrittweite dazu.",
                    kind = TaskKind.SLOTS,
                    slotLabels = listOf("3.", "5."),
                    expected = listOf((start + 2 * step).toString(), (start + 4 * step).toString())
                )
            }
            else -> {
                val n = randomNumber(6, zeroChance = 0.3)
                val successor = n + 1
                Task(
                    topic = Topic.ZAHLENSTRAHL,
                    prompt = "Nachfolger:",
                    details = listOf("Was kommt nach ${formatNumber(n)}?"),
                    kind = TaskKind.NUMBER,
                    expected = listOf(successor.toString())
                )
            }
        }
    }

    // ---------- 5. Rechenstrich ----------

    private fun rechenstrich(): Task {
        return if (rnd.nextBoolean()) {
            // schrittweise Addition: zweiten Zahler in H, Z, E zerlegen
            val a = 100 + rnd.nextInt(900)
            val b = 100 + rnd.nextInt(900)
            val steps = mutableListOf<Pair<Long, Long>>() // (plus, ergebnis)
            var cur = a.toLong()
            for (place in listOf(100L, 10L, 1L)) {
                val d = ((b.toLong() / place) % 10).toInt()
                if (d > 0) {
                    val plus = d * place
                    cur += plus
                    steps.add(plus to cur)
                }
            }
            Task(
                topic = Topic.RECHENSTRICH,
                prompt = "Rechne Schritt für Schritt am Rechenstrich (Zerlegung des zweiten Zahlers):",
                details = buildList {
                    add("$a + $b")
                    val path = StringBuilder(a.toString())
                    for ((plus, res) in steps) path.append("  →  +$plus  →  ?")
                    add(path.toString())
                },
                hint = "Erst die Hunderter, dann die Zehner, dann die Einer dazuzählen.",
                kind = TaskKind.SLOTS,
                slotLabels = steps.indices.map { "Zwischenstand ${it + 1}" },
                expected = steps.map { it.second.toString() }
            )
        } else {
            // ergänzen bis zum nächsten vollen Tausender
            val a = 200 + rnd.nextInt(4_600) // 200 … 4799
            val target = ((a / 1000) + 1) * 1000L
            val steps = mutableListOf<Pair<Long, Long>>()
            var cur = a.toLong()
            val toTen = (10 - a % 10) % 10
            if (toTen > 0) { cur += toTen; steps.add(toTen.toLong() to cur) }
            val toHundred = (100 - cur % 100) % 100
            if (toHundred > 0) { cur += toHundred; steps.add(toHundred.toLong() to cur) }
            val toThousand = target - cur
            if (toThousand > 0) steps.add(toThousand to target)
            Task(
                topic = Topic.RECHENSTRICH,
                prompt = "Ergänze bis zum nächsten vollen Tausender:",
                details = buildList {
                    add("$a + ? = $target")
                    val path = StringBuilder(a.toString())
                    for ((plus, _) in steps) path.append("  →  +$plus  →  ?")
                    add(path.toString())
                },
                hint = "Erst auf den nächsten Zehner, dann auf den nächsten Hunderter, dann auf den nächsten Tausender.",
                kind = TaskKind.SLOTS,
                slotLabels = steps.indices.map { "Schritt ${it + 1}" },
                expected = steps.map { it.second.toString() }
            )
        }
    }

    // ---------- 6. Plättchen an der Stellentafel ----------

    private fun plaettchen(): Task {
        val n = randomNumber(6, zeroChance = 0.4)
        return when (rnd.nextInt(3)) {
            0 -> { // Hunderter dazulegen
                val k = 1 + rnd.nextInt(3)
                Task(
                    topic = Topic.PLAETTCHEN,
                    prompt = "Du legst die Zahl ${formatNumber(n)} in der Stellentafel. Danach legst du $k Hunderterplättchen in die Spalte H dazu. Welche Zahl liegt jetzt auf der Stellentafel?",
                    hint = "Hunderterplättchen = 100. Addiere $k × 100.",
                    expected = listOf((n + 100L * k).toString())
                )
            }
            1 -> { // Zehner wegnehmen
                val z = digitAt(n, 10)
                if (z == 0) return plaettchen()
                val k = 1 + rnd.nextInt(z)
                Task(
                    topic = Topic.PLAETTCHEN,
                    prompt = "Du legst die Zahl ${formatNumber(n)}. Nimmst du $k Zehnerplättchen aus der Spalte Z weg? Welche Zahl liegt jetzt auf der Stellentafel?",
                    hint = "Zehnerplättchen = 10. Subtrahiere $k × 10.",
                    expected = listOf((n - 10L * k).toString())
                )
            }
            else -> { // Tausender weg, Hunderter dazu
                val t = digitAt(n, 1000)
                if (t == 0) return plaettchen()
                val k = 1 + rnd.nextInt(t)
                val h = 1 + rnd.nextInt(9)
                Task(
                    topic = Topic.PLAETTCHEN,
                    prompt = "Du legst die Zahl ${formatNumber(n)}. Nimmst du $k Tausenderplättchen aus der Spalte T weg und legst $h Hunderterplättchen in die Spalte H dazu? Welche Zahl liegt jetzt auf der Stellentafel?",
                    hint = "Weg: $k × 1000. Dazu: $h × 100.",
                    expected = listOf((n - 1000L * k + 100L * h).toString())
                )
            }
        }
    }

    // ---------- 7. Sachaufgaben ----------

    private fun sachaufgabe(): Task {
        val cities = listOf("München", "Berlin", "Hamburg", "Köln", "Frankfurt", "Stuttgart", "Leipzig", "Dresden")
        return when (rnd.nextInt(3)) {
            0 -> {
                val a = 200_000L + rnd.nextInt(800_000)
                val b = 100_000L + rnd.nextInt(800_000)
                val c1 = cities.random(rnd); var c2 = cities.random(rnd)
                while (c2 == c1) c2 = cities.random(rnd)
                Task(
                    topic = Topic.SACHAUFGABEN,
                    prompt = "$c1 hat ${formatNumber(a)} Einwohner. $c2 hat ${formatNumber(b)} Einwohner. Wie viele Einwohner haben $c1 und $c2 zusammen?",
                    hint = "Addiere beide Einwohnerzahlen.",
                    expected = listOf((a + b).toString())
                )
            }
            1 -> {
                val soll = 500_000L + rnd.nextInt(2_000_000)
                val hat = 100_000L + rnd.nextInt((soll - 100_000L).toInt())
                Task(
                    topic = Topic.SACHAUFGABEN,
                    prompt = "Für einen Schulausflug sollen ${formatNumber(soll)} Euro eingesammelt werden. Die Schule hat bereits ${formatNumber(hat)} Euro eingenommen. Wie viel Euro fehlen noch?",
                    hint = "Rechne: Soll − bereits eingenommen.",
                    expected = listOf((soll - hat).toString())
                )
            }
            else -> {
                val gesamt = 300_000L + rnd.nextInt(400_000)
                val tag1 = 50_000L + rnd.nextInt(150_000)
                val tag2 = 50_000L + rnd.nextInt(150_000)
                Task(
                    topic = Topic.SACHAUFGABEN,
                    prompt = "Ein Buchhalter muss ${formatNumber(gesamt)} Rechnungen prüfen. Am ersten Tag prüft er ${formatNumber(tag1)}, am zweiten Tag ${formatNumber(tag2)} Rechnungen. Wie viele muss er noch prüfen?",
                    hint = "Zuerst die beiden Tage addieren, dann vom Total abziehen.",
                    expected = listOf((gesamt - tag1 - tag2).toString())
                )
            }
        }
    }

    companion object {
        /** 635209 -> "635 209" */
        fun formatNumber(n: Long): String {
            val s = n.toString()
            val sb = StringBuilder()
            val fromRight = s.length % 3
            for ((i, c) in s.withIndex()) {
                if (i != 0 && (i - fromRight) % 3 == 0) sb.append(' ')
                sb.append(c)
            }
            return sb.toString()
        }
    }
}