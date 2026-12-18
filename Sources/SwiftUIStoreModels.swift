import Foundation
import Observation
import SwiftUI

enum StudioSection: String, CaseIterable, Identifiable {
    case overview
    case audio48k
    case settings
    case eink
    case recordings
    case battery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .audio48k: return "HD Audio"
        case .settings: return "Mic Settings"
        case .eink: return "E-Ink Studio"
        case .recordings: return "Recordings"
        case .battery: return "Battery"
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "mic.circle.fill"
        case .audio48k: return "waveform.badge.mic"
        case .settings: return "slider.horizontal.3"
        case .eink: return "photo.artframe"
        case .recordings: return "folder.fill"
        case .battery: return "battery.75percent"
        }
    }

    var legacyTabIndex: Int {
        switch self {
        case .overview: return 0
        case .settings: return 1
        case .recordings: return 2
        case .battery: return 3
        case .eink: return 4
        case .audio48k: return 5
        }
    }

    static func fromLegacyTab(_ index: Int) -> StudioSection {
        switch index {
        case 0: return .overview
        case 1: return .settings
        case 2: return .recordings
        case 3: return .battery
        case 4: return .eink
        case 5: return .audio48k
        default: return .overview
        }
    }

    static func resolve(_ raw: String) -> StudioSection? {
        if raw == "diagnostics" { return .battery }
        return StudioSection(rawValue: raw)
    }
}

enum HDAudioSubTab: String, CaseIterable, Identifiable {
    case studio = "studio"
    case compare = "compare"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .studio: return "48 kHz Mic"
        case .compare: return "Compare Quality"
        }
    }
}

enum EInkCreatorMode: String, CaseIterable, Identifiable {
    case aiGenerate
    case photo
    case templates
    case library

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aiGenerate: return "AI Art"
        case .photo: return "Photo"
        case .templates: return "Badge & QR"
        case .library: return "Saved"
        }
    }

    var systemImage: String {
        switch self {
        case .aiGenerate: return "wand.and.stars"
        case .photo: return "photo"
        case .templates: return "qrcode"
        case .library: return "square.grid.2x2"
        }
    }
}

enum AlertSurface: String, Equatable, Sendable {
    case menuBar
    case studio
}

enum ConnectFailureReason: Equatable, Sendable {
    case unreachable
    case notPaired
    case controlChannelBusy
}

enum GuardedMicAction: Identifiable, Equatable {
    case enableVirtualMic
    case startLC3Monitor
    case startLC3Recording
    case disconnectBluetooth
    case handoffToPhone

    var id: String {
        switch self {
        case .enableVirtualMic: return "virtual_mic"
        case .startLC3Monitor: return "lc3_monitor"
        case .startLC3Recording: return "lc3_record"
        case .disconnectBluetooth: return "disconnect_bt"
        case .handoffToPhone: return "handoff_phone"
        }
    }

    var actionTitle: String {
        switch self {
        case .enableVirtualMic, .startLC3Monitor, .startLC3Recording:
            return "Legacy 16 kHz Mic Is Active"
        case .disconnectBluetooth: return "Disconnect Mic Pro?"
        case .handoffToPhone: return "Switch Mic Pro to Phone?"
        }
    }

    var warningDetail: String {
        switch self {
        case .enableVirtualMic:
            return "Switching to 48 kHz Hi-Fi will release the legacy 16 kHz Bluetooth stream. Select “Insta360 Mic Pro - 48 kHz Hi-Fi” in that app for crystal-clear voice and glitch-free AirPods audio."
        case .startLC3Monitor, .startLC3Recording:
            return "Starting 48 kHz HD Audio switches wireless modes and will pause the legacy 16 kHz stream in that app."
        case .disconnectBluetooth, .handoffToPhone:
            return "Disconnecting now will stop microphone audio in that app."
        }
    }
}

struct ScopedGuardedAction: Identifiable, Equatable {
    let action: GuardedMicAction
    let surface: AlertSurface
    var id: String { "\(surface.rawValue)-\(action.id)" }
}

struct StudioAlertError: LocalizedError, Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var errorDescription: String? { title }
    var recoverySuggestion: String? { message }
}

