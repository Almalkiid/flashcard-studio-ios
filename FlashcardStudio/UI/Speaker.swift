import AVFoundation
import CryptoKit
import NaturalLanguage
import SwiftUI

/// Reads one text at a time: its recording when there is one, else the device's most natural voice for its language. The system gives speech its own audio session:
/// other audio gets quieter while it reads and comes back when it stops.
@MainActor @Observable
final class Speaker: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    static let shared = Speaker()
    private(set) var text: String?
    @ObservationIgnored private let voice = AVSpeechSynthesizer()
    @ObservationIgnored private var current: AVSpeechUtterance?
    @ObservationIgnored private var player: AVAudioPlayer?

    private override init() {
        super.init()
        voice.usesApplicationAudioSession = false
        voice.delegate = self
        // A phone call or another app taking the sound ends a recording
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if Speaker.shared.player != nil { Speaker.shared.stop() } }
        }
    }

    /// A text's recording is named by the text itself, so a card that changes goes back to the device's voice.
    private static func recording(_ text: String) -> URL {
        let name = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined().prefix(20)
        return URL.documentsDirectory.appendingPathComponent("Recordings/\(name).m4a")
    }

    /// Plays the text's recording, if there is one. Other audio gets quieter meanwhile, as with the device's voice.
    private func play(_ text: String) -> Bool {
        guard let next = try? AVAudioPlayer(contentsOf: Self.recording(text)) else { return false }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        next.delegate = self
        guard next.play() else { return false }
        player = next
        return true
    }

    func read(_ text: String) {
        stop()
        guard !text.isEmpty else { return }
        if play(text) { self.text = text; return }
        let words = AVSpeechUtterance(string: text)
        words.voice = Self.bestVoice(for: text)
        current = words
        self.text = text
        voice.speak(words)
    }

    private static func bestVoice(for text: String) -> AVSpeechSynthesisVoice? {
        let device = AVSpeechSynthesisVoice.currentLanguageCode()
        let found = NLLanguageRecognizer()
        found.processString(text)
        // A few words are often taken for another language, so only a clear answer counts
        let sure = found.languageHypotheses(withMaximum: 1).first.flatMap { $0.value > 0.8 ? $0.key.rawValue : nil }
        let language = String((sure ?? "en").prefix(2))
        let home = device.hasPrefix(language) ? device : language == "en" ? "en-US" : nil
        let rank = { (v: AVSpeechSynthesisVoice) in (v.quality.rawValue, v.language == home ? 1 : 0) }
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(language) && $0.voiceTraits.isEmpty && ($0.quality != .default || home == nil) }
            .max { rank($0) < rank($1) } ?? home.flatMap(AVSpeechSynthesisVoice.init(language:))
    }

    func stop() {
        guard text != nil else { return }
        text = nil
        current = nil
        voice.stopSpeaking(at: .immediate)
        if let player {
            player.stop()
            self.player = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            if let current, ObjectIdentifier(current) == id { text = nil; self.current = nil }
        }
    }
}

extension Speaker {
    nonisolated func audioPlayerDidFinishPlaying(_ done: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(done)
        Task { @MainActor in if let player, ObjectIdentifier(player) == id { stop() } }
    }
}

/// Reads the text aloud, or stops.
struct SpeakButton: View {
    let text: String
    let label: String

    var body: some View {
        let on = Speaker.shared.text == text
        Button { if on { Speaker.shared.stop() } else { Speaker.shared.read(text) } } label: {
            Image(systemName: on ? "stop.fill" : "speaker.wave.2.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Palette.violetInk)
                .frame(width: 44, height: 44)
                .background(Palette.violetSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(on ? "Stop reading" : label)
    }
}
