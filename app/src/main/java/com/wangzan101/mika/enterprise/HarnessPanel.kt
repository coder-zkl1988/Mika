package com.wangzan101.mika.enterprise

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.R
import com.wangzan101.mika.core.model.ModelRole
import com.wangzan101.mika.settings.ProviderStore
import com.wangzan101.mika.settings.ui.models.AndroidSignInBrowser
import com.wangzan101.mika.ui.components.*
import com.wangzan101.mika.ui.theme.*

/** All entry points share the application login, even while the browser owns the foreground. */
@Composable
internal fun HarnessEntry(compact: Boolean = false) {
    val app = LocalContext.current.applicationContext as? IYoungApp ?: return
    val account = app.harness
    val state by account.state.collectAsState()
    var open by rememberSaveable { mutableStateOf(false) }
    val c = IYoungTheme.colors
    val user = state.identity
    Row(
        Modifier.fillMaxWidth().padding(bottom = if (compact) 0.dp else 12.dp)
            .cardSurface(c).clip(IYoungShapes.Card).clickable { open = true }
            .testTag("harness-account").padding(horizontal = 15.dp, vertical = 13.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        IYoungMark(30.dp)
        Column(Modifier.weight(1f)) {
            Text(user?.name ?: stringResource(R.string.harness_login), style = IYoungType.BodyStrong, color = c.ink,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(when {
                state.waiting -> stringResource(R.string.chatgpt_waiting)
                state.issue == HarnessIssue.LogoutUnconfirmed -> stringResource(R.string.harness_logout_unconfirmed)
                state.issue == HarnessIssue.Expired -> stringResource(R.string.chatgpt_fail_code_expired)
                user != null -> "${user.tenant} · $HARNESS_NAME"
                else -> HARNESS_NAME
            }, style = IYoungType.Caption, color = if (state.issue == HarnessIssue.LogoutUnconfirmed) c.warn else c.ink2,
                maxLines = if (state.issue == HarnessIssue.LogoutUnconfirmed) 3 else 1, overflow = TextOverflow.Ellipsis)
        }
        if (state.busy) CircularProgressIndicator(Modifier.size(18.dp), color = c.ink, strokeWidth = 2.dp)
        else RowChevron()
    }
    if (open) HarnessPanel(app, account, state) { open = false }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun HarnessPanel(app: IYoungApp, account: HarnessAccount, state: HarnessState, dismiss: () -> Unit) {
    val c = IYoungTheme.colors
    val id = state.identity
    var server by rememberSaveable { mutableStateOf(HARNESS_ORIGIN) }
    var ticket by remember(state.waiting) { mutableStateOf("") }
    var confirmLogout by remember { mutableStateOf(false) }
    var editingHost by rememberSaveable { mutableStateOf(false) }
    val browser = remember(app) { AndroidSignInBrowser(app) }
    val failed = stringResource(R.string.harness_denied)
    IYoungSheet(onDismissRequest = dismiss) {
        Column(
            Modifier.fillMaxWidth().imePadding().verticalScroll(rememberScrollState())
                .padding(start = 20.dp, end = 20.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                if (id == null) {
                    IYoungWordmark(Modifier.weight(1f))
                } else {
                    IYoungMark(40.dp)
                    Column(Modifier.weight(1f)) {
                        Text(id.name, style = IYoungType.Title, color = c.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(id.tenant, style = IYoungType.Caption, color = c.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
                if (state.busy) CircularProgressIndicator(Modifier.size(20.dp), color = c.ink, strokeWidth = 2.dp)
            }
            state.issue?.let { Text(stringResource(issueLabel(it)), style = IYoungType.Caption, color = c.bad) }
            if (id == null) {
                if (state.waiting) {
                    Text(stringResource(R.string.chatgpt_waiting), style = IYoungType.Body, color = c.ink)
                    IYoungTextField(ticket, { ticket = it.take(256) }, Modifier.fillMaxWidth().testTag("harness-ticket"),
                        label = { Text(stringResource(R.string.connect_how_code)) },
                        singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Ascii, autoCorrectEnabled = false),
                        secret = true)
                    IYoungButton(stringResource(R.string.signin_continue), { account.submitTicket(ticket); ticket = "" },
                        Modifier.fillMaxWidth(), enabled = ticket.isNotBlank())
                } else if (!state.busy) {
                    Text(stringResource(R.string.harness_scope), style = IYoungType.Body, color = c.ink2)
                    if (editingHost) {
                        IYoungTextField(server, { server = it.take(512) }, Modifier.fillMaxWidth().testTag("harness-origin"),
                            label = { Text(stringResource(R.string.harness_server)) }, singleLine = true,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, autoCorrectEnabled = false))
                    } else {
                        Row(Modifier.fillMaxWidth().clip(IYoungShapes.Chip).background(c.fill)
                            .clickable { editingHost = true }.testTag("harness-edit-origin").padding(14.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Text(server, Modifier.weight(1f), style = IYoungType.Caption, color = c.ink2)
                            RowChevron()
                        }
                    }
                    IYoungButton(stringResource(R.string.harness_login), { account.start(server, browser, failed) },
                        Modifier.fillMaxWidth().testTag("harness-login"), enabled = server.isNotBlank())
                }
                if (state.busy) IYoungButton(stringResource(R.string.cancel), account::cancelLogin,
                    Modifier.fillMaxWidth(), kind = ButtonKind.Text)
            } else {
                Text(id.origin, style = IYoungType.Caption, color = c.ink2)
                HistoryEntry()
                HarnessCatalog(app.providers, id, account)
                IYoungButton(stringResource(R.string.chatgpt_sign_out), { confirmLogout = true },
                    Modifier.fillMaxWidth().testTag("harness-logout"), kind = ButtonKind.Text)
            }
        }
    }
    if (confirmLogout && id != null) IYoungDialog(
        onDismissRequest = { confirmLogout = false },
        title = { Text(stringResource(R.string.chatgpt_sign_out)) },
        text = { Text(stringResource(R.string.harness_logout_notice)) },
        confirmButton = { TextButton({ confirmLogout = false; account.signOut(); dismiss() }) { Text(stringResource(R.string.chatgpt_sign_out)) } },
        dismissButton = { TextButton({ confirmLogout = false }) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
private fun HarnessCatalog(store: ProviderStore, id: HarnessIdentity, account: HarnessAccount) {
    val c = IYoungTheme.colors
    val providers by store.providers.collectAsState()
    val roles by store.roles.collectAsState()
    val configs by store.configs.collectAsState()
    val selected = configs.firstOrNull { it.id == roles.main && it.providerId == id.providerId }?.model
    val catalog = providers.firstOrNull { it.id == id.providerId }?.models.orEmpty()
    val state by account.state.collectAsState()
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(stringResource(R.string.harness_models), Modifier.weight(1f), style = IYoungType.BodyStrong, color = c.ink)
        TextButton({ account.refresh() }, enabled = !state.busy, modifier = Modifier.testTag("harness-refresh")) {
            Text(stringResource(R.string.refresh))
        }
    }
    if (catalog.isEmpty() && !state.busy) Text(stringResource(R.string.harness_no_models), style = IYoungType.Caption, color = c.ink2)
    if (catalog.isNotEmpty()) GroupCard {
        catalog.forEachIndexed { index, item ->
            val usable = item.toolCalls == true
            val label = harnessModelLabel(item.id)
            val details = listOfNotNull(label.takeUnless { item.displayName == label },
                item.contextTokens?.let { "${it / 1024}K" },
                stringResource(R.string.harness_vision).takeIf { item.vision == true },
                stringResource(R.string.harness_no_tools).takeUnless { usable }).joinToString(" · ")
            RadioRow(
                item.displayName.ifBlank { label }, subtitle = details, first = index == 0,
                enabled = usable && state.catalogReady, selected = selected == item.id,
                onClick = { account.chooseMain(id, item.id) },
            )
        }
    }
}

private fun issueLabel(error: HarnessIssue) = when (error) {
    HarnessIssue.Address -> R.string.harness_address_error
    HarnessIssue.Incompatible, HarnessIssue.Disabled -> R.string.harness_version_error
    HarnessIssue.Denied, HarnessIssue.Cancelled -> R.string.harness_denied
    HarnessIssue.Timeout, HarnessIssue.Expired -> R.string.chatgpt_fail_code_expired
    HarnessIssue.Storage -> R.string.harness_storage
    HarnessIssue.LogoutUnconfirmed -> R.string.harness_logout_unconfirmed
    HarnessIssue.Server, HarnessIssue.Offline -> R.string.harness_unavailable
}