struct CommandWriteOutcome: Sendable {
    let ok: Bool
    let error: String?
    let afterDescription: String?
}

/// Three mutually exclusive voice sound profiles. Every transition changes `noise_reduction`
/// (off / strong / weak) so the TX hardware confirms each switch with its haptic buzz, and
/// `activeProfileID` uniquely highlights whichever profile matches confirmed hardware state.
struct AudioProfilePreset: Identifiable {
    let id: String
    let name: String
    let shortName: String
    let subtitle: String
    let icon: String
    let commonTargets: [(String, String)]
    let moreTargets: [(String, String)]

    var allChanges: [(TXSettingsCodec.Group, String, String)] {
        commonTargets.map { (.txCommon, $0.0, $0.1) } + moreTargets.map { (.txMore, $0.0, $0.1) }
    }

    func matches(common: TXCommonState?, more: TXMoreState?) -> Bool {
        guard let common, let more else { return false }
        for (field, expected) in commonTargets {
            if common.valueString(for: field) != expected { return false }
        }
        for (field, expected) in moreTargets {
            if more.valueString(for: field) != expected { return false }
        }
        return true
    }

    static let all: [AudioProfilePreset] = [
        AudioProfilePreset(
            id: "studio_bright",
            name: "Studio",
            shortName: "Studio",
            subtitle: "Crisp & unfiltered · Front",
            icon: "sparkles",
            commonTargets: [
                ("noise_reduction", "off"),
                ("pure_vocals", "off"),
                ("tone", "bright"),
            ],
            moreTargets: [
                ("low_cut", "on"),
                ("auto_gain", "auto"),
                ("sound_direction", "front"),
            ]
        ),
        AudioProfilePreset(
            id: "noisy_room",
            name: "Noisy Room",
            shortName: "Noisy",
            subtitle: "Max noise canceling · Dynamic",
            icon: "wind",
            commonTargets: [
                ("noise_reduction", "strong"),
                ("pure_vocals", "on"),
                ("tone", "normal"),
            ],
            moreTargets: [
                ("low_cut", "on"),
                ("auto_gain", "dynamic"),
                ("sound_direction", "omnidirectional"),
            ]
        ),
        AudioProfilePreset(
            id: "podcast_warm",
            name: "Podcast",
            shortName: "Podcast",
            subtitle: "Warm vocals · Gentle NR",
            icon: "mic.and.signal.meter",
            commonTargets: [
                ("noise_reduction", "weak"),
                ("pure_vocals", "on"),
                ("tone", "full"),
            ],
            moreTargets: [
                ("low_cut", "on"),
                ("auto_gain", "auto"),
                ("sound_direction", "front"),
            ]
        ),
    ]
}

struct EInkPaletteColor: Identifiable {
    let id: Int
    let name: String
    let rgb: [Int]

    var swiftUIColor: Color {
        Color(red: Double(rgb[0]) / 255.0, green: Double(rgb[1]) / 255.0, blue: Double(rgb[2]) / 255.0)
    }

    static let all: [EInkPaletteColor] = [
        EInkPaletteColor(id: 0, name: "Black", rgb: wallpaperRGB[0]),
        EInkPaletteColor(id: 1, name: "White", rgb: wallpaperRGB[1]),
        EInkPaletteColor(id: 2, name: "Yellow", rgb: wallpaperRGB[2]),
        EInkPaletteColor(id: 3, name: "Red", rgb: wallpaperRGB[3]),
        EInkPaletteColor(id: 4, name: "Blue", rgb: wallpaperRGB[4]),
        EInkPaletteColor(id: 5, name: "Green", rgb: wallpaperRGB[5]),
    ]
}

struct TXCommonState: Equatable {
    var recording: Bool
    var mute: Bool
    var gainDB: Int
    var noiseReduction: String
    var pureVocals: Bool
    var tone: String

