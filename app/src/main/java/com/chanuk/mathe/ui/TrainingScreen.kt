package com.chanuk.mathe.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.chanuk.mathe.data.TaskKind
import com.chanuk.mathe.ui.theme.WrongRed

@Composable
fun TrainingScreen(modifier: Modifier = Modifier, viewModel: MainViewModel) {
    val task = viewModel.currentTask ?: return
    val feedback = viewModel.feedback.value
    val answers = viewModel.answers.value

    Column(
        modifier = modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(16.dp)
    ) {
        // header: topic, progress, score, back
        Row(verticalAlignment = Alignment.CenterVertically) {
            OutlinedButton(onClick = viewModel::backHome) { Text("← Zurück") }
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text("${task.topic.emoji} ${task.topic.title}", fontWeight = FontWeight.Bold)
                Text(
                    "Aufgabe ${viewModel.taskIndex.value + 1} von ${viewModel.tasks.size}   ·   Punkte: ${viewModel.score.value}",
                    fontSize = 12.sp
                )
            }
        }
        Spacer(Modifier.height(8.dp))
        LinearProgressIndicator(
            progress = { (viewModel.taskIndex.value + if (viewModel.checked.value) 1 else 0) / viewModel.tasks.size.toFloat() },
            modifier = Modifier.fillMaxWidth()
        )
        Spacer(Modifier.height(16.dp))

        // task card
        Card(elevation = CardDefaults.cardElevation(defaultElevation = 2.dp)) {
            Column(Modifier.fillMaxWidth().padding(16.dp)) {
                Text(task.prompt, style = MaterialTheme.typography.titleMedium)
                Spacer(Modifier.height(10.dp))
                task.details.forEach { line ->
                    Text(
                        text = line,
                        fontSize = 20.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.fillMaxWidth(),
                        textAlign = TextAlign.Center
                    )
                    Spacer(Modifier.height(4.dp))
                }
            }
        }
        Spacer(Modifier.height(16.dp))

        // answer inputs
        when (task.kind) {
            TaskKind.NUMBER, TaskKind.SUMME -> {
                OutlinedTextField(
                    value = answers.getOrElse(0) { "" },
                    onValueChange = { viewModel.setAnswer(0, it) },
                    label = {
                        Text(
                            when (task.kind) {
                                TaskKind.SUMME -> "Plusaufgabe, z. B. 600000+30000+200"
                                else -> "Deine Antwort"
                            }
                        )
                    },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    singleLine = true,
                    enabled = feedback == null,
                    modifier = Modifier.fillMaxWidth()
                )
            }
            TaskKind.SLOTS -> {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    task.slotLabels.forEachIndexed { i, label ->
                        Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.weight(1f)) {
                            Text(label, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                            OutlinedTextField(
                                value = answers.getOrElse(i) { "" },
                                onValueChange = { viewModel.setAnswer(i, it) },
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                                singleLine = true,
                                enabled = feedback == null,
                                textStyle = androidx.compose.ui.text.TextStyle(
                                    textAlign = TextAlign.Center,
                                    fontSize = 16.sp
                                ),
                                modifier = Modifier.fillMaxWidth()
                            )
                        }
                    }
                }
            }
        }
        Spacer(Modifier.height(16.dp))

        // feedback
        if (feedback != null) {
            val color = if (feedback.correct) MaterialTheme.colorScheme.primary else WrongRed
            Card(colors = CardDefaults.cardColors(containerColor = color.copy(alpha = 0.15f))) {
                Column(Modifier.fillMaxWidth().padding(14.dp)) {
                    Text(
                        text = if (feedback.correct) "Richtig! 🎉" else "Leider falsch.",
                        fontWeight = FontWeight.Bold,
                        color = color
                    )
                    if (!feedback.correct) {
                        Text("Richtige Lösung: ${feedback.solution.joinToString(", ")}")
                        feedback.hint?.let { Text("Tipp: $it", fontSize = 13.sp) }
                    }
                }
            }
            Spacer(Modifier.height(16.dp))
        }

        // actions
        if (feedback == null) {
            Button(
                onClick = viewModel::submit,
                enabled = answers.all { it.isNotBlank() },
                modifier = Modifier.fillMaxWidth()
            ) { Text("Prüfen") }
        } else {
            Button(
                onClick = viewModel::next,
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(if (viewModel.taskIndex.value + 1 >= viewModel.tasks.size) "Auswertung ansehen" else "Weiter →")
            }
        }
    }
}

@Composable
fun SummaryScreen(
    modifier: Modifier = Modifier,
    viewModel: MainViewModel,
    topic: com.chanuk.mathe.data.Topic,
    score: Int,
    total: Int
) {
    Box(
        modifier = modifier.fillMaxSize().padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(
                text = if (score == total) "🏆" else if (score >= total / 2) "🎉" else "💪",
                fontSize = 64.sp
            )
            Spacer(Modifier.height(12.dp))
            Text(
                text = "$topic.title — Auswertung",
                style = MaterialTheme.typography.titleLarge,
                fontWeight = FontWeight.Bold
            )
            Spacer(Modifier.height(8.dp))
            Text("Punkte: $score / $total", fontSize = 24.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(4.dp))
            Text(
                text = when {
                    score == total -> "Perfekt! So macht die Matheprobe keinen Stress mehr."
                    score >= total / 2 -> "Gut! Noch einmal üben und es wird perfekt."
                    else -> "Training macht stark. Probier es nochmal!"
                },
                textAlign = TextAlign.Center
            )
            Spacer(Modifier.height(24.dp))
            Button(onClick = viewModel::retryTopic, modifier = Modifier.fillMaxWidth()) {
                Text("Nochmal üben")
            }
            Spacer(Modifier.height(8.dp))
            OutlinedButton(onClick = viewModel::backHome, modifier = Modifier.fillMaxWidth()) {
                Text("Zurück zur Übersicht")
            }
        }
    }
}