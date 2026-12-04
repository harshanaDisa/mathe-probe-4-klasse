package com.chanuk.mathe.train

import com.chanuk.mathe.data.Task
import com.chanuk.mathe.data.TaskKind

/** Checks a submitted answer against a task. */
object AnswerChecker {

    data class Result(
        val correct: Boolean,
        /** Per-slot correctness; single entry for NUMBER/SUMME tasks. */
        val slotResults: List<Boolean>,
        /** Human-readable correct answers (for feedback display). */
        val solution: List<String>
    )

    /** Removes all whitespace incl. non-breaking and narrow spaces. */
    fun normalize(raw: String): String =
        raw.filterNot { it.isWhitespace() || it == '\u00A0' || it == '\u202F' }

    fun check(task: Task, answers: List<String>): Result {
        val norm = answers.map { normalize(it) }
        val slotResults = when (task.kind) {
            TaskKind.NUMBER -> listOf(matches(task.expected[0], norm.getOrElse(0) { "" }))
            TaskKind.SUMME -> listOf(matchesSumme(task.expected[0], norm.getOrElse(0) { "" }))
            TaskKind.SLOTS -> task.expected.mapIndexed { i, exp ->
                matches(exp, norm.getOrElse(i) { "" })
            }
        }
        return Result(
            correct = slotResults.all { it },
            slotResults = slotResults,
            solution = task.expected.map { pretty(it) }
        )
    }

    private fun matches(expected: String, given: String): Boolean =
        given.isNotEmpty() && given == expected

    /** Sum task: all addends must be present exactly, order is irrelevant. */
    private fun matchesSumme(expected: String, given: String): Boolean {
        if (given.isEmpty()) return false
        val exp = expected.split("+").filter { it.isNotEmpty() }.sortedBy { it.toLongOrNull() ?: 0L }
        val got = given.split("+").filter { it.isNotEmpty() }
            .mapNotNull { it.toLongOrNull() }
            .sorted()
        if (got.size != exp.size) return false
        return got.map { it.toString() } == exp
    }

    private fun pretty(digits: String): String =
        digits.reversed().chunked(3).joinToString(" ").reversed()
}