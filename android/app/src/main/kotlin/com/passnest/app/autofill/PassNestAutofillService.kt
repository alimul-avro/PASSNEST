package com.passnest.app.autofill

import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.os.CancellationSignal
import android.service.autofill.AutofillService
import android.service.autofill.FillCallback
import android.service.autofill.FillRequest
import android.service.autofill.FillResponse
import android.service.autofill.SaveCallback
import android.service.autofill.SaveRequest
import androidx.annotation.RequiresApi
import java.util.concurrent.atomic.AtomicInteger

/**
 * Native Android Autofill Framework provider for PASSNEST.
 *
 * Security design:
 *  * Uses official Android Autofill APIs (never Accessibility services).
 *  * Never exposes decrypted passwords in [FillResponse]; every suggestion
 *    routes through an authenticated PendingIntent that verifies session state
 *    and domain match before releasing a single chosen credential.
 *  * Safely handles locked vault states, cold starts after app restart,
 *    multiple accounts per domain, multi-step login forms, and missing matches.
 *  * Never logs usernames, passwords, or form values.
 */
@RequiresApi(Build.VERSION_CODES.O)
class PassNestAutofillService : AutofillService() {

    private val requestCodeSeq = AtomicInteger(1000)

    override fun onFillRequest(
        request: FillRequest,
        cancellationSignal: CancellationSignal,
        callback: FillCallback,
    ) {
        if (cancellationSignal.isCanceled) {
            callback.onSuccess(null)
            return
        }

        val contexts = request.fillContexts
        if (contexts.isEmpty()) {
            callback.onSuccess(null)
            return
        }
        val structure = contexts.last().structure
        val form = AutofillStructureParser.parse(structure, packageName)
        if (form == null) {
            callback.onSuccess(null)
            return
        }

        val responseBuilder = FillResponse.Builder()
        var addedDatasets = 0

        if (AutofillBridgeState.isSessionActive()) {
            val matches = AutofillBridgeState.findMatchingSummaries(
                webDomain = form.webDomain,
                packageName = form.packageName,
            )

            for (match in matches.take(6)) {
                val sessionId = AutofillBridgeState.registerPendingSession(
                    form = form,
                    preselectedRecordId = match.id,
                )
                val sender = createAuthIntentSender(sessionId)
                val accountLabel = match.username.ifBlank {
                    match.email.ifBlank { form.displayTarget }
                }
                val dataset = AutofillDatasetFactory.buildAuthDataset(
                    context = this,
                    form = form,
                    title = "${match.title} · PASSNEST",
                    subtitle = "$accountLabel (${form.displayTarget})",
                    intentSender = sender,
                )
                if (dataset != null) {
                    responseBuilder.addDataset(dataset)
                    addedDatasets++
                }
            }

            if (matches.isEmpty()) {
                val sessionId = AutofillBridgeState.registerPendingSession(form = form)
                val sender = createAuthIntentSender(sessionId)
                val dataset = AutofillDatasetFactory.buildAuthDataset(
                    context = this,
                    form = form,
                    title = "PASSNEST · No match for ${form.displayTarget}",
                    subtitle = "Tap to open PASSNEST and choose a saved item",
                    intentSender = sender,
                )
                if (dataset != null) {
                    responseBuilder.addDataset(dataset)
                    addedDatasets++
                }
            } else {
                // Also offer an explicit vault picker entry when multiple or custom accounts are needed.
                val sessionId = AutofillBridgeState.registerPendingSession(form = form)
                val sender = createAuthIntentSender(sessionId)
                val pickerDataset = AutofillDatasetFactory.buildAuthDataset(
                    context = this,
                    form = form,
                    title = "Open PASSNEST vault…",
                    subtitle = "Choose another saved account for ${form.displayTarget}",
                    intentSender = sender,
                )
                if (pickerDataset != null) {
                    responseBuilder.addDataset(pickerDataset)
                    addedDatasets++
                }
            }
        } else {
            // Vault is locked (or cold-started after restart): require authentication first.
            val sessionId = AutofillBridgeState.registerPendingSession(form = form)
            val sender = createAuthIntentSender(sessionId)
            val lockedDataset = AutofillDatasetFactory.buildAuthDataset(
                context = this,
                form = form,
                title = "Unlock PASSNEST to autofill",
                subtitle = "Authenticate for ${form.displayTarget}",
                intentSender = sender,
            )
            if (lockedDataset != null) {
                responseBuilder.addDataset(lockedDataset)
                addedDatasets++
            }
        }

        if (addedDatasets == 0 || cancellationSignal.isCanceled) {
            callback.onSuccess(null)
            return
        }

        callback.onSuccess(responseBuilder.build())
    }

    override fun onSaveRequest(request: SaveRequest, callback: SaveCallback) {
        // Explicit vault-only saving is enforced by PASSNEST's security design
        // so credentials are never saved silently without user confirmation.
        callback.onSuccess()
    }

    private fun createAuthIntentSender(sessionId: String) =
        PendingIntent.getActivity(
            this,
            requestCodeSeq.incrementAndGet(),
            Intent(this, AutofillDispatchActivity::class.java).apply {
                putExtra(AutofillDispatchActivity.EXTRA_SESSION_ID, sessionId)
            },
            PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_MUTABLE,
        ).intentSender
}
