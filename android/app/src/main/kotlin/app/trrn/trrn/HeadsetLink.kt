package app.trrn.trrn

import android.Manifest
import android.bluetooth.BluetoothA2dp
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHeadset
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import java.lang.reflect.InvocationTargetException
import java.util.concurrent.Executors

/**
 * Hands a paired Bluetooth headset between the two phones.
 *
 * A headset's link to a phone is normally two profiles: A2DP for media and HFP
 * for calls. A single-point headset stays bound to the phone that holds its
 * media link, so dropping only HFP leaves it where it is and the other phone's
 * page never lands. That is why the move here goes A2DP first, then HFP.
 *
 * Neither profile's connect/disconnect is public API: A2DP's are @hide
 * (reachable by reflection) and HFP's are @SystemApi (may be refused). Both are
 * blocking binder calls, so they run on a worker thread. The caller is told what
 * each profile answered, never that the headset moved.
 *
 * Nothing here needs root or Shizuku.
 */
class HeadsetLink(private val context: Context) {
    private var headset: BluetoothHeadset? = null
    private var a2dp: BluetoothA2dp? = null

    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    private val adapter: BluetoothAdapter?
        get() = (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    /** Why the headset cannot be used here, or null when it can. */
    private fun problem(): String? {
        val bluetooth = adapter ?: return "no Bluetooth adapter"
        if (!bluetooth.isEnabled) return "Bluetooth is off"
        if (Build.VERSION.SDK_INT >= 31 &&
            context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED
        ) {
            return "BLUETOOTH_CONNECT not granted"
        }
        return null
    }

    private fun device(name: String): BluetoothDevice? {
        val wanted = name.trim()
        if (wanted.isEmpty()) return null
        val bonded = try {
            adapter?.bondedDevices
        } catch (e: SecurityException) {
            null
        } ?: return null
        return bonded.firstOrNull { it.name?.contains(wanted, ignoreCase = true) == true }
    }

    /** The names of the phones' paired devices, for the log. */
    private fun bondedNames(): String {
        val names = try {
            adapter?.bondedDevices?.mapNotNull { it.name }
        } catch (e: SecurityException) {
            null
        } ?: return "unknown"
        return if (names.isEmpty()) "none" else names.joinToString(", ")
    }

    /** "a2dp connected, hfp not connected (Earbuds X)" or the reason it cannot be used. */
    fun state(name: String): String {
        problem()?.let { return it }
        val device = device(name) ?: return "no paired device matching \"$name\" (paired: ${bondedNames()})"
        return "a2dp ${stateOf(a2dp, device, "unavailable")}, " +
            "hfp ${stateOf(headset, device, "unavailable")} (${device.name})"
    }

    private fun stateOf(proxy: BluetoothProfile?, device: BluetoothDevice, missing: String): String {
        if (proxy == null) return missing
        return try {
            when (proxy.getConnectionState(device)) {
                BluetoothProfile.STATE_CONNECTED -> "connected"
                BluetoothProfile.STATE_CONNECTING -> "connecting"
                else -> "not connected"
            }
        } catch (e: SecurityException) {
            "no permission"
        }
    }

    fun connect(name: String, done: (Boolean, String) -> Unit) = move(name, done, on = true)

    fun disconnect(name: String, done: (Boolean, String) -> Unit) = move(name, done, on = false)

    /**
     * Moves the headset: A2DP first (the media link is what binds a single-point
     * headset to a phone), then HFP. Answers what each profile said.
     */
    private fun move(name: String, done: (Boolean, String) -> Unit, on: Boolean) {
        problem()?.let { return done(false, it) }
        val device = device(name)
            ?: return done(
                false,
                "no paired device matching \"$name\" (paired: ${bondedNames()})",
            )
        val verb = if (on) "connect" else "disconnect"
        ensureProxies {
            worker.execute {
                val parts = mutableListOf<String>()
                var moved = false
                val media = a2dp
                if (media == null) {
                    parts += "a2dp profile not available"
                } else {
                    val said = attempt(media, verb, device, "a2dp")
                    parts += said
                    moved = said.endsWith("true")
                }
                val calls = headset
                if (calls == null) {
                    parts += "hfp profile not available"
                } else {
                    val said = attempt(calls, verb, device, "hfp")
                    parts += said
                    moved = moved || said.endsWith("true")
                }
                val detail = parts.joinToString(", ")
                main.post { done(moved, detail) }
            }
        }
    }

    /** Runs one reflective profile call and says what happened, never guessing. */
    private fun attempt(proxy: BluetoothProfile, verb: String, device: BluetoothDevice, label: String): String = try {
        val answer = call(proxy, verb, device)
        "$label $verb returned $answer"
    } catch (e: Exception) {
        "$label $verb failed: ${e.message ?: e}"
    }

    /**
     * connect/disconnect on the profile objects are hidden API: A2DP's are
     * @hide and HFP's are @SystemApi, neither in the SDK the app compiles
     * against. They are still methods at runtime, so they are called by
     * reflection; if the phone blocks or refuses them, the answer says so
     * instead of pretending it worked.
     */
    private fun call(proxy: BluetoothProfile, method: String, device: BluetoothDevice): Boolean {
        val target = try {
            proxy.javaClass.getMethod(method, BluetoothDevice::class.java)
        } catch (e: NoSuchMethodException) {
            val owner = if (proxy is BluetoothA2dp) "BluetoothA2dp" else "BluetoothHeadset"
            throw IllegalStateException("this phone hides $owner.$method")
        }
        val result = try {
            target.invoke(proxy, device)
        } catch (e: InvocationTargetException) {
            val cause = e.cause
            throw IllegalStateException(cause?.message ?: cause?.toString() ?: e.toString())
        }
        return result as? Boolean ?: false
    }

    /**
     * Opens the A2DP and HFP proxies, then calls back on the main thread. A
     * profile that never answers is left out rather than holding the caller.
     */
    private fun ensureProxies(done: () -> Unit) {
        if (headset != null && a2dp != null) return done()
        val bluetooth = adapter ?: return done()
        var pending = 0
        fun settled() {
            if (pending <= 0) return
            pending--
            if (pending == 0) done()
        }
        if (headset == null) {
            pending++
            bluetooth.getProfileProxy(
                context,
                object : BluetoothProfile.ServiceListener {
                    override fun onServiceConnected(profile: Int, service: BluetoothProfile) {
                        headset = service as? BluetoothHeadset
                        settled()
                    }

                    override fun onServiceDisconnected(profile: Int) {
                        headset = null
                    }
                },
                BluetoothProfile.HEADSET,
            )
        }
        if (a2dp == null) {
            pending++
            bluetooth.getProfileProxy(
                context,
                object : BluetoothProfile.ServiceListener {
                    override fun onServiceConnected(profile: Int, service: BluetoothProfile) {
                        a2dp = service as? BluetoothA2dp
                        settled()
                    }

                    override fun onServiceDisconnected(profile: Int) {
                        a2dp = null
                    }
                },
                BluetoothProfile.A2DP,
            )
        }
        // A profile that stays silent must not swallow the answer.
        main.postDelayed({
            if (pending > 0) {
                pending = 0
                done()
            }
        }, 3000)
    }

    companion object {
        private const val TAG = "TrrnBt"
    }
}
