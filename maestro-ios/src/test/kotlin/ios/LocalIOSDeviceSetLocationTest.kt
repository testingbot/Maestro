package ios

import com.github.michaelbull.result.Ok
import com.github.michaelbull.result.Result
import com.google.common.truth.Truth.assertThat
import device.IOSDevice
import ios.devicectl.DeviceControlIOSDevice
import ios.xctest.XCTestIOSDevice
import maestro.utils.network.XCUITestServerError
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import xcuitest.XCTestClient
import xcuitest.XCTestDriverClient
import xcuitest.installer.XCTestInstaller

class LocalIOSDeviceSetLocationTest {

    private val requests = mutableListOf<Pair<String, String>>()

    @Test
    fun `real device sets the location through the XCTest runner`() {
        val device = localDevice(DeviceControlIOSDevice("udid", resetHook = null))

        val result = device.setLocation(51.5560, -0.2796)

        assertThat(result).isEqualTo(Ok(Unit))
        assertThat(requests).containsExactly("/setLocation" to """{"latitude":51.556,"longitude":-0.2796}""")
    }

    @Test
    fun `simulator keeps setting the location through its own controller`() {
        val simctl = object : IOSDevice by DeviceControlIOSDevice("udid", resetHook = null) {
            var location: Pair<Double, Double>? = null
            override fun setLocation(latitude: Double, longitude: Double): Result<Unit, Throwable> {
                location = latitude to longitude
                return Ok(Unit)
            }
        }

        localDevice(simctl).setLocation(1.0, 2.0)

        assertThat(simctl.location).isEqualTo(1.0 to 2.0)
        assertThat(requests).isEmpty()
    }

    @Test
    fun `the runner's refusal on an iOS without location simulation reaches the caller`() {
        val message = "setLocation requires iOS 16.4 or newer on a real device, this device runs iOS 15.8"
        val device = localDevice(
            DeviceControlIOSDevice("udid", resetHook = null),
            code = 400,
            body = """{"code":"precondition","errorMessage":"$message"}""",
        )

        val thrown = assertThrows<XCUITestServerError.BadRequest> { device.setLocation(1.0, 2.0) }

        assertThat(thrown.clientMessage).contains(message)
    }

    private fun localDevice(controller: IOSDevice, code: Int = 200, body: String = ""): LocalIOSDevice {
        val http = OkHttpClient.Builder().addInterceptor { chain ->
            val request = chain.request()
            requests += request.url.encodedPath to Buffer().also { request.body?.writeTo(it) }.readUtf8()
            Response.Builder().request(request).protocol(Protocol.HTTP_1_1).code(code).message("")
                .body(body.toResponseBody("application/json".toMediaType())).build()
        }.build()
        // The interceptor answers before any socket use, so the port is never reached.
        val client = XCTestDriverClient(NoopInstaller, XCTestClient("localhost", 1), http)
        return LocalIOSDevice("udid", XCTestIOSDevice("udid", client) { emptySet() }, controller)
    }

    private object NoopInstaller : XCTestInstaller {
        override fun start(): XCTestClient = error("not used in this test")
        override fun uninstall(): Boolean = error("not used in this test")
        override fun isChannelAlive(): Boolean = error("not used in this test")
        override fun close() {}
    }
}
