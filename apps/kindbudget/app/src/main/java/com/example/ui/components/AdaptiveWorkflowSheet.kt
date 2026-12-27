package com.example.ui.components

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SheetState
import androidx.compose.material3.Surface
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AdaptiveWorkflowSheet(
    onDismissRequest: () -> Unit,
    modifier: Modifier = Modifier,
    sheetState: SheetState? = null,
    shape: Shape = RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp),
    containerColor: Color = MaterialTheme.colorScheme.surface,
    content: @Composable ColumnScope.() -> Unit
) {
    val configuration = LocalConfiguration.current
    val centered = configuration.screenWidthDp >= 760
    val shortViewport = configuration.screenHeightDp < 500
    val centeredProportionalMaxHeight = (configuration.screenHeightDp * if (shortViewport) 0.97f else 0.92f).dp
    val centeredMaxHeight = if (!shortViewport) minOf(centeredProportionalMaxHeight, 860.dp) else centeredProportionalMaxHeight
    val mobileMaxHeight = (configuration.screenHeightDp * if (shortViewport) 0.97f else 0.94f).dp

    if (centered) {
        Dialog(
            onDismissRequest = onDismissRequest,
            properties = DialogProperties(usePlatformDefaultWidth = false)
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .imePadding()
                    .padding(16.dp),
                contentAlignment = Alignment.Center
            ) {
                Surface(
                    modifier = modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .heightIn(max = centeredMaxHeight),
                    shape = RoundedCornerShape(26.dp),
                    color = containerColor
                ) {
                    Column(content = content)
                }
            }
        }
    } else {
        val effectiveSheetState = sheetState ?: rememberModalBottomSheetState(skipPartiallyExpanded = true)
        ModalBottomSheet(
            modifier = modifier.imePadding(),
            sheetMaxWidth = 760.dp,
            shape = shape,
            onDismissRequest = onDismissRequest,
            sheetState = effectiveSheetState,
            containerColor = containerColor
        ) {
            Box(modifier = Modifier.heightIn(max = mobileMaxHeight)) {
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    content = content
                )
            }
        }
    }
}
