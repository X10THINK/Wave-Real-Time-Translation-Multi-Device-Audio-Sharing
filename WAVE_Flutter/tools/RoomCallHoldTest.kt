package com.x10think.wave

fun main() {
    val room = RoomCallHold.Room("WAVE1234", false, true, false)
    RoomCallHold.begin(room)
    check(RoomCallHold.held && RoomCallHold.inCall)
    check(runCatching { RoomCallHold.begin(room.copy(id = "WAVE4321")) }.isFailure)
    RoomCallHold.callEnded()
    RoomCallHold.callEnded()
    check(!RoomCallHold.inCall && RoomCallHold.room == room)
    RoomCallHold.clear()
    check(!RoomCallHold.held)
    println("PASS room call hold preserves identity and requires a separate release")
}
