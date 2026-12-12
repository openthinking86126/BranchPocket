package dev.branchpocket.android.data

import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AIFeaturesTest {

    @Test
    fun testStepTitles() {
        assertEquals(null, AIStep(action = "run").title)
        assertEquals("暂存 src/Main.kt", AIStep(action = "stage", path = "src/Main.kt").title)
        assertEquals("取消暂存 src/Main.kt", AIStep(action = "unstage", path = "src/Main.kt").title)
        assertEquals("提交：fix bug", AIStep(action = "commit", message = "fix bug").title)
        assertEquals("获取远程更新", AIStep(action = "fetch").title)
        assertEquals("拉取", AIStep(action = "pull").title)
        assertEquals("推送", AIStep(action = "push").title)
        assertEquals(
            "新建分支 feat（基于 main）（并切换）",
            AIStep(action = "createBranch", branch = "feat", start = "main", checkout = true).title,
        )
        assertEquals("切换到分支 dev", AIStep(action = "switchBranch", branch = "dev").title)
        assertEquals("删除分支 dev", AIStep(action = "deleteBranch", branch = "dev").title)
        assertEquals(
            "重命名分支 old → new",
            AIStep(action = "renameBranch", branch = "old", newName = "new").title,
        )
        assertEquals(
            "推送分支 feat 到 origin/feat（设为上游）",
            AIStep(action = "pushBranch", branch = "feat", remote = "origin", remoteName = "feat", setUpstream = true).title,
        )
        assertEquals(
            "跟踪远程分支 origin/feat（建本地分支 feat并切换）",
            AIStep(action = "trackBranch", remoteBranch = "origin/feat", branch = "feat", createLocal = true, checkout = true).title,
        )
    }

    @Test
    fun testAIPlanSerialization() {
        val plan = AIPlan(
            summary = "Stage and commit changes",
            steps = listOf(
                AIStep(action = "stage", path = "app/build.gradle.kts"),
                AIStep(action = "commit", message = "chore: bump version"),
            ),
        )
        val json = BranchPocketJsonOut.encodeToString(plan)
        val decoded = BranchPocketJson.decodeFromString<AIPlan>(json)
        assertEquals("Stage and commit changes", decoded.summary)
        assertEquals(2, decoded.steps.size)
        assertEquals("暂存 app/build.gradle.kts", decoded.steps[0].title)
        assertEquals("提交：chore: bump version", decoded.steps[1].title)
    }

    @Test
    fun testWidgetSnapshotAttentionOrdering() {
        val dirty = WidgetSnapshotItem(id = "1", name = "DirtyRepo", changes = 3, available = true, needsAttention = true)
        val ahead = WidgetSnapshotItem(id = "2", name = "AheadRepo", ahead = 1, available = true, needsAttention = true)
        val clean = WidgetSnapshotItem(id = "3", name = "CleanRepo", changes = 0, ahead = 0, available = true, needsAttention = false)
        val noRemote = WidgetSnapshotItem(id = "4", name = "NoRemoteRepo", hasRemote = false, needsAttention = true)

        val snapshot = WidgetSnapshot(
            macName = "TestMac",
            paired = true,
            items = listOf(clean, noRemote, dirty, ahead),
            favorites = listOf("1", "3"),
        )

        val attention = snapshot.attention
        assertEquals(3, attention.size)
        // Dirty and ahead come first before noRemote
        assertEquals("DirtyRepo", attention[0].name)
        assertEquals("AheadRepo", attention[1].name)
        assertEquals("NoRemoteRepo", attention[2].name)

        val favorites = snapshot.favoriteItems
        assertEquals(2, favorites.size)
        assertEquals("DirtyRepo", favorites[0].name)
        assertEquals("CleanRepo", favorites[1].name)
    }

    @Test
    fun testAssistantDisplayPath() {
        assertEquals("~/Projects/iOS/BranchPocket", Assistant.displayPath("/Users/demo/Projects/iOS/BranchPocket"))
        assertEquals("~/Projects/app", Assistant.displayPath("/Users/someone/Projects/app"))
    }

    @Test
    fun testApiClientCreate() {
        val client = ApiClient.create("https://192.0.2.8:8876", "token", "a".repeat(64))
        assertEquals("https://192.0.2.8:8876/v1/repositories", client.url("v1/repositories").toString())
    }
}
