package com.passnest.app.autofill

import android.app.assist.AssistStructure
import android.os.Build
import android.text.InputType
import android.view.View
import android.view.autofill.AutofillId
import androidx.annotation.RequiresApi

/** A login as the person typed it. */
class TypedLogin(val username: String, val password: String)

/**
 * Parsed login form metadata extracted from an Android [AssistStructure].
 *
 * Security: only collects structural identifiers ([AutofillId]), web domain,
 * and package name. Values are read in [AutofillStructureParser.readTyped]
 * only, after the person agreed to save a login.
 */
@RequiresApi(Build.VERSION_CODES.O)
data class ParsedAutofillForm(
    val packageName: String,
    val webDomain: String?,
    val webScheme: String?,
    val usernameIds: List<AutofillId>,
    val emailIds: List<AutofillId>,
    val passwordIds: List<AutofillId>,
) {
    val allTargetIds: List<AutofillId>
        get() = (usernameIds + emailIds + passwordIds).distinct()

    val hasLoginFields: Boolean
        get() = passwordIds.isNotEmpty() ||
            usernameIds.isNotEmpty() ||
            emailIds.isNotEmpty()

    val effectiveUrl: String?
        get() {
            val domain = webDomain?.trim().orEmpty()
            if (domain.isEmpty()) return null
            val scheme = webScheme?.trim().takeUnless { it.isNullOrEmpty() } ?: "https"
            return if (domain.contains("://")) domain else "$scheme://$domain"
        }

    val displayTarget: String
        get() = webDomain?.takeIf { it.isNotBlank() } ?: packageName
}

@RequiresApi(Build.VERSION_CODES.O)
object AutofillStructureParser {

    private val ignoredKeywords = listOf(
        "search", "query", "find", "filter", "otp", "totp", "verification",
        "captcha", "promo", "coupon", "card", "credit", "cvv", "cvc",
        "postal", "zipcode", "zip_code", "address", "comment", "message",
    )

    private val passwordKeywords = listOf(
        "password", "passwd", "passcode", "pwd", "current-password",
        "new-password", "login_pass", "user_pass",
    )

    private val emailKeywords = listOf(
        "email", "e-mail", "mail", "emailaddress", "email_address",
    )

    private val usernameKeywords = listOf(
        "username", "user_name", "userid", "user_id", "login", "account",
        "identifier", "signin", "sign_in", "handle", "member",
    )

    /**
     * Parses the provided [AssistStructure] and identifies username, email, and
     * password autofill targets without inspecting sensitive text values.
     */
    fun parse(structure: AssistStructure, ownPackageName: String): ParsedAutofillForm? {
        val packageName = structure.activityComponent?.packageName?.trim().orEmpty()
        if (packageName.isEmpty() || packageName == ownPackageName) {
            return null
        }

        val usernameIds = mutableListOf<AutofillId>()
        val emailIds = mutableListOf<AutofillId>()
        val passwordIds = mutableListOf<AutofillId>()
        var webDomain: String? = null
        var webScheme: String? = null
        var detectedPackageName = packageName

        val windowCount = structure.windowNodeCount
        for (i in 0 until windowCount) {
            val windowNode = structure.getWindowNodeAt(i)
            val root = windowNode.rootViewNode ?: continue
            traverseNode(
                node = root,
                usernameIds = usernameIds,
                emailIds = emailIds,
                passwordIds = passwordIds,
                onDomain = { domain, scheme ->
                    if (webDomain.isNullOrBlank() && !domain.isNullOrBlank()) {
                        webDomain = domain.trim()
                        if (!scheme.isNullOrBlank()) {
                            webScheme = scheme.trim()
                        }
                    }
                },
                onIdPackage = { pkg ->
                    if (pkg.isNotBlank() && pkg != "android" && pkg != ownPackageName) {
                        if (detectedPackageName == "android" || detectedPackageName.isBlank()) {
                            detectedPackageName = pkg
                        }
                    }
                },
            )
        }

        if (detectedPackageName == ownPackageName) {
            return null
        }

        val form = ParsedAutofillForm(
            packageName = detectedPackageName,
            webDomain = webDomain,
            webScheme = webScheme,
            usernameIds = usernameIds.distinct(),
            emailIds = emailIds.distinct(),
            passwordIds = passwordIds.distinct(),
        )

        return if (form.hasLoginFields) form else null
    }

    /** Reads the login out of the screens of one autofill session. */
    fun readTyped(structures: List<AssistStructure>, ownPackageName: String): TypedLogin? {
        var username = ""
        var password = ""
        for (structure in structures) {
            val form = parse(structure, ownPackageName) ?: continue
            fun valueOf(ids: List<AutofillId>): String? {
                for (i in 0 until structure.windowNodeCount) {
                    val root = structure.getWindowNodeAt(i).rootViewNode ?: continue
                    findText(root, ids)?.let { return it }
                }
                return null
            }
            valueOf(form.usernameIds + form.emailIds)?.let { username = it }
            // The last one of several is the repeated new password.
            valueOf(form.passwordIds.reversed())?.let { password = it }
        }
        return if (password.isEmpty()) null else TypedLogin(username.trim(), password)
    }

    private fun findText(node: AssistStructure.ViewNode, ids: List<AutofillId>): String? {
        if (node.autofillId in ids) {
            val value = node.autofillValue
            if (value != null && value.isText && value.textValue.isNotEmpty()) {
                return value.textValue.toString()
            }
        }
        for (i in 0 until node.childCount) {
            val child = node.getChildAt(i) ?: continue
            findText(child, ids)?.let { return it }
        }
        return null
    }

