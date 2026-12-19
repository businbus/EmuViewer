package local.emuviewer.prototype

import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp

/** Material 3 with its stock colours, light or dark like the Mac. */
@Composable
fun AppTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = if (dark) darkColorScheme() else lightColorScheme(), content = content)
}

/**
 * The first window: the emulators of this Mac. The prototype only reads: adding, starting and stopping are shown,
 * so the look can be judged, but turned off.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DeviceListScreen(fleet: Fleet) {
    var selectedId: String? by remember { mutableStateOf(null) }
    val selected = fleet.devices.firstOrNull { it.id == selectedId } ?: fleet.devices.firstOrNull()

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("อุปกรณ์") },
                actions = {
                    IconButton(onClick = fleet::refresh) { Icon(Icons.Filled.Refresh, "โหลดรายการใหม่") }
                    IconButton(onClick = {}, enabled = false) { Icon(Icons.Filled.Add, "เพิ่มอุปกรณ์…") }
                },
            )
        },
        bottomBar = { ListActions(fleet, selected) },
    ) { padding ->
        Box(Modifier.padding(padding).fillMaxSize(), contentAlignment = Alignment.Center) {
            val problem = fleet.problem
            when {
                problem != null -> Text(problem, style = MaterialTheme.typography.bodyLarge)
                fleet.devices.isEmpty() -> Text("ยังไม่มีอุปกรณ์", style = MaterialTheme.typography.bodyLarge)
                else -> DeviceRows(fleet, selected?.id) { selectedId = it }
            }
        }
    }
}

@Composable
private fun DeviceRows(fleet: Fleet, selectedId: String?, onSelect: (String) -> Unit) {
    LazyColumn(Modifier.fillMaxSize()) {
        items(fleet.devices, key = { it.id }) { device ->
            val isRunning = fleet.isRunning(device.id)
            val isSelected = device.id == selectedId
            ListItem(
                headlineContent = { Text(device.displayName) },
                supportingContent = { Text(device.detailLine) },
                trailingContent = { RunningLabel(isRunning) },
                colors = if (isSelected) {
                    ListItemDefaults.colors(containerColor = MaterialTheme.colorScheme.secondaryContainer)
                } else {
                    ListItemDefaults.colors()
                },
                modifier = Modifier.clickable { onSelect(device.id) },
            )
            HorizontalDivider()
        }
    }
}

@Composable
private fun RunningLabel(isRunning: Boolean) {
    if (isRunning) {
        Text("เปิดอยู่", color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.labelLarge)
        return
    }
    Text("ปิดอยู่", color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.labelLarge)
}

/** The count of running devices, then what can be done to the chosen one. */
@Composable
private fun ListActions(fleet: Fleet, selected: VirtualDevice?) {
    Surface(tonalElevation = 2.dp) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            val count = fleet.runningCount
            Text(
                if (count == 0) "" else "เปิดอยู่ $count เครื่อง",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.weight(1f))
            if (selected != null && fleet.isRunning(selected.id)) {
                OutlinedButton(onClick = {}, enabled = false) { Text("ปิดเครื่อง") }
                Button(onClick = { fleet.showScreen(selected.id) }) { Text("แสดงหน้าต่าง") }
                return@Row
            }
            OutlinedButton(onClick = {}, enabled = false) { Text("เปิดแบบไม่มีหน้าต่าง") }
            Button(onClick = {}, enabled = false) { Text("เปิด") }
        }
    }
}
