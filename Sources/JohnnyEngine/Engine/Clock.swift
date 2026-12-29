//
//  Johnny Castaway for macOS
//
//  Engine logic ported from 'Johnny Reborn' (jc_reborn) events.c,
//  Copyright (C) 2019 Jeremie GUILLAUME — GPL-3.0-or-later.
//  Swift port Copyright (C) 2026 the johnny-castaway-mac contributors.
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//

import Foundation

/// Thrown by a Clock to unwind the (blocking) engine when the host
/// wants it gone. The engine never catches it.
public struct EngineCancelled: Error {}

/// The engine's notion of time: 1 tick = 20 ms. Replaces eventsWaitTick().
public protocol Clock: AnyObject {
    /// Waits until `ticks` × 20 ms have elapsed since the previous tick
    /// boundary (frame pacing, not a plain sleep — time already spent
    /// rendering counts). Throws `EngineCancelled` to stop the engine.
    func waitTicks(_ ticks: Int) throws
}

/// Real-time clock with cancellation, pause, single-step, and a speed
/// multiplier — all callable from other threads.
public final class RealTimeClock: Clock {
    private let lock = NSCondition()
    private var cancelled = false
    private var paused = false
    private var stepRequested = false
    private var _speedMultiplier: Double = 1.0
    /// Monotonic seconds. Wall-clock time would freeze the animation when
    /// the system clock is set back (the next deadline lands in the future).
    private var lastTick = RealTimeClock.now()

    private static func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    public init() {}

    public var speedMultiplier: Double {
        get { lock.lock(); defer { lock.unlock() }; return _speedMultiplier }
        set {
            lock.lock()
            _speedMultiplier = max(newValue, 0.01)
            lock.signal()
            lock.unlock()
        }
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.broadcast()
        lock.unlock()
    }

    public func setPaused(_ value: Bool) {
        lock.lock()
        paused = value
        lock.broadcast()
        lock.unlock()
    }

    /// When paused, lets the engine advance one frame.
    public func step() {
        lock.lock()
        // Otherwise the request would wait and spoil the next pause.
        if paused { stepRequested = true }
        lock.broadcast()
        lock.unlock()
    }

    public func waitTicks(_ ticks: Int) throws {
        lock.lock()
        defer { lock.unlock() }

        var start = lastTick

        while true {
            if cancelled { throw EngineCancelled() }
            if paused {
                if stepRequested {
                    stepRequested = false
                    break
                }
                lock.wait(until: Date().addingTimeInterval(0.1))
                start = -.infinity  // show the next frame right after unpausing
                continue
            }
            // Recomputed every pass so a speed change applies to this wait.
            let remaining = start + Double(ticks) * 0.020 / _speedMultiplier - Self.now()
            if remaining <= 0 { break }
            lock.wait(until: Date().addingTimeInterval(min(remaining, 0.1)))
        }

        lastTick = Self.now()
    }
}

/// Test clock: returns immediately (max speed), with a tick budget so
/// runaway scripts terminate the test instead of hanging it.
public final class ImmediateClock: Clock {
    public private(set) var elapsedTicks = 0
    public let tickLimit: Int

    public init(tickLimit: Int = .max) {
        self.tickLimit = tickLimit
    }

    public func waitTicks(_ ticks: Int) throws {
        elapsedTicks += ticks
        if elapsedTicks > tickLimit {
            throw EngineCancelled()
        }
    }
}
