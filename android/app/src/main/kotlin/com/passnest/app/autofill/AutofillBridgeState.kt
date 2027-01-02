package com.passnest.app.autofill

import android.os.Build
import android.os.SystemClock
import androidx.annotation.RequiresApi
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

/**
 * Non-secret descriptor of a login item synced while the vault is unlocked.
 *
 * Security invariant: passwords are NEVER stored here. Passwords are fetched
 * on-demand from the unlocked Dart VaultSession only after the user explicitly
 * selects an account and authenticates.
 */
data class CachedLoginSummary(
    val id: String,
    val title: String,
    val username: String,
    val email: String,
    val website: String,
    val normalizedHost: String?,
    val registrableDomain: String?,
    val androidPackages: List<String>,
    val favorite: Boolean,
)

data class ResolvedAutofillCredential(
    val title: String,
    val username: String,
    val email: String,
    val password: String,
)

@RequiresApi(Build.VERSION_CODES.O)
data class PendingAutofillSession(
    val requestId: String,
    val form: ParsedAutofillForm,
    val preselectedRecordId: String? = null,
    /** What the person typed, when Android asks to save it. Memory only. */
    val typed: TypedLogin? = null,
    val createdAtElapsedMs: Long = SystemClock.elapsedRealtime(),
)

/**
 * Process-local volatile bridge between [PassNestAutofillService],
 * [AutofillDispatchActivity], [AutofillAuthActivity], and Flutter's
 * [MainActivity] MethodChannel.
 *
 * Cleared immediately on vault lock, auto-lock expiry, or process termination.
 * Never writes anything to disk or Android logs.
 */
object AutofillBridgeState {

    @Volatile
    private var vaultUnlocked: Boolean = false

    @Volatile
    private var autoLockDeadlineElapsedMs: Long = 0L

    @Volatile
    private var summaries: List<CachedLoginSummary> = emptyList()

    /**
     * Callback registered by the live MainActivity Flutter engine to resolve a
     * single credential on demand after verifying domain match and auto-lock.
     */
    @Volatile
    var liveCredentialResolver: (
        (
            recordId: String,
            url: String?,
            androidPackage: String?,
            callback: (ResolvedAutofillCredential?) -> Unit,
        ) -> Unit
    )? = null

    private val pendingSessions = ConcurrentHashMap<String, Any>()

    fun updateUnlockedState(
        unlocked: Boolean,
        autoLockTimeoutMs: Long,
        items: List<CachedLoginSummary>,
    ) {
        if (!unlocked) {
            clearSession()
            return
        }
        vaultUnlocked = true
        autoLockDeadlineElapsedMs = if (autoLockTimeoutMs > 0L) {
            SystemClock.elapsedRealtime() + autoLockTimeoutMs
        } else {
            SystemClock.elapsedRealtime() + 5L * 60L * 1000L
        }
        summaries = items
    }

    fun touchActivity(autoLockTimeoutMs: Long) {
        if (!vaultUnlocked) return
        autoLockDeadlineElapsedMs = SystemClock.elapsedRealtime() +
            (if (autoLockTimeoutMs > 0L) autoLockTimeoutMs else 5L * 60L * 1000L)
    }

    fun clearSession() {
        vaultUnlocked = false
        autoLockDeadlineElapsedMs = 0L
        summaries = emptyList()
    }

    fun isSessionActive(): Boolean {
        if (!vaultUnlocked) return false
        if (SystemClock.elapsedRealtime() >= autoLockDeadlineElapsedMs) {
            clearSession()
            return false
        }
        return true
    }

    @RequiresApi(Build.VERSION_CODES.O)
    fun registerPendingSession(
        form: ParsedAutofillForm,
        preselectedRecordId: String? = null,
        typed: TypedLogin? = null,
    ): String {
        pruneStalePending()
        val id = UUID.randomUUID().toString()
        pendingSessions[id] = PendingAutofillSession(
            requestId = id,
            form = form,
            preselectedRecordId = preselectedRecordId,
            typed = typed,
        )
        return id
    }

    @RequiresApi(Build.VERSION_CODES.O)
    fun getPendingSession(requestId: String?): PendingAutofillSession? {
        if (requestId.isNullOrBlank()) return null
        return pendingSessions[requestId] as? PendingAutofillSession
    }

