package io.github.toyaji.continued_task

import android.app.Application
import android.content.Context
import android.content.Intent
import androidx.test.core.app.ApplicationProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ServiceController
import org.robolectric.annotation.Config

/**
 * Verifies which service intents the plugin sends for each Dart call.
 *
 * Every `startForegroundService` must be answered by `startForeground`, so a
 * stop may only be sent to a service that is, or is about to be, foreground.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class FlutterContinuedTaskPluginTest {

    private lateinit var app: Application
    private lateinit var plugin: FlutterContinuedTaskPlugin
    private var service: ServiceController<ContinuedTaskForegroundService>? = null

    private val noResult = object : MethodChannel.Result {
        override fun success(result: Any?) {}
        override fun error(code: String, message: String?, details: Any?) {}
        override fun notImplemented() {}
    }

    @Before
    fun setUp() {
        app = ApplicationProvider.getApplicationContext()
        plugin = FlutterContinuedTaskPlugin()
        FlutterContinuedTaskPlugin::class.java.getDeclaredField("context").apply {
            isAccessible = true
            set(plugin, app as Context)
        }
    }

    @After
    fun tearDown() {
        // Task slots and held tasks are process-wide, so leave none behind.
        call("stop")
        service?.get()?.onStartCommand(Intent(ContinuedTaskForegroundService.ACTION_STOP), 0, 99)
        service?.destroy()
    }

    private fun call(method: String) =
        plugin.onMethodCall(MethodCall(method, mapOf("taskId" to "task")), noResult)

    private fun nextIntent(): Intent? = shadowOf(app).nextStartedService

    private fun deliver(intent: Intent, startId: Int) {
        val controller = service
            ?: Robolectric.buildService(ContinuedTaskForegroundService::class.java).create()
                .also { service = it }
        controller.get().onStartCommand(intent, 0, startId)
    }

    @Test
    fun `stop without a running task does not start the service`() {
        call("stop")

        assertNull(nextIntent())
    }

    @Test
    fun `stop after a timeout does not start the service`() {
        call("start")
        deliver(nextIntent()!!, 1)
        service!!.get().onTimeout(1, 0)

        call("stop")

        assertNull(nextIntent())
    }

    @Test
    fun `stop reaches a running task`() {
        call("start")
        deliver(nextIntent()!!, 1)

        call("stop")

        assertEquals(ContinuedTaskForegroundService.ACTION_STOP, nextIntent()?.action)
    }

    @Test
    fun `stop reaches a task whose start is still queued`() {
        call("start")
        val start = nextIntent()!!

        call("stop")

        val stop = nextIntent()
        assertEquals(ContinuedTaskForegroundService.ACTION_STOP, stop?.action)
        deliver(start, 1)
        deliver(stop!!, 2)
        assertFalse(ContinuedTaskForegroundService.isRunning(0))
    }
}