    private fun traverseNode(
        node: AssistStructure.ViewNode,
        usernameIds: MutableList<AutofillId>,
        emailIds: MutableList<AutofillId>,
        passwordIds: MutableList<AutofillId>,
        onDomain: (String?, String?) -> Unit,
        onIdPackage: (String) -> Unit,
    ) {
        val domain = node.webDomain
        if (!domain.isNullOrBlank()) {
            val scheme = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                node.webScheme
            } else {
                "https"
            }
            onDomain(domain, scheme)
        }
        val idPkg = node.idPackage
        if (!idPkg.isNullOrBlank()) {
            onIdPackage(idPkg)
        }

        val autofillId = node.autofillId
        if (autofillId != null && isEditableField(node)) {
            classifyField(node, autofillId, usernameIds, emailIds, passwordIds)
        }

        val childCount = node.childCount
        for (i in 0 until childCount) {
            val child = node.getChildAt(i) ?: continue
            traverseNode(child, usernameIds, emailIds, passwordIds, onDomain, onIdPackage)
        }
    }

    private fun isEditableField(node: AssistStructure.ViewNode): Boolean {
        if (node.visibility != View.VISIBLE) {
            return false
        }
        if (node.autofillType == View.AUTOFILL_TYPE_TEXT) {
            return true
        }
        val htmlTag = node.htmlInfo?.tag?.lowercase()
        if (htmlTag == "input") {
            val typeAttr = htmlAttr(node, "type")?.lowercase().orEmpty()
            return typeAttr.isEmpty() ||
                typeAttr == "text" ||
                typeAttr == "email" ||
                typeAttr == "password" ||
                typeAttr == "tel" ||
                typeAttr == "username"
        }
        val className = node.className?.lowercase().orEmpty()
        return className.contains("edittext") || className.contains("autocompletetextview")
    }

    private fun classifyField(
        node: AssistStructure.ViewNode,
        id: AutofillId,
        usernameIds: MutableList<AutofillId>,
        emailIds: MutableList<AutofillId>,
        passwordIds: MutableList<AutofillId>,
    ) {
        // 1. Official Android / W3C autofillHints take top priority.
        val hints = node.autofillHints?.map { it.lowercase().trim() }.orEmpty()
        if (hints.any { it == View.AUTOFILL_HINT_PASSWORD || it.contains("password") }) {
            passwordIds.add(id)
            return
        }
        if (hints.any { it == View.AUTOFILL_HINT_EMAIL_ADDRESS || it == "email" }) {
            emailIds.add(id)
            return
        }
        if (hints.any { it == View.AUTOFILL_HINT_USERNAME || it == "username" }) {
            usernameIds.add(id)
            return
        }

        // 2. HTML input attributes (browsers / WebViews).
        val htmlType = htmlAttr(node, "type")?.lowercase().orEmpty()
        val htmlAutocomplete = htmlAttr(node, "autocomplete")?.lowercase().orEmpty()
        if (htmlType == "password" || htmlAutocomplete.contains("password")) {
            passwordIds.add(id)
            return
        }
        if (htmlType == "email" || htmlAutocomplete == "email") {
            emailIds.add(id)
            return
        }
        if (htmlAutocomplete == "username") {
            usernameIds.add(id)
            return
        }

        // 3. Android InputType variation flags.
        val inputType = node.inputType
        val inputClass = inputType and InputType.TYPE_MASK_CLASS
        val variation = inputType and InputType.TYPE_MASK_VARIATION
        if (inputClass == InputType.TYPE_CLASS_TEXT) {
            if (variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
                variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD ||
                variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD
            ) {
                passwordIds.add(id)
                return
            }
            if (variation == InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS ||
                variation == InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS
            ) {
                emailIds.add(id)
                return
            }
        } else if (inputClass == InputType.TYPE_CLASS_NUMBER &&
            variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD
        ) {
            passwordIds.add(id)
            return
        }

        // 4. Heuristic structural metadata (never inspect entered text).
        val signals = buildList {
            node.idEntry?.let { add(it.lowercase()) }
            node.hint?.let { add(it.lowercase()) }
            node.contentDescription?.toString()?.let { add(it.lowercase()) }
            htmlAttr(node, "id")?.let { add(it.lowercase()) }
            htmlAttr(node, "name")?.let { add(it.lowercase()) }
            htmlAttr(node, "placeholder")?.let { add(it.lowercase()) }
            htmlAttr(node, "aria-label")?.let { add(it.lowercase()) }
        }
        if (signals.isEmpty()) {
            return
        }
        val combined = signals.joinToString(" ")
        if (ignoredKeywords.any { combined.contains(it) }) {
            return
        }
        if (passwordKeywords.any { combined.contains(it) }) {
            passwordIds.add(id)
            return
        }
        if (emailKeywords.any { combined.contains(it) }) {
            emailIds.add(id)
            return
        }
        if (usernameKeywords.any { combined.contains(it) }) {
            usernameIds.add(id)
        }
    }

    private fun htmlAttr(node: AssistStructure.ViewNode, key: String): String? {
        val attrs = node.htmlInfo?.attributes ?: return null
        for (pair in attrs) {
            if (pair.first.equals(key, ignoreCase = true)) {
                return pair.second
            }
        }
        return null
    }
}