    init?(data: Data) {
        guard let decoded = try? TXSettingsCodec.decode(group: .txCommon, data: data) else { return nil }
        self.recording = (decoded["recording"] as? String) == "on"
        self.mute = (decoded["mute"] as? String) == "on"
        self.gainDB = (decoded["gain_db"] as? Int) ?? 0
        self.noiseReduction = (decoded["noise_reduction"] as? String) ?? "off"
        self.pureVocals = (decoded["pure_vocals"] as? String) == "on"
        self.tone = (decoded["tone"] as? String) ?? "normal"
    }

    func valueString(for field: String) -> String? {
        switch field {
        case "recording": return recording ? "on" : "off"
        case "mute": return mute ? "on" : "off"
        case "gain_db": return "\(gainDB)"
        case "noise_reduction": return noiseReduction
        case "pure_vocals": return pureVocals ? "on" : "off"
        case "tone": return tone
        default: return nil
        }
    }
}

struct TXMoreState: Equatable {
    var bit32Float: Bool
    var internalRecordStereo: Bool
    var loopRecording: Bool
    var recordFileType: String
    var lowCut: Bool
    var autoGain: String
    var soundDirection: String
    var powerButton: String
    var disableButtons: Bool
    var vibration: Bool
    var led: Bool
    var autoPowerOff: Bool

    init?(data: Data) {
        guard let decoded = try? TXSettingsCodec.decode(group: .txMore, data: data) else { return nil }
        self.bit32Float = (decoded["bit_32_float"] as? String) == "on"
        self.internalRecordStereo = (decoded["internal_record_stereo"] as? String) == "on"
        self.loopRecording = (decoded["loop_recording"] as? String) == "on"
        self.recordFileType = (decoded["record_file_type"] as? String) ?? "original"
        self.lowCut = (decoded["low_cut"] as? String) == "on"
        self.autoGain = (decoded["auto_gain"] as? String) ?? "off"
        self.soundDirection = (decoded["sound_direction"] as? String) ?? "omnidirectional"
        self.powerButton = (decoded["power_button"] as? String) ?? "record_then_noise_reduction"
        self.disableButtons = (decoded["disable_buttons"] as? String) == "on"
        self.vibration = (decoded["vibration"] as? String) == "on"
        self.led = (decoded["led"] as? String) == "on"
        self.autoPowerOff = (decoded["auto_power_off"] as? String) == "on"
    }

    func valueString(for field: String) -> String? {
        switch field {
        case "bit_32_float": return bit32Float ? "on" : "off"
        case "internal_record_stereo": return internalRecordStereo ? "on" : "off"
        case "loop_recording": return loopRecording ? "on" : "off"
        case "record_file_type": return recordFileType
        case "low_cut": return lowCut ? "on" : "off"
        case "auto_gain": return autoGain
        case "sound_direction": return soundDirection
        case "power_button": return powerButton
        case "disable_buttons": return disableButtons ? "on" : "off"
        case "vibration": return vibration ? "on" : "off"
        case "led": return led ? "on" : "off"
        case "auto_power_off": return autoPowerOff ? "on" : "off"
        default: return nil
        }
    }
}

struct RecordingRow: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let format: String
    let transport: String
    let sourceKind: String
    let fileTime: UInt32
    let sizeBytes: Int
    let durationSeconds: Double
    let fileID: UInt32?
    let fragment: UInt16?
    let relativePath: String?
    let usbRoot: String?

    var isTranscodedWAV: Bool { sourceKind == "wav_transcode" }

    var recordedDateText: String {
        guard fileTime > 946_684_800 else { return "—" }
        let date = Date(timeIntervalSince1970: TimeInterval(fileTime))
        return date.formatted(date: .numeric, time: .shortened)
    }

    var durationText: String {
        durationSeconds > 0 ? MicStyle.time(durationSeconds) : "—"
    }

    var transferLabel: String {
        isTranscodedWAV ? "WAV → OGG" : "OGG"
    }

    var shortFormatTag: String {
        let lower = name.lowercased()
        if lower.contains("32bit") { return "32-bit" }
        if isTranscodedWAV { return "WAV" }
        return format.uppercased()
    }

    var sizeText: String {
        sizeBytes > 0 ? MicStyle.bytes(sizeBytes) : "—"
    }

    /// Parses raw transmitter filenames like `audio_261215_030609_32bit_orig_stereo.ogg`
    /// into readable titles like `Dec 15 · 03:06 · Stereo`.
    var humanTitle: String {
        let lower = name.lowercased()
        let baseDate: String
        if fileTime > 946_684_800 {
            let date = Date(timeIntervalSince1970: TimeInterval(fileTime))
            let dayPart = date.formatted(.dateTime.month(.abbreviated).day())
            let timePart = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
            baseDate = "\(dayPart) · \(timePart)"
        } else {
            return name
        }
        var tags: [String] = []
        if lower.contains("stereo") { tags.append("Stereo") }
        else if lower.contains("mono") { tags.append("Mono") }
        if lower.contains("proc") { tags.append("Processed") }
        else if lower.contains("orig") { tags.append("Original") }
        if tags.isEmpty {
            return "Recording · \(baseDate)"
        }
        return "\(baseDate) · \(tags.joined(separator: " "))"
    }
}

