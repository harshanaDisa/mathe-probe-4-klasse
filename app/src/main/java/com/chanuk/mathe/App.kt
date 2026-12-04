package com.chanuk.mathe

import android.app.Application

/**
 * Application: holds nothing global for now; single-activity app.
 * Kept as an entry point for future initialization (analytics, crash reporting).
 */
class App : Application() {
    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    companion object {
        lateinit var instance: App private set
    }
}