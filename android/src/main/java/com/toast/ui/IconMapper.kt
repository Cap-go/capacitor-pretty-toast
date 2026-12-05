package com.toast.ui

import android.graphics.Color
import com.toast.R

/**
 * Resolves an iOS-style SF Symbol name (e.g. "checkmark.circle.fill") to a
 * bundled drawable resource + tint color.
 *
 * Matching works on the dot-separated parts of the name, not on substrings,
 * so "paperplane" is a send icon and "arrow.triangle.2.circlepath" a sync
 * icon rather than whatever keyword happens to appear inside them.
 */
object IconMapper {
    enum class Icon { CHECK, CANCEL, WARNING, INFO, FAVORITE, SYNC, SEND, ARROW_DOWN, ARROW_UP, MAIL, WIFI, TOUCH, BELL }

    /** Pure lookup, unit-tested without Android resources. */
    fun resolve(symbolName: String): Icon {
        val parts = symbolName.lowercase().split('.').filter { it.isNotEmpty() }.toSet()
        fun has(vararg names: String) = names.any { it in parts }
        return when {
            has("checkmark") -> Icon.CHECK
            has("xmark") -> Icon.CANCEL
            has("exclamationmark", "exclamation") -> Icon.WARNING
            has("info") -> Icon.INFO
            has("heart") -> Icon.FAVORITE
            // Refresh / sync / loading symbols are arrows too, so they come first.
            has("circlepath", "clockwise", "counterclockwise", "rotate") -> Icon.SYNC
            has("paperplane") -> Icon.SEND
            has("arrow") && has("down") -> Icon.ARROW_DOWN
            has("arrow") -> Icon.ARROW_UP
            has("envelope", "mail") -> Icon.MAIL
            has("wifi") -> Icon.WIFI
            has("hand", "tap") -> Icon.TOUCH
            else -> Icon.BELL
        }
    }

    fun map(symbolName: String): Pair<Int, Int> = when (resolve(symbolName)) {
        Icon.CHECK -> R.drawable.ic_check_circle to Color.parseColor("#4CAF50")
        Icon.CANCEL -> R.drawable.ic_cancel to Color.parseColor("#F44336")
        Icon.WARNING -> R.drawable.ic_warning to Color.parseColor("#FF9800")
        Icon.INFO -> R.drawable.ic_info to Color.parseColor("#2196F3")
        Icon.FAVORITE -> R.drawable.ic_favorite to Color.parseColor("#E91E63")
        Icon.SYNC -> R.drawable.ic_sync to Color.parseColor("#2196F3")
        Icon.SEND -> R.drawable.ic_send to Color.parseColor("#2196F3")
        Icon.ARROW_DOWN -> R.drawable.ic_arrow_downward to Color.parseColor("#2196F3")
        Icon.ARROW_UP -> R.drawable.ic_arrow_upward to Color.parseColor("#2196F3")
        Icon.MAIL -> R.drawable.ic_mail to Color.parseColor("#2196F3")
        Icon.WIFI -> R.drawable.ic_wifi to Color.WHITE
        Icon.TOUCH -> R.drawable.ic_touch_app to Color.WHITE
        Icon.BELL -> R.drawable.ic_notifications to Color.GRAY
    }
}