struct BackupEntry: Identifiable, Hashable, Sendable {
    let id: String
    let path: String
    let createdAt: String
    let previewPath: String
    let md5Hex: String
    let isCurrentOnDevice: Bool
}

struct LocalTakeEntry: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let name: String
    let sizeBytes: Int
    let modified: Date
}

/// High-frequency 48 kHz LC3 telemetry isolated from `MicProStore` so 18 Hz meter ticks
/// only invalidate leaf meter/readout views instead of re-rendering full Forms or the MenuBar popover.
@Observable
@MainActor
final class LC3LiveMeterModel {
    var levelHistory: [Double] = Array(repeating: 0, count: 48)
    var rmsDB: Double = -120
    var peakDB: Double = -120
    var overallPeakDB: Double = -120
    var packets: Int = 0
    var frames: Int = 0
    var crcErrors: Int = 0
    var decodeErrors: Int = 0
    var plcFrames: Int = 0
    var ringFillMs: Double = 0
    var ringDriftPPM: Double = 0
    var ringUnderruns: Int = 0
    var ringOverrunTrims: Int = 0
    var elapsed: TimeInterval = 0

    func update(from session: LC3AudioSession, ringHealth: RingHealthSnapshot? = nil) {
        let nextElapsed = session.elapsedSeconds
        if abs(elapsed - nextElapsed) >= 0.05 || (nextElapsed == 0 && elapsed != 0) {
            elapsed = nextElapsed
        }
        if packets != session.packetCount { packets = session.packetCount }
        if frames != session.frameCount { frames = session.frameCount }
        if crcErrors != session.crcErrors { crcErrors = session.crcErrors }
        if decodeErrors != session.decodeErrors { decodeErrors = session.decodeErrors }
        if plcFrames != session.plcFrames { plcFrames = session.plcFrames }
        if let h = ringHealth {
            let roundedFill = (h.fillMilliseconds * 10).rounded() / 10
            if abs(ringFillMs - roundedFill) >= 0.5 || (roundedFill == 0 && ringFillMs != 0) {
                ringFillMs = roundedFill
            }
            if abs(ringDriftPPM - h.estimatedDriftPPM) >= 0.5 || (h.estimatedDriftPPM == 0 && ringDriftPPM != 0) {
                ringDriftPPM = h.estimatedDriftPPM
            }
            if ringUnderruns != h.underrunCount { ringUnderruns = h.underrunCount }
            if ringOverrunTrims != h.overrunTrimCount { ringOverrunTrims = h.overrunTrimCount }
        } else if !session.active {
            if ringFillMs != 0 { ringFillMs = 0 }
            if ringDriftPPM != 0 { ringDriftPPM = 0 }
        }
        if abs(rmsDB - session.latestRMSDB) >= 0.1 || (session.latestRMSDB <= -119 && rmsDB > -119) {
            rmsDB = session.latestRMSDB
        }
        if abs(peakDB - session.latestPeakDB) >= 0.1 || (session.latestPeakDB <= -119 && peakDB > -119) {
            peakDB = session.latestPeakDB
        }
        if overallPeakDB != session.peakOverallDB { overallPeakDB = session.peakOverallDB }
        if levelHistory != session.levelHistory { levelHistory = session.levelHistory }
    }
}
