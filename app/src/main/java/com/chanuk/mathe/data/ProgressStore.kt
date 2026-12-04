package com.chanuk.mathe.data

import android.content.Context
import org.json.JSONObject

data class TopicStats(
    val correct: Int = 0,
    val wrong: Int = 0,
    val bestStreak: Int = 0
)

/** Persists per-topic training stats as JSON in SharedPreferences. */
class ProgressStore(context: Context) {

    private val prefs = context.getSharedPreferences("mathe_progress", Context.MODE_PRIVATE)

    fun stats(topic: Topic): TopicStats {
        val obj = JSONObject(prefs.getString(KEY, "{}") ?: "{}")
        val t = obj.optJSONObject(topic.id) ?: return TopicStats()
        return TopicStats(
            correct = t.optInt("correct", 0),
            wrong = t.optInt("wrong", 0),
            bestStreak = t.optInt("bestStreak", 0)
        )
    }

    fun allStats(): Map<String, TopicStats> {
        val obj = JSONObject(prefs.getString(KEY, "{}") ?: "{}")
        return Topic.entries.associate { topic ->
            val t = obj.optJSONObject(topic.id)
            topic.id to TopicStats(
                correct = t?.optInt("correct", 0) ?: 0,
                wrong = t?.optInt("wrong", 0) ?: 0,
                bestStreak = t?.optInt("bestStreak", 0) ?: 0
            )
        }
    }

    /** Records one answered task; updates best streak. */
    fun record(topic: Topic, correct: Boolean, streak: Int) {
        val obj = JSONObject(prefs.getString(KEY, "{}") ?: "{}")
        val t = obj.optJSONObject(topic.id) ?: JSONObject()
        if (correct) t.put("correct", t.optInt("correct", 0) + 1)
        else t.put("wrong", t.optInt("wrong", 0) + 1)
        if (streak > t.optInt("bestStreak", 0)) t.put("bestStreak", streak)
        obj.put(topic.id, t)
        prefs.edit().putString(KEY, obj.toString()).apply()
    }

    fun reset() {
        prefs.edit().remove(KEY).apply()
    }

    companion object {
        private const val KEY = "stats"
    }
}