package fr.lastapps.bulle

import android.content.Context

/** Petites listes partagées avec Flutter (numéros bloqués, conversations en sourdine). */
object Prefs {
    private fun p(ctx: Context) = ctx.getSharedPreferences("bulle", Context.MODE_PRIVATE)
    fun list(ctx: Context, name: String): Set<String> = p(ctx).getStringSet("l_$name", emptySet()) ?: emptySet()
    fun setList(ctx: Context, name: String, v: List<String>) {
        p(ctx).edit().putStringSet("l_$name", v.toSet()).apply()
    }
}
