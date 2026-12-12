package dev.branchpocket.android.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.horizontalScroll
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.ListAlt
import androidx.compose.material.icons.filled.Public
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.branchpocket.android.data.AIEntry
import dev.branchpocket.android.data.AIPlan
import dev.branchpocket.android.data.Assistant
import dev.branchpocket.android.ui.theme.Brand
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

object AssistantPalette {
    val colors = listOf(
        Color(0xFF5856D6), // Brand indigo
        Color(0xFF8E44AD), // Violet
        Color(0xFFFA4D8C), // Pink
        Color(0xFFFF6F59), // Coral
        Color(0xFF20B2AA), // Teal
        Color(0xFF408FFF), // Blue
        Color(0xFF5856D6), // Loop back
    )
}

/** Colorful animated orb like the Siri/AI orb on iOS. */
@Composable
fun AssistantOrb(
    spinning: Boolean,
    modifier: Modifier = Modifier,
    size: Int = 56,
) {
    val infiniteTransition = rememberInfiniteTransition(label = "orbRotation")
    val angle by infiniteTransition.animateFloat(
        initialValue = 0f,
        targetValue = 360f,
        animationSpec = infiniteRepeatable(
            animation = tween(1500, easing = LinearEasing),
            repeatMode = RepeatMode.Restart,
        ),
        label = "angle",
    )

    Box(
        modifier = modifier
            .size(size.dp)
            .clip(CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        val sweepBrush = Brush.sweepGradient(AssistantPalette.colors)
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding((size * 0.15f).dp)
                .rotate(if (spinning) angle else 0f)
                .blur((size * 0.1f).dp)
                .background(sweepBrush, CircleShape),
        )
        Icon(
            Icons.Filled.AutoAwesome,
            contentDescription = "AI 助手",
            tint = Color.White,
            modifier = Modifier
                .size((size * 0.42f).dp)
                .shadow(elevation = 2.dp, shape = CircleShape),
        )
    }
}

/** Floating draggable ball that snaps to screen edges. */
@Composable
fun AssistantFloatingButton(
    assistant: Assistant,
    modifier: Modifier = Modifier,
) {
    val density = LocalDensity.current
    val buttonSizeDp = 56.dp
    val buttonSizePx = with(density) { buttonSizeDp.toPx() }
    val marginPx = with(density) { 16.dp.toPx() }

    val offsetX = remember { Animatable(0f) }
    val offsetY = remember { Animatable(0f) }
    var initialized by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    BoxWithConstraints(modifier = modifier.fillMaxSize()) {
        val parentWidthPx = with(density) { maxWidth.toPx() }
        val parentHeightPx = with(density) { maxHeight.toPx() }

        val rightSnapX = parentWidthPx - buttonSizePx - marginPx
        val leftSnapX = marginPx
        val defaultY = parentHeightPx - buttonSizePx - with(density) { 160.dp.toPx() }

        LaunchedEffect(parentWidthPx, parentHeightPx) {
            if (!initialized && parentWidthPx > 0 && parentHeightPx > 0) {
                offsetX.snapTo(rightSnapX)
                offsetY.snapTo(defaultY)
                initialized = true
            }
        }

        Box(
            modifier = Modifier
                .offset {
                    IntOffset(offsetX.value.roundToInt(), offsetY.value.roundToInt())
                }
                .size(buttonSizeDp)
                .shadow(elevation = 8.dp, shape = CircleShape)
                .background(Color(0xFF1E1B2E), CircleShape)
                .pointerInput(parentWidthPx, parentHeightPx) {
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        var isDrag = false
                        var totalDrag = 0f
                        while (true) {
                            val event = awaitPointerEvent()
                            val change = event.changes.firstOrNull() ?: break
                            if (!change.pressed) break
                            val changeAmount = change.positionChange()
                            if (changeAmount != Offset.Zero) {
                                totalDrag += kotlin.math.abs(changeAmount.x) + kotlin.math.abs(changeAmount.y)
                                if (totalDrag > 14f) {
                                    isDrag = true
                                    change.consume()
                                    val newX = (offsetX.value + changeAmount.x).coerceIn(
                                        marginPx,
                                        parentWidthPx - buttonSizePx - marginPx,
                                    )
                                    val newY = (offsetY.value + changeAmount.y).coerceIn(
                                        with(density) { 80.dp.toPx() },
                                        parentHeightPx - buttonSizePx - with(density) { 40.dp.toPx() },
                                    )
                                    scope.launch {
                                        offsetX.snapTo(newX)
                                        offsetY.snapTo(newY)
                                    }
                                }
                            }
                        }
                        if (!isDrag) {
                            assistant.present()
                        } else {
                            val targetX = if (offsetX.value + buttonSizePx / 2 < parentWidthPx / 2) {
                                leftSnapX
                            } else {
                                rightSnapX
                            }
                            scope.launch {
                                offsetX.animateTo(targetX, spring(dampingRatio = 0.75f, stiffness = 400f))
                            }
                        }
                    }
                },
            contentAlignment = Alignment.Center,
        ) {
            AssistantOrb(
                spinning = assistant.conversation.waiting,
                size = 56,
            )
        }
    }
}

