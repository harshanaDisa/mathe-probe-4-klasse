package com.chanuk.mathe.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.clickable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.chanuk.mathe.data.Topic

@Composable
fun HomeScreen(modifier: Modifier = Modifier, viewModel: MainViewModel) {
    // re-read stats whenever a training session finished
    val stats = remember(viewModel.statsVersion.value) { viewModel.statsAll() }

    Column(
        modifier = modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(16.dp)
    ) {
        Text(
            text = "Matheprobe Trainer",
            style = MaterialTheme.typography.headlineMedium,
            fontWeight = FontWeight.Bold
        )
        Spacer(Modifier.height(4.dp))
        ExamBanner()
        Spacer(Modifier.height(16.dp))
        Text(
            text = "🎬 Erklärvideos mit Ton:",
            style = MaterialTheme.typography.titleMedium
        )
        Spacer(Modifier.height(8.dp))
        VideoCatalog.all.forEach { video ->
            Card(
                onClick = { viewModel.showVideo(video) },
                elevation = CardDefaults.cardElevation(defaultElevation = 2.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(14.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(text = "▶️", fontSize = 30.sp)
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(video.title, fontWeight = FontWeight.Bold, fontSize = 16.sp)
                        Text(video.desc, fontSize = 12.sp)
                    }
                }
            }
            Spacer(Modifier.height(10.dp))
        }
        HorizontalDivider(Modifier.padding(vertical = 8.dp))
        Text(
            text = "Wähle ein Thema:",
            style = MaterialTheme.typography.titleMedium
        )
        Spacer(Modifier.height(8.dp))
        Topic.entries.forEach { topic ->
            TopicCard(
                topic = topic,
                stats = stats[topic.id] ?: com.chanuk.mathe.data.TopicStats(),
                onClick = { viewModel.startTopic(topic) }
            )
            Spacer(Modifier.height(10.dp))
        }
        HorizontalDivider(Modifier.padding(vertical = 8.dp))
        var confirmReset by remember { mutableStateOf(false) }
        if (confirmReset) {
            Text("Wirklich alle Fortschritte löschen?")
            Row {
                Button(onClick = { viewModel.resetStats(); confirmReset = false }) { Text("Ja, löschen") }
                Spacer(Modifier.width(8.dp))
                TextButton(onClick = { confirmReset = false }) { Text("Abbrechen") }
            }
        } else {
            TextButton(onClick = { confirmReset = true }) { Text("Fortschritt zurücksetzen") }
        }
    }
}

@Composable
private fun ExamBanner() {
    Card(
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.primaryContainer)
    ) {
        Column(Modifier.padding(14.dp)) {
            Text(
                text = "📝 Matheprobe am 10.12.2026",
                fontWeight = FontWeight.Bold,
                fontSize = 16.sp
            )
            Text(
                text = "Zahlenraum bis 1 000 000 — jeden Tag ein bisschen üben und stark werden!",
                fontSize = 13.sp
            )
        }
    }
}

@Composable
private fun TopicCard(topic: Topic, stats: com.chanuk.mathe.data.TopicStats, onClick: () -> Unit) {
    Card(
        onClick = onClick,
        elevation = CardDefaults.cardElevation(defaultElevation = 2.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(text = topic.emoji, fontSize = 30.sp)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(topic.title, fontWeight = FontWeight.Bold, fontSize = 16.sp)
                Text(topic.desc, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(4.dp))
                Text(
                    text = "✓ ${stats.correct}   ✗ ${stats.wrong}   🔥 Beste Serie: ${stats.bestStreak}",
                    fontSize = 12.sp
                )
            }
        }
    }
}