package com.chanuk.mathe.ui

import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Scaffold
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.chanuk.mathe.ui.Screen as UiScreen

@Composable
fun AppRoot(viewModel: MainViewModel, modifier: Modifier = Modifier) {
    Scaffold(modifier = modifier) { padding ->
        when (val screen = viewModel.screen.value) {
            is UiScreen.Home -> HomeScreen(
                modifier = Modifier.padding(padding),
                viewModel = viewModel
            )
            is UiScreen.Training -> TrainingScreen(
                modifier = Modifier.padding(padding),
                viewModel = viewModel
            )
            is UiScreen.Summary -> SummaryScreen(
                modifier = Modifier.padding(padding),
                viewModel = viewModel,
                topic = screen.topic,
                score = screen.score,
                total = screen.total
            )
            is UiScreen.Video -> VideoScreen(
                modifier = Modifier.padding(padding),
                viewModel = viewModel,
                video = screen.video
            )
        }
    }
}
