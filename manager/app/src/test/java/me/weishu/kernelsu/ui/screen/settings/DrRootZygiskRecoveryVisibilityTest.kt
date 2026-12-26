package me.weishu.kernelsu.ui.screen.settings

import me.weishu.kernelsu.data.model.DrRootZygiskStatus
import org.json.JSONObject
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DrRootZygiskRecoveryVisibilityTest {
    @Test fun enabledBlockedStatusShowsRecovery() {
        val state = SettingsUiState(
            drRootZygiskStatus = status(enabled = true, startupBlocked = true),
        )
        assertTrue(showDrRootZygiskRecovery(state))
    }

    @Test fun healthyEnabledStatusDoesNotShowRecovery() {
        val state = SettingsUiState(
            drRootZygiskStatus = status(enabled = true, startupBlocked = false),
        )
        assertFalse(showDrRootZygiskRecovery(state))
    }

    private fun status(enabled: Boolean, startupBlocked: Boolean): DrRootZygiskStatus =
        DrRootZygiskStatus.fromJson(
            JSONObject(
                """
                {
                  "schema_version": 1,
                  "enabled": $enabled,
                  "engine_available": true,
                  "enable_blockers": ${if (startupBlocked) "[\"startup_protection\"]" else "[]"},
                  "external_providers": [],
                  "injection_state": "unverified",
                  "reboot_required": null,
                  "runtime": null,
                  "startup_failures": ${if (startupBlocked) 3 else 0},
                  "startup_blocked": $startupBlocked
                }
                """.trimIndent(),
            ),
        )
}
