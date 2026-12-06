import Foundation
import Testing
@testable import SIGIL_Catch

struct DeviceProfileTests {
    @Test @MainActor func aDeviceIsTreatedByWhatItCanTake() {
        // A Pro phone or a Pro iPad: a fast screen and memory to spare.
        #expect(DeviceProfile.tier(memory: 8_000_000_000, frameRate: 120, hot: false) == .high)
        #expect(DeviceProfile.tier(memory: 6_000_000_000, frameRate: 120, hot: false) == .high)
        // A phone from the last few years, and an older one.
        #expect(DeviceProfile.tier(memory: 4_000_000_000, frameRate: 60, hot: false) == .standard)
        #expect(DeviceProfile.tier(memory: 2_000_000_000, frameRate: 60, hot: false) == .low)
        // A hot device steps down rather than throttling mid-run.
        #expect(DeviceProfile.tier(memory: 8_000_000_000, frameRate: 120, hot: true) == .standard)
        #expect(DeviceProfile.tier(memory: 2_000_000_000, frameRate: 60, hot: true) == .low)
    }

    @Test @MainActor func theProfileKnowsThePhoneItRunsOnAndNeverAsksTooMuch() {
        let profile = DeviceProfile.shared
        #expect(!profile.model.isEmpty)
        #expect(!profile.identifier.isEmpty)
        #expect(profile.memory > 0)
        #expect(profile.tier >= .low)
        // A run never asks for more frames than the screen has, and a still
        // screen never asks for more than a run.
        #expect(profile.playFrameRate >= 30)
        #expect(profile.idleFrameRate <= profile.playFrameRate)
        // A phone that cannot take the bloom skips it rather than dropping
        // frames for it.
        #expect(!profile.drawsBloom || profile.tier >= .standard)
        #expect(profile.sparkCount(perfect: true) >= profile.sparkCount(perfect: false))
        #expect(profile.songParts >= 1)
        #expect(profile.maximumUploadedSongs >= 1)
    }
}
