package com.chanuk.mathe.ui

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import com.chanuk.mathe.App
import com.chanuk.mathe.data.ProgressStore
import com.chanuk.mathe.data.Task
import com.chanuk.mathe.data.TaskGenerator
import com.chanuk.mathe.data.Topic
import com.chanuk.mathe.train.AnswerChecker

/** UI states of the single-activity app. */
sealed interface Screen {
    data object Home : Screen
    data class Training(val topic: Topic) : Screen
    data class Summary(val topic: Topic, val score: Int, val total: Int) : Screen
    data class Video(val video: ExplainerVideo) : Screen
}

/** Feedback shown after checking an answer. */
data class Feedback(
    val correct: Boolean,
    val solution: List<String>,
    val hint: String?
)

class MainViewModel(app: Application) : AndroidViewModel(app) {

    private val generator = TaskGenerator()
    private val store = ProgressStore(app)

    val screen = mutableStateOf<Screen>(Screen.Home)
    val sessionLength = 10

    // current training state
    val tasks = mutableStateListOf<Task>()
    val taskIndex = mutableStateOf(0)
    val answers = mutableStateOf(listOf(""))
    val feedback = mutableStateOf<Feedback?>(null)
    val score = mutableStateOf(0)
    private var streak = 0
    val checked = mutableStateOf(false)

    // stats for home screen
    val statsVersion = mutableStateOf(0)

    fun statsAll(): Map<String, com.chanuk.mathe.data.TopicStats> = store.allStats()

    val currentTask: Task?
        get() = tasks.getOrNull(taskIndex.value)

    fun startTopic(topic: Topic) {
        tasks.clear()
        tasks.addAll(generator.generateSession(topic, sessionLength))
        taskIndex.value = 0
        score.value = 0
        streak = 0
        feedback.value = null
        checked.value = false
        answers.value = List(currentTask?.slotCount ?: 1) { "" }
        screen.value = Screen.Training(topic)
    }

    fun setAnswer(index: Int, value: String) {
        answers.value = answers.value.toMutableList().also { it[index] = value }
    }

    fun submit() {
        val task = currentTask ?: return
        if (feedback.value != null) return
        val result = AnswerChecker.check(task, answers.value)
        if (result.correct) {
            score.value += 1
            streak += 1
        } else {
            streak = 0
        }
        store.record(task.topic, result.correct, streak)
        feedback.value = Feedback(result.correct, result.solution, task.hint)
        checked.value = true
    }

    fun next() {
        feedback.value = null
        checked.value = false
        val nextIndex = taskIndex.value + 1
        if (nextIndex >= tasks.size) {
            screen.value = Screen.Summary(
                topic = (screen.value as? Screen.Training)?.topic ?: Topic.ZAHDIKTAT,
                score = score.value,
                total = tasks.size
            )
            statsVersion.value += 1
        } else {
            taskIndex.value = nextIndex
            answers.value = List(currentTask?.slotCount ?: 1) { "" }
        }
    }

    fun showVideo(video: ExplainerVideo) {
        screen.value = Screen.Video(video)
    }

    fun backHome() {
        screen.value = Screen.Home
        statsVersion.value += 1
    }

    fun retryTopic() {
        val topic = (screen.value as? Screen.Summary)?.topic ?: return
        startTopic(topic)
    }

    fun resetStats() {
        store.reset()
        statsVersion.value += 1
    }
}