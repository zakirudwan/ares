package com.hermesagent.hermes_android

import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * Push-preview gate (docs/push-previews.md): previews default on, the
 * lock-screen opt-in defaults off and needs both switches. JVM evidence
 * only; device delivery is unverified.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class ConnectorPushPreviewTest {
    private lateinit var context: Context
    private lateinit var manager: NotificationManager

    @Before fun setup() {
        context = RuntimeEnvironment.getApplication()
        manager = context.getSystemService(NotificationManager::class.java)
        manager.cancelAll()
    }

    @Test fun previewPolicyDefaultsMatchDart() {
        // Dart defaults: pushPreviews true, pushPreviewsLockScreen false.
        assertEquals(ConnectorPush.PreviewPolicy(true, false), ConnectorPush.previewPolicy(null))
        assertEquals(ConnectorPush.PreviewPolicy(true, false), ConnectorPush.previewPolicy("not json"))
        assertEquals(ConnectorPush.PreviewPolicy(true, false), ConnectorPush.previewPolicy("{\"enabled\":true}"))
        assertEquals(ConnectorPush.PreviewPolicy(true, false), ConnectorPush.previewPolicy("{\"pushPreviews\":true}"))
    }

    @Test fun previewPolicyOffAndLockNeedsBoth() {
        assertEquals(ConnectorPush.PreviewPolicy(false, false),
            ConnectorPush.previewPolicy("{\"pushPreviews\":false}"))
        // Lock-screen opt-in alone shows nothing when previews are off.
        assertEquals(ConnectorPush.PreviewPolicy(false, false),
            ConnectorPush.previewPolicy("{\"pushPreviews\":false,\"pushPreviewsLockScreen\":true}"))
        assertEquals(ConnectorPush.PreviewPolicy(true, true),
            ConnectorPush.previewPolicy("{\"pushPreviewsLockScreen\":true}"))
        assertEquals(ConnectorPush.PreviewPolicy(true, true),
            ConnectorPush.previewPolicy("{\"pushPreviews\":true,\"pushPreviewsLockScreen\":true}"))
    }

    @Test fun postWithoutLockOptInIsPrivateWithRedactedPublicVersion() {
        ConnectorPush.post(context, "reply", "Secret title", null, "Secret body",
            "thread-1", "{}", lockScreen = false)
        val notification = manager.activeNotifications.single().notification
        assertEquals(Notification.VISIBILITY_PRIVATE, notification.visibility)
        assertEquals("Secret title", notification.extras.getString("android.title"))
        assertEquals("Secret body", notification.extras.getString("android.text"))
        val public = notification.publicVersion!!
        assertEquals("Hermes Agent", public.extras.getString("android.title"))
        assertEquals("New activity", public.extras.getString("android.text"))
    }

    @Test fun postWithLockOptInIsPublic() {
        ConnectorPush.post(context, "reply", "Shown title", null, "Shown body",
            "thread-2", "{}", lockScreen = true)
        val notification = manager.activeNotifications.single().notification
        assertEquals(Notification.VISIBILITY_PUBLIC, notification.visibility)
        assertNull(notification.publicVersion)
        assertEquals("Shown title", notification.extras.getString("android.title"))
        assertEquals("Shown body", notification.extras.getString("android.text"))
    }

    @Test fun cancelAllTakesDownOnlyConnectorNotifications() {
        ConnectorPush.post(context, "reply", "One", null, "First",
            "thread-3", "{}", lockScreen = false)
        ConnectorPush.post(context, "reply", "Two", null, "Second",
            "thread-4", "{}", lockScreen = true)
        val sibling = Notification.Builder(context, "other")
            .setSmallIcon(R.drawable.ic_stat_mobile_push)
            .setContentTitle("Sibling").setContentText("Keep me").build()
        manager.notify("other", 7, sibling)
        assertEquals(3, manager.activeNotifications.size)
        ConnectorPush.cancelAll(context)
        val remaining = manager.activeNotifications.single()
        assertEquals("other", remaining.tag)
        assertEquals(7, remaining.id)
    }
}
