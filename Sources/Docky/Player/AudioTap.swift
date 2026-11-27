import AudioToolbox
import CoreAudio
import DockyCore
import Foundation
import os

/// Misst die Lautstärke des Systemtons über einen Core-Audio-Abgriff. Je Block wird nur der
/// Pegel berechnet; Ton wird weder gespeichert noch weitergegeben.
final class AudioTap: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: Float(0))
    private let objects: OSAllocatedUnfairLock<Handles>

    private struct Handles {
        var tap: AudioObjectID
        var device: AudioObjectID
        var proc: AudioDeviceIOProcID?
    }

    /// Effektivwert des letzten Blocks.
    var rms: Float { state.withLock { $0 } }

    /// `nil`, wenn macOS den Abgriff nicht anlegt.
    init?() {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.name = "Docky"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return nil }
        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Docky Pegel",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        var device = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(settings as CFDictionary, &device) == noErr else {
            AudioHardwareDestroyProcessTap(tap)
            return nil
        }
        objects = OSAllocatedUnfairLock(uncheckedState: Handles(tap: tap, device: device, proc: nil))
        var proc: AudioDeviceIOProcID?
        let level = state
        let status = AudioDeviceCreateIOProcIDWithBlock(
            &proc, device, DispatchQueue(label: "local.docky.audio", qos: .userInteractive)
        ) { _, input, _, _, _ in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            var loudest: Float = 0
            for buffer in buffers {
                guard let data = buffer.mData else { continue }
                let samples = UnsafeBufferPointer(
                    start: data.assumingMemoryBound(to: Float.self),
                    count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                )
                loudest = max(loudest, AudioLevel.rms(samples))
            }
            let result = loudest
            level.withLock { $0 = result }
        }
        guard status == noErr, let proc, AudioDeviceStart(device, proc) == noErr else {
            if let proc { AudioDeviceDestroyIOProcID(device, proc) }
            AudioHardwareDestroyAggregateDevice(device)
            AudioHardwareDestroyProcessTap(tap)
            return nil
        }
        objects.withLockUnchecked { $0.proc = proc }
    }

    deinit {
        let handles = objects.withLockUnchecked { $0 }
        if let proc = handles.proc {
            AudioDeviceStop(handles.device, proc)
            AudioDeviceDestroyIOProcID(handles.device, proc)
        }
        AudioHardwareDestroyAggregateDevice(handles.device)
        AudioHardwareDestroyProcessTap(handles.tap)
    }
}
