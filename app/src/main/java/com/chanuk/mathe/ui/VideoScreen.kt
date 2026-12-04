package com.chanuk.mathe.ui

import androidx.annotation.RawRes
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.MediaItem
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.PlayerView
import com.chanuk.mathe.R

/** Explains one topic with a short video; narration is in German. */
data class ExplainerVideo(
    val title: String,
    @RawRes val resId: Int,
    val desc: String
)

/** All bundled explainer videos, one per training topic. */
object VideoCatalog {
    val all = listOf(
        ExplainerVideo(
            "Addieren am Rechenstrich", R.raw.rechenstrich,
            "306 + 333 Schritt für Schritt: erst Hunderte, dann Zehner, dann Einer."
        ),
        ExplainerVideo(
            "Zahlendiktat", R.raw.zahlendiktat,
            "Wortzahl in Ziffern schreiben — und an Nullen als Platzhalter denken."
        ),
        ExplainerVideo(
            "Zahl zerlegen", R.raw.zahl_zerlegen,
            "Stellenwerte als Plusaufgabe: 253 = 200 + 50 + 3 — und umgekehrt."
        ),
        ExplainerVideo(
            "Stellentafel", R.raw.stellentafel,
            "Zahlen an der Stellentafel ablesen: HT, ZT, T, H, Z, E."
        ),
        ExplainerVideo(
            "Zahlenstrahl", R.raw.zahlenstrahl,
            "Vorgänger und Nachfolger finden: plus eins oder minus eins."
        ),
        ExplainerVideo(
            "Plättchen", R.raw.plaettchen,
            "Hunderter-, Zehner- und Tausenderplättchen an der Stellentafel legen."
        ),
        ExplainerVideo(
            "Sachaufgaben", R.raw.sachaufgaben,
            "Erst die Frage unterstreichen, dann addieren oder subtrahieren."
        )
    )
}

@Composable
fun VideoScreen(modifier: Modifier = Modifier, viewModel: MainViewModel, video: ExplainerVideo) {
    val app = LocalContext.current.applicationContext
    val player = ExoPlayer.Builder(app).build()

    DisposableEffect(player, video) {
        val item = MediaItem.fromUri("android.resource://${app.packageName}/${video.resId}")
        player.setMediaItem(item)
        player.prepare()
        player.playWhenReady = true
        onDispose { player.release() }
    }

    Column(modifier = modifier.fillMaxSize().padding(16.dp)) {
        Button(onClick = { viewModel.backHome() }) { Text("← Zurück") }
        Spacer(Modifier.height(8.dp))
        Text(
            text = "🎬 ${video.title}",
            style = MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.Bold
        )
        Text(video.desc, fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Spacer(Modifier.height(12.dp))
        AndroidView(
            modifier = Modifier.fillMaxWidth().aspectRatio(16f / 9f),
            factory = { ctx ->
                PlayerView(ctx).apply {
                    useController = true
                    setPlayer(player)
                }
            }
        )
        Spacer(Modifier.height(16.dp))
        Text(
            text = "💡 Nach dem Video: Übe das Thema gleich hier in der App!",
            fontSize = 14.sp
        )
    }
}