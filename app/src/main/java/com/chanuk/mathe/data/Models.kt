package com.chanuk.mathe.data

/** Training topics taken from the Matheprobe Lernzettel (10.12.2026, Zahlenraum bis 1 000 000). */
enum class Topic(
    val id: String,
    val title: String,
    val emoji: String,
    val desc: String
) {
    ZAHDIKTAT("zahlendiktat", "Zahlendiktat", "🔢", "Schreibe große Zahlen in Ziffern – Achtung, die Nullen!"),
    ZERLEGEN("zerlegen", "Zahl zerlegen", "🧩", "Stellenwerte als Plusaufgabe – und zurück"),
    STELLENTAFEL("stellentafel", "Stellentafel", "📊", "Zahlen eintragen und von der Tafel ablesen"),
    ZAHLENSTRAHL("zahlenstrahl", "Zahlenstrahl", "📏", "Vorgänger, Nachfolger und Nachbarzahlen"),
    RECHENSTRICH("rechenstrich", "Rechenstrich", "➕", "Schrittweise rechnen mit großen Zahlen"),
    PLAETTCHEN("plaettchen", "Plättchen", "🟦", "An der Stellentafel: Plättchen dazu- oder wegnehmen"),
    SACHAUFGABEN("sachaufgaben", "Sachaufgaben", "📚", "Textaufgaben mit Frage, Rechnung und Antwortsatz");

    companion object {
        fun fromId(id: String): Topic = entries.first { it.id == id }
    }
}

/** How the answer fields of a task are checked. */
enum class TaskKind {
    /** One numeric field. */
    NUMBER,

    /** One field accepting a sum like 600000+30000+200 (order irrelevant). */
    SUMME,

    /** Several fields, one per column label (e.g. HT ZT T H Z E). */
    SLOTS
}

data class Task(
    val topic: Topic,
    /** Main instruction / story text shown above the input. */
    val prompt: String,
    /** Optional secondary lines (e.g. the given number, the table to read). */
    val details: List<String> = emptyList(),
    /** Optional tip, shown only after a wrong answer. */
    val hint: String? = null,
    val kind: TaskKind = TaskKind.NUMBER,
    /** Labels above each slot; empty for NUMBER/SUMME. */
    val slotLabels: List<String> = emptyList(),
    /** Expected normalized answers (digits only, no spaces). */
    val expected: List<String>
) {
    val slotCount: Int
        get() = when (kind) {
            TaskKind.NUMBER, TaskKind.SUMME -> 1
            TaskKind.SLOTS -> slotLabels.size
        }
}