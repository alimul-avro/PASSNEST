package com.passnest.app.autofill

import android.content.Context
import android.content.IntentSender
import android.os.Build
import android.service.autofill.Dataset
import android.service.autofill.Field
import android.service.autofill.Presentations
import android.view.autofill.AutofillValue
import android.widget.RemoteViews
import androidx.annotation.RequiresApi
import com.passnest.app.R

/**
 * Builds Android Autofill [Dataset] objects compatible with API 26–36.
 */
@RequiresApi(Build.VERSION_CODES.O)
object AutofillDatasetFactory {

    fun createPresentation(
        context: Context,
        title: String,
        subtitle: String,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.autofill_item)
        views.setTextViewText(R.id.autofill_title, title)
        views.setTextViewText(R.id.autofill_subtitle, subtitle)
        return views
    }

    /**
     * Builds an authenticated placeholder dataset that launches PASSNEST
     * before any secret value is released.
     */
    fun buildAuthDataset(
        context: Context,
        form: ParsedAutofillForm,
        title: String,
        subtitle: String,
        intentSender: IntentSender,
    ): Dataset? {
        val ids = form.allTargetIds
        if (ids.isEmpty()) return null
        val presentation = createPresentation(context, title, subtitle)

        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val presentations = Presentations.Builder()
                .setMenuPresentation(presentation)
                .build()
            val builder = Dataset.Builder(presentations)
            for (id in ids) {
                builder.setField(id, Field.Builder().build())
            }
            builder.setAuthentication(intentSender)
            builder.build()
        } else {
            @Suppress("DEPRECATION")
            val builder = Dataset.Builder(presentation)
            for (id in ids) {
                @Suppress("DEPRECATION")
                builder.setValue(id, null)
            }
            builder.setAuthentication(intentSender)
            builder.build()
        }
    }

    /**
     * Builds a concrete filled [Dataset] returned via
     * [android.view.autofill.AutofillManager.EXTRA_AUTHENTICATION_RESULT].
     */
    fun buildFilledDataset(
        context: Context,
        form: ParsedAutofillForm,
        credential: ResolvedAutofillCredential,
    ): Dataset? {
        val accountValue = credential.username.ifBlank { credential.email }
        val emailValue = credential.email.ifBlank { credential.username }
        val presentation = createPresentation(
            context,
            credential.title.ifBlank { "PASSNEST" },
            accountValue.ifBlank { form.displayTarget },
        )

        var populatedCount = 0

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val presentations = Presentations.Builder()
                .setMenuPresentation(presentation)
                .build()
            val builder = Dataset.Builder(presentations)

            if (accountValue.isNotEmpty()) {
                for (id in form.usernameIds) {
                    builder.setField(
                        id,
                        Field.Builder()
                            .setValue(AutofillValue.forText(accountValue))
                            .build(),
                    )
                    populatedCount++
                }
            }
            if (emailValue.isNotEmpty()) {
                for (id in form.emailIds) {
                    builder.setField(
                        id,
                        Field.Builder()
                            .setValue(AutofillValue.forText(emailValue))
                            .build(),
                    )
                    populatedCount++
                }
            }
            if (credential.password.isNotEmpty()) {
                for (id in form.passwordIds) {
                    builder.setField(
                        id,
                        Field.Builder()
                            .setValue(AutofillValue.forText(credential.password))
                            .build(),
                    )
                    populatedCount++
                }
            }
            return if (populatedCount > 0) builder.build() else null
        } else {
            @Suppress("DEPRECATION")
            val builder = Dataset.Builder(presentation)

            if (accountValue.isNotEmpty()) {
                for (id in form.usernameIds) {
                    @Suppress("DEPRECATION")
                    builder.setValue(id, AutofillValue.forText(accountValue))
                    populatedCount++
                }
            }
            if (emailValue.isNotEmpty()) {
                for (id in form.emailIds) {
                    @Suppress("DEPRECATION")
                    builder.setValue(id, AutofillValue.forText(emailValue))
                    populatedCount++
                }
            }
            if (credential.password.isNotEmpty()) {
                for (id in form.passwordIds) {
                    @Suppress("DEPRECATION")
                    builder.setValue(id, AutofillValue.forText(credential.password))
                    populatedCount++
                }
            }
            return if (populatedCount > 0) builder.build() else null
        }
    }
}
