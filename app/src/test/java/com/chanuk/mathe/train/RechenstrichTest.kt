package com.chanuk.mathe.train

import com.chanuk.mathe.data.Task
import com.chanuk.mathe.data.TaskGenerator
import com.chanuk.mathe.data.TaskKind
import com.chanuk.mathe.data.Topic
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RechenstrichTest {

    @Test
    fun generatedStepsArePositiveAndMatchExpectedAnswers() {
        val generator = TaskGenerator(Random(0))
        var boundaryCases = 0

        repeat(10_000) {
            val task = generator.generate(Topic.RECHENSTRICH)
            assertEquals(TaskKind.SLOTS, task.kind)
            assertEquals(task.expected.size, task.slotLabels.size)
            assertEquals(2, task.details.size)

            val header = task.details[0]
            val entries = task.details[1].split("  →  ")
            assertEquals(1 + task.expected.size * 2, entries.size)

            var value = entries[0].toLong()
            task.expected.indices.forEach { index ->
                val step = entries[1 + index * 2]
                assertTrue("Expected positive step, got $step", step.startsWith("+"))
                val increment = step.drop(1).toLong()
                assertTrue("Step must be positive, got $step", increment > 0)
                assertEquals("?", entries[2 + index * 2])
                value += increment
                assertEquals(task.expected[index].toLong(), value)
            }

            if (header.contains(" + ? = ")) {
                val (startText, targetText) = header.split(" + ? = ")
                val start = startText.toLong()
                assertEquals(start, entries[0].toLong())
                assertEquals(targetText.toLong(), value)
                if (start in 901L..999L) boundaryCases++
            } else {
                val (startText, addendText) = header.split(" + ")
                val start = startText.toLong()
                assertEquals(start, entries[0].toLong())
                assertEquals(start + addendText.toLong(), value)
            }
        }

        assertTrue("Seed must exercise a boundary case", boundaryCases > 0)
    }

    @Test
    fun checksIntermediateAnswersAndGroupsThousandsInSolutions() {
        val task = Task(
            topic = Topic.RECHENSTRICH,
            prompt = "Schrittweise rechnen",
            kind = TaskKind.SLOTS,
            slotLabels = listOf("Zwischenstand 1", "Zwischenstand 2", "Zwischenstand 3"),
            expected = listOf("758", "1000", "12345")
        )

        val correct = AnswerChecker.check(task, listOf("758", "1000", "12345"))
        assertTrue(correct.correct)
        assertEquals(listOf("758", "1 000", "12 345"), correct.solution)

        val incorrect = AnswerChecker.check(task, listOf("758", "999", "12345"))
        assertFalse(incorrect.correct)
        assertEquals(listOf(true, false, true), incorrect.slotResults)
    }
}
