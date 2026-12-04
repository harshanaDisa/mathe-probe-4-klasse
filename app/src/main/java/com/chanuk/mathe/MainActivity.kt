package com.chanuk.mathe

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.lifecycle.viewmodel.compose.viewModel
import com.chanuk.mathe.ui.AppRoot
import com.chanuk.mathe.ui.MainViewModel
import com.chanuk.mathe.ui.theme.MatheprobeTheme

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            MatheprobeTheme {
                val vm: MainViewModel = viewModel()
                AppRoot(viewModel = vm)
            }
        }
    }
}