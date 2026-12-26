package me.weishu.kernelsu.ui.screen.builtinzygisk

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.launch

class DrRootZygiskPanelViewModel : ViewModel() {
    val state = DrRootZygiskStore.state
    fun refresh() { viewModelScope.launch { DrRootZygiskStore.refresh() } }
    fun apply(action: PanelAction) { viewModelScope.launch { DrRootZygiskStore.refresh(action) } }
}