    fun removePendingSession(requestId: String?) {
        if (!requestId.isNullOrBlank()) {
            pendingSessions.remove(requestId)
        }
    }

    private fun pruneStalePending() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val cutoff = SystemClock.elapsedRealtime() - 5L * 60L * 1000L
        pendingSessions.entries.removeIf { entry ->
            val session = entry.value as? PendingAutofillSession
            session == null || session.createdAtElapsedMs < cutoff
        }
    }

    /**
     * Finds non-secret login summaries matching [webDomain] / [packageName]
     * using strict domain/package rules (no substring matching).
     */
    fun findMatchingSummaries(
        webDomain: String?,
        packageName: String,
    ): List<CachedLoginSummary> {
        if (!isSessionActive()) return emptyList()
        val targetHost = normalizeHost(webDomain)
        val targetReg = targetHost?.let { registrableDomain(it) }

        data class Scored(val item: CachedLoginSummary, val score: Int)
        val matches = mutableListOf<Scored>()

        for (item in summaries) {
            var bestScore = 0
            if (targetHost != null && item.normalizedHost != null) {
                val savedHost = item.normalizedHost
                when {
                    targetHost == savedHost -> bestScore = maxOf(bestScore, 100)
                    targetHost == "www.$savedHost" || savedHost == "www.$targetHost" ->
                        bestScore = maxOf(bestScore, 90)
                    targetReg != null && item.registrableDomain == targetReg -> {
                        if (targetHost.endsWith(".$savedHost") || savedHost.endsWith(".$targetHost")) {
                            bestScore = maxOf(bestScore, 75)
                        } else {
                            bestScore = maxOf(bestScore, 60)
                        }
                    }
                }
            }
            if (item.androidPackages.any { it == packageName }) {
                bestScore = maxOf(bestScore, 98)
            }
            if (bestScore > 0) {
                matches.add(Scored(item, bestScore))
            }
        }

        return matches
            .sortedWith(
                compareByDescending<Scored> { it.score }
                    .thenByDescending { it.item.favorite }
                    .thenBy { it.item.title.lowercase() },
            )
            .map { it.item }
    }

    private val multiPartSuffixes = setOf(
        "co.uk", "org.uk", "ac.uk", "gov.uk", "com.au", "net.au", "org.au",
        "co.jp", "ne.jp", "or.jp", "com.br", "com.cn", "com.hk", "com.sg",
        "co.in", "co.nz", "co.za", "com.bd", "com.mx", "com.tr", "com.tw",
        "github.io", "gitlab.io", "pages.dev", "netlify.app", "vercel.app",
        "herokuapp.com", "appspot.com", "firebaseapp.com", "web.app",
        "blogspot.com", "wordpress.com", "azurewebsites.net", "amazonaws.com",
    )

    private fun normalizeHost(raw: String?): String? {
        if (raw.isNullOrBlank()) return null
        var s = raw.trim().lowercase()
        val schemeIdx = s.indexOf("://")
        if (schemeIdx >= 0) {
            s = s.substring(schemeIdx + 3)
        }
        val slashIdx = s.indexOfAny(charArrayOf('/', '?', '#'))
        if (slashIdx >= 0) {
            s = s.substring(0, slashIdx)
        }
        val atIdx = s.lastIndexOf('@')
        if (atIdx >= 0) {
            s = s.substring(atIdx + 1)
        }
        val colonIdx = s.lastIndexOf(':')
        if (colonIdx >= 0 && !s.startsWith("[")) {
            s = s.substring(0, colonIdx)
        }
        s = s.trimEnd('.')
        return s.takeIf { it.isNotEmpty() }
    }

    private fun registrableDomain(host: String): String? {
        if (host == "localhost" || host.contains(':')) return null
        val labels = host.split('.')
        if (labels.size < 2) return null
        if (labels.all { it.toIntOrNull() in 0..255 } && labels.size == 4) {
            return null // IPv4
        }
        if (labels.size >= 3) {
            val last2 = labels.takeLast(2).joinToString(".")
            if (multiPartSuffixes.contains(last2)) {
                return labels.takeLast(3).joinToString(".")
            }
        }
        if (multiPartSuffixes.contains(host)) return null
        return labels.takeLast(2).joinToString(".")
    }
}
