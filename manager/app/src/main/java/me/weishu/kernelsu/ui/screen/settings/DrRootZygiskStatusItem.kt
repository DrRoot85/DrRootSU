package me.weishu.kernelsu.ui.screen.settings

import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Code
import androidx.compose.material.icons.filled.Info
import androidx.compose.ui.res.stringResource
import kotlinx.coroutines.launch
import me.weishu.kernelsu.R
import me.weishu.kernelsu.ui.component.dialog.ConfirmResult
import me.weishu.kernelsu.ui.component.dialog.rememberConfirmDialog
import me.weishu.kernelsu.ui.component.settings.SettingsItem
import me.weishu.kernelsu.ui.component.settings.SettingsSwitch
import me.weishu.kernelsu.ui.screen.builtinzygisk.PanelAction
import me.weishu.kernelsu.ui.screen.builtinzygisk.mapStatus

internal fun showDrRootZygiskRecovery(state: SettingsUiState) = state.drRootZygiskStatus?.startupBlocked == true

@Composable
internal fun DrRootZygiskStatusItem(state: SettingsUiState, actions: SettingsScreenActions) {
    val panel = state.drRootZygiskStatus?.takeUnless { state.drRootZygiskReadError }?.let { mapStatus(it, it.runtime) }
    val status = state.drRootZygiskStatus
    val scope = rememberCoroutineScope()
    val confirm = rememberConfirmDialog()
    val selectedAction = if (status?.enabled == true) PanelAction.Disable else PanelAction.Enable
    val consequence = stringResource(selectedAction.consequence)
    val title = stringResource(selectedAction.title)
    val summary = stringResource(panel?.phase?.title ?: if (state.isDrRootZygiskLoading) R.string.drroot_zygisk_loading else R.string.drroot_zygisk_read_error) +
        status?.let { "\n" + stringResource(if (it.enabled) R.string.drroot_zygisk_next_enabled else R.string.drroot_zygisk_next_disabled) }.orEmpty()
    SettingsSwitch(icon = Icons.Filled.Code, title = stringResource(R.string.settings_drroot_zygisk),
        summary = summary,
        checked = status?.enabled == true, enabled = !state.isDrRootZygiskWriting && panel?.canToggle == true,
        onCheckedChange = { checked -> scope.launch {
            if (confirm.awaitConfirm(title = title, content = consequence) is ConfirmResult.Confirmed) actions.onSetDrRootZygiskEnabled(checked)
        } })
    if (!state.isDrRootZygiskLoading) {
        SettingsItem(headlineContent = { Text(stringResource(R.string.uts_view_diagnostics)) },
            supportingContent = { Text(stringResource(if (showDrRootZygiskRecovery(state)) R.string.drroot_zygisk_recover_summary else R.string.settings_drroot_zygisk)) },
            leadingContent = { Icon(Icons.Filled.Info, null) },
            onClick = actions.onOpenDrRootZygisk)
    }
}
