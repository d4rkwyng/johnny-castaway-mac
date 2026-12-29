//
//  Johnny Castaway for iOS/iPadOS
//  GPL-3.0-or-later; see LICENSE.
//

import AVFoundation
import Foundation
import JohnnyEngine

/// soundN.wav playback via AVAudioPlayer; missing files stay silent.
/// Uses the ambient session so it mixes with the user's music and
/// respects the silent switch.
public final class IOSWavPlayer: SamplePlayer {
    private var players: [Int: AVAudioPlayer] = [:]
    private let queue = DispatchQueue(label: "net.cyduck.johnny.sound")
    private var isMuted = false

    public init(directory: URL) {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        #endif
        for n in 0..<25 {
            let url = directory.appendingPathComponent("sound\(n).wav")
            if let p = try? AVAudioPlayer(contentsOf: url) {
                p.prepareToPlay()
                players[n] = p
            }
        }
    }

    public var loadedSampleCount: Int { players.count }

    public func setMuted(_ muted: Bool) {
        queue.async { [self] in
            isMuted = muted
            if muted { players.values.forEach { $0.stop() } }
        }
    }

    /// Cuts off whatever is playing (pause, or the app leaving the screen).
    public func silence() {
        queue.async { [players] in players.values.forEach { $0.stop() } }
    }

    public func play(_ sampleNumber: Int) {
        queue.async { [self] in
            guard !isMuted, let p = players[sampleNumber] else { return }
            p.currentTime = 0
            p.play()
        }
    }
}
