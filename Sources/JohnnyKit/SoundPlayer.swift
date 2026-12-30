//
//  Johnny Castaway — plays the sound files that people can keep next to the
//  game files, sound0.wav to sound24.wav. A missing one stays silent.
//

import AVFoundation
import Foundation

/// One sound at a time: a new one cuts off the one before.
public final class SoundPlayer {
    static let fileNumbers = 0...24

    /// The engine numbers the chapter chime after the others; its recording
    /// is the first file.
    static func fileNumber(for sound: Int) -> Int { sound == 25 ? 0 : sound }

    private let players: [Int: AVAudioPlayer]
    /// Starting a sound can wait for the audio hardware, which must not hold
    /// up the picture.
    private let queue = DispatchQueue(label: "net.cyduck.johnny.sound")
    private var current: AVAudioPlayer?
    private var muted = false

    public init(folder: URL) {
        #if os(iOS)
        // Mixes with other audio and respects the silent switch.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        #endif
        var players: [Int: AVAudioPlayer] = [:]
        for number in Self.fileNumbers {
            players[number] = try? AVAudioPlayer(
                contentsOf: folder.appendingPathComponent("sound\(number).wav"))
        }
        self.players = players
    }

    public var hasSounds: Bool { !players.isEmpty }

    public var isMuted: Bool {
        get { queue.sync { muted } }
        set {
            queue.async { [self] in
                muted = newValue
                if newValue { current?.stop() }
            }
        }
    }

    public func play(_ sound: Int) {
        queue.async { [self] in
            guard !muted, let player = players[Self.fileNumber(for: sound)] else { return }
            current?.stop()
            player.currentTime = 0
            player.play()
            current = player
        }
    }

    /// Cuts off what is playing: a pause, or the picture going away.
    public func silence() {
        queue.async { [self] in current?.stop() }
    }
}
