import FoundationModels
import CoreVideo
import ImageIO

@Generable
struct ClockReading {
    @Guide(description: "True if a clock face or digital time display is clearly visible.")
    let clockDetected: Bool

    @Guide(description: "The time shown on the clock formatted as HH:MM (e.g., 03:45 or 14:20), or 'Unknown' if none is visible.")
    let formattedTime: String

    @Guide(description: "Whether the clock is 'analog' or 'digital'.")
    let clockType: String
}

@MainActor
final class ClockReaderService {
    private var isProcessing = false

    func readClock(from pixelBuffer: CVPixelBuffer) async -> ClockReading? {
        // Skip frames if the model is still working on the previous one
        guard !isProcessing else { return nil }
        guard SystemLanguageModel.default.availability == .available else { return nil }

        isProcessing = true
        defer { isProcessing = false }

        do {
            // Create a fresh session per frame so the context window doesn't fill up
            let session = LanguageModelSession {
                "You are a precise visual clock reader. Inspect the image and read the exact time shown on any analog or digital clock."
            }

            let response = try await session.respond(generating: ClockReading.self) {
                "Read the current time displayed on the clock in this camera frame."
                // AVFoundation buffers arrive unrotated; pass .right for portrait iPhone cameras
                Attachment(pixelBuffer, orientation: .right)
            }

            return response.content
        } catch {
            print("FoundationModels error: \(error)")
            return nil
        }
    }
}

