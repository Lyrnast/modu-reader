package org.mewx.wenku8_flutter

internal object NetworkStatePolicy {
    /**
     * `NET_CAPABILITY_VALIDATED` only means the system's captive-portal probe
     * reached its own HTTPS endpoint. That probe is routinely unreachable on
     * mainland networks, inside corporate proxies and on emulators, so treating
     * "not validated" as offline blocks every book source request even though
     * the interface has real internet access. Report online whenever the
     * default network carries the INTERNET capability and is not blocked; an
     * actual outage still surfaces as `!internet` or `blocked`.
     */
    fun classify(internet: Boolean?, validated: Boolean, blocked: Boolean = false): String = when {
        blocked -> "offline"
        internet == null -> "checking"
        !internet -> "offline"
        else -> "online"
    }
}