/** Full assistant overlay: floating orb or the opened bottom panel. */
@Composable
fun AssistantHost(
    assistant: Assistant,
    enabled: Boolean,
    modifier: Modifier = Modifier,
) {
    if (!enabled) return

    Box(modifier = modifier.fillMaxSize()) {
        if (!assistant.isPresented) {
            AssistantFloatingButton(assistant = assistant)
        }

        AnimatedVisibility(
            visible = assistant.isPresented,
            enter = fadeIn(tween(250)),
            exit = fadeOut(tween(200)),
        ) {
            Box(
                Modifier
                    .fillMaxSize()
                    .background(Color.Black.copy(alpha = 0.35f))
                    .clickable { assistant.dismiss() },
            )
        }

        AnimatedVisibility(
            visible = assistant.isPresented,
            enter = slideInVertically(
                initialOffsetY = { it },
                animationSpec = spring(dampingRatio = 0.85f, stiffness = 400f),
            ) + fadeIn(tween(200)),
            exit = slideOutVertically(
                targetOffsetY = { it },
                animationSpec = tween(250),
            ) + fadeOut(tween(200)),
            modifier = Modifier.align(Alignment.BottomCenter),
        ) {
            AssistantPanel(assistant = assistant)
        }
    }
}

/** Assistant conversation card panel. */
@Composable
fun AssistantPanel(
    assistant: Assistant,
    modifier: Modifier = Modifier,
) {
    val conversation = assistant.conversation
    val listState = rememberLazyListState()

    val suggestions = if (assistant.repository == null) {
        listOf("哪些仓库有未提交的改动", "哪些仓库还没推送", "git rebase 和 merge 的区别", "怎么撤销上一次提交")
    } else {
        listOf("现在有哪些改动", "帮我写好提交说明并提交", "最近一次提交做了什么", "推送到远程")
    }

    LaunchedEffect(conversation.entries.size, conversation.waiting) {
        if (conversation.entries.isNotEmpty()) {
            listState.animateScrollToItem(conversation.entries.size)
        }
    }

    Surface(
        modifier = modifier
            .fillMaxWidth()
            .imePadding()
            .navigationBarsPadding()
            .padding(horizontal = 8.dp, vertical = 6.dp),
        shape = RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp, bottomStart = 28.dp, bottomEnd = 28.dp),
        color = MaterialTheme.colorScheme.surfaceContainerHigh,
        tonalElevation = 8.dp,
        shadowElevation = 16.dp,
    ) {
        Column(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            // Header capsule
            Box(
                Modifier
                    .align(Alignment.CenterHorizontally)
                    .width(36.dp)
                    .height(4.dp)
                    .clip(CircleShape)
                    .background(MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.3f)),
            )

            // Header row
            Row(
                Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                AssistantOrb(spinning = conversation.waiting, size = 32)

                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = if (conversation.waiting) "正在思考…" else (assistant.repository?.name ?: "通用助手"),
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )

                    val path = assistant.repository?.let { Assistant.displayPath(it.path) }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Icon(
                            if (path != null) Icons.Filled.Folder else Icons.Filled.Public,
                            contentDescription = null,
                            modifier = Modifier.size(12.dp),
                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Text(
                            text = path ?: "通用模式 · 未指定仓库",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }

                if (conversation.entries.isNotEmpty()) {
                    IconButton(
                        onClick = { conversation.reset() },
                        enabled = !conversation.waiting,
                    ) {
                        Icon(Icons.Filled.Edit, contentDescription = "新对话")
                    }
                }

                IconButton(onClick = { assistant.dismiss() }) {
                    Icon(Icons.Filled.Close, contentDescription = "关闭")
                }
            }

            // Message list / Empty intro
            Box(
                Modifier
                    .fillMaxWidth()
                    .heightIn(min = 60.dp, max = 360.dp),
            ) {
                if (conversation.entries.isEmpty() && !conversation.waiting) {
                    Column(
                        Modifier
                            .fillMaxWidth()
                            .padding(vertical = 12.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Text(
                            text = if (assistant.repository == null) {
                                "没有选定仓库，可以问 Git 和编程问题，或查看 Mac 上所有仓库的概况。进入某个仓库后再打开，就能让 AI 帮你执行 Git 操作。"
                            } else {
                                "可以问这个仓库的状态、改动和提交。需要执行 Git 操作时，AI 会先列出步骤，你确认后才会执行。"
                            },
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )

                        // Suggestions horizontal row
                        Row(
                            Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            suggestions.forEach { text ->
                                FilledTonalButton(
                                    onClick = { conversation.send(text, assistant.connection) },
                                    contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
                                ) {
                                    Text(text, style = MaterialTheme.typography.labelMedium)
                                }
                            }
                        }
                    }
                } else {
                    LazyColumn(
                        state = listState,
                        modifier = Modifier.fillMaxWidth(),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                        contentPadding = PaddingValues(vertical = 6.dp),
                    ) {
                        items(conversation.entries, key = { it.id }) { entry ->
                            AssistantEntryRow(
                                entry = entry,
                                waiting = conversation.waiting,
                                onConfirmPlan = { assistant.execute(entry.id) },
                                onCancelPlan = { conversation.cancelPlan(entry.id) },
                            )
                        }

                        if (conversation.waiting) {
                            item(key = "typing_dots") {
                                TypingDotsRow()
                            }
                        }
                    }
                }
            }

            // Input bar
            Row(
                Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.Bottom,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                OutlinedTextField(
                    value = conversation.draft,
                    onValueChange = { conversation.draft = it },
                    placeholder = {
                        Text(
                            if (assistant.repository == null) "问点什么…" else "问问这个仓库，或说出想做的操作",
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    },
                    modifier = Modifier.weight(1f),
                    maxLines = 4,
                    shape = RoundedCornerShape(20.dp),
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedContainerColor = MaterialTheme.colorScheme.surface,
                        unfocusedContainerColor = MaterialTheme.colorScheme.surface,
                    ),
                )

                val hasDraft = conversation.draft.isNotBlank()
                FilledIconButton(
                    onClick = { conversation.send(conversation.draft, assistant.connection) },
                    enabled = hasDraft && !conversation.waiting,
                    modifier = Modifier.size(48.dp),
                    shape = CircleShape,
                    colors = IconButtonDefaults.filledIconButtonColors(
                        containerColor = Brand.Indigo,
                    ),
                ) {
                    if (conversation.waiting) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(20.dp),
                            color = Color.White,
                            strokeWidth = 2.dp,
                        )
                    } else {
                        Icon(
                            Icons.AutoMirrored.Filled.Send,
                            contentDescription = "发送",
                            tint = Color.White,
                            modifier = Modifier.size(20.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun AssistantEntryRow(
    entry: AIEntry,
    waiting: Boolean,
    onConfirmPlan: () -> Unit,
    onCancelPlan: () -> Unit,
) {
    when (entry.role) {
        AIEntry.Role.User -> {
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.End,
            ) {
                Surface(
                    shape = RoundedCornerShape(18.dp),
                    color = Brand.Indigo,
                    contentColor = Color.White,
                    modifier = Modifier.padding(start = 48.dp),
                ) {
                    SelectionContainer {
                        Text(
                            entry.text,
                            style = MaterialTheme.typography.bodyMedium,
                            modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
                        )
                    }
                }
            }
        }

        AIEntry.Role.Assistant -> {
            Column(
                Modifier
                    .fillMaxWidth()
                    .padding(end = 24.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                if (entry.text.isNotEmpty()) {
                    Surface(
                        shape = RoundedCornerShape(18.dp),
                        color = MaterialTheme.colorScheme.surfaceVariant,
                    ) {
                        SelectionContainer {
                            Text(
                                entry.text,
                                style = MaterialTheme.typography.bodyMedium,
                                modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
                            )
                        }
                    }
                }

                entry.plan?.let { plan ->
                    if (plan.steps.isNotEmpty()) {
                        PlanCard(
                            plan = plan,
                            handled = entry.planHandled,
                            canExecute = !waiting && entry.revision != null,
                            onConfirm = onConfirmPlan,
                            onCancel = onCancelPlan,
                        )
                    }
                }
            }
        }

        AIEntry.Role.Result -> {
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = Color(0xFF20B2AA).copy(alpha = 0.15f),
                modifier = Modifier.fillMaxWidth(),
            ) {
                SelectionContainer {
                    Text(
                        entry.text,
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurface,
                        modifier = Modifier.padding(12.dp),
                    )
                }
            }
        }

        AIEntry.Role.Error -> {
            Row(
                Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 4.dp, vertical = 2.dp),
                verticalAlignment = Alignment.Top,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Icon(
                    Icons.Filled.Warning,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.error,
                    modifier = Modifier.size(18.dp),
                )
                Text(
                    entry.text,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.error,
                )
            }
        }
    }
}

@Composable
private fun PlanCard(
    plan: AIPlan,
    handled: Boolean,
    canExecute: Boolean,
    onConfirm: () -> Unit,
    onCancel: () -> Unit,
) {
    Surface(
        shape = RoundedCornerShape(16.dp),
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 2.dp,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(
            Modifier.padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Icon(Icons.Filled.ListAlt, contentDescription = null, modifier = Modifier.size(18.dp))
                Text(
                    "待确认的操作",
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.SemiBold,
                )
            }

            plan.steps.forEachIndexed { index, step ->
                Row(
                    Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.Top,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text(
                        "${index + 1}.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    val title = step.title
                    Text(
                        text = title ?: "不支持的操作：${step.action}",
                        style = MaterialTheme.typography.bodySmall,
                        color = if (title == null) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurface,
                    )
                }
            }

            val summary = plan.summary
            if (!summary.isNullOrBlank()) {
                Text(
                    summary,
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            if (!handled) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.padding(top = 4.dp),
                ) {
                    Button(
                        onClick = onConfirm,
                        enabled = canExecute,
                    ) {
                        Text("确认执行 (${plan.steps.size})")
                    }
                    OutlinedButton(onClick = onCancel) {
                        Text("取消")
                    }
                }
            }
        }
    }
}

/** 3 bouncing colored dots while AI is thinking. */
@Composable
private fun TypingDotsRow() {
    val transition = rememberInfiniteTransition(label = "dots")
    val dotOffsets = (0..2).map { index ->
        transition.animateFloat(
            initialValue = 0f,
            targetValue = -6f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 450, delayMillis = index * 150, easing = FastOutSlowInEasing),
                repeatMode = RepeatMode.Reverse,
            ),
            label = "dot_$index",
        )
    }

    Surface(
        shape = CircleShape,
        color = MaterialTheme.colorScheme.surfaceVariant,
        modifier = Modifier.padding(top = 4.dp),
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            dotOffsets.forEachIndexed { index, anim ->
                Box(
                    modifier = Modifier
                        .offset(y = anim.value.dp)
                        .size(8.dp)
                        .clip(CircleShape)
                        .background(AssistantPalette.colors[index * 2]),
                )
            }
        }
    }
}
