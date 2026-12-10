package com.x10think.wave

/** Shared by the Activity and foreground services. The engines and hold have
 * the same process lifetime. Activity recreation does not release the hold. */
internal object RoomCallHold {
    data class Room(
        val id: String,
        val host: Boolean,
        val resumeReceiver: Boolean,
        val resumeMedia: Boolean,
    )

    var room: Room? = null
        private set
    var inCall = false
        private set
    val held get() = room != null

    fun begin(next: Room) {
        check(!held) { "Resume the held room first" }
        room = next
        inCall = true
    }

    fun callEnded() { inCall = false }

    fun clear() {
        inCall = false
        room = null
    }
}
