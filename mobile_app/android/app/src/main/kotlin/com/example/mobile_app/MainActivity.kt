package com.example.mobile_app

import android.content.Context
import android.content.res.Configuration
import android.graphics.drawable.ColorDrawable
import android.os.Bundle
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val PREFS_NAME = "leafittome_theme_prefs"
        private const val KEY_THEME_MODE = "theme_mode"
        private const val CHANNEL_NAME = "leafittome/theme"
        private const val LIGHT_BG_COLOR = 0xFFF6FAF6.toInt()
        private const val DARK_BG_COLOR = 0xFF101A15.toInt()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        val savedMode = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_THEME_MODE, "light") ?: "light"
        applyNativeTheme(savedMode)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                if (call.method == "setThemeMode") {
                    val mode = call.arguments as? String ?: "light"
                    getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        .edit()
                        .putString(KEY_THEME_MODE, mode)
                        .apply()
                    runOnUiThread { applyNativeTheme(mode) }
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun applyNativeTheme(mode: String) {
        val isDark = when (mode) {
            "dark" -> true
            "light" -> false
            else -> (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
                Configuration.UI_MODE_NIGHT_YES
        }

        val bgColor = if (isDark) DARK_BG_COLOR else LIGHT_BG_COLOR
        window.setBackgroundDrawable(ColorDrawable(bgColor))
        window.statusBarColor = bgColor
        window.navigationBarColor = bgColor

        val controller = WindowCompat.getInsetsController(window, window.decorView)
        controller.isAppearanceLightStatusBars = !isDark
        controller.isAppearanceLightNavigationBars = !isDark
    }
}
