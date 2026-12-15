import SwiftUI
import AVFoundation
#if canImport(PencilKit)
import PencilKit
#endif

struct ContentView: View {
    var body: some View {
        TabView {
            ComposeView()
                .tabItem {
                    Image(systemName: "pencil.and.outline")
                    Text("Compose")
                }
            TunerView()
                .tabItem {
                    Image(systemName: "tuningfork")
                    Text("Tuner")
                }
        }
    }
}

// MARK: - Compose (Drawing) View
struct ComposeView: View {
    var body: some View {
        VStack(spacing: 0) {
            StaffBackground()
                .overlay(DrawingCanvas())
                .background(Color(UIColor.systemBackground))
            HStack {
                Spacer()
                Button {
                    NotificationCenter.default.post(name: .clearCanvas, object: nil)
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .buttonStyle(.bordered)
            }
            .padding()
        }
        .navigationTitle("Compose")
    }
}

// Simple 5-line staff background
struct StaffBackground: View {
    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let width = geo.size.width
            let topOffset = height * 0.2
            let spacing = min(16.0, height * 0.05)
            Canvas { context, size in
                let path = Path { p in
                    for i in 0..<5 {
                        let y = topOffset + CGFloat(i) * spacing
                        p.move(to: CGPoint(x: 16, y: y))
                        p.addLine(to: CGPoint(x: width - 16, y: y))
                    }
                }
                context.stroke(path, with: .color(.secondary), lineWidth: 1)
            }
        }
    }
}

// MARK: - Drawing Canvas using PencilKit when available
struct DrawingCanvas: View {
    #if canImport(PencilKit)
    @State private var canvasView = PKCanvasView()
    @State private var toolPicker = PKToolPicker()
    #endif

    var body: some View {
        #if canImport(PencilKit)
        CanvasRepresentable(canvasView: $canvasView, toolPicker: $toolPicker)
            .onReceive(NotificationCenter.default.publisher(for: .clearCanvas)) { _ in
                canvasView.drawing = PKDrawing()
            }
        #else
        Text("Drawing not supported on this platform")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
    }
}

#if canImport(PencilKit)
struct CanvasRepresentable: UIViewRepresentable {
    @Binding var canvasView: PKCanvasView
    @Binding var toolPicker: PKToolPicker

    func makeUIView(context: Context) -> PKCanvasView {
        canvasView.drawingPolicy = .anyInput
        canvasView.backgroundColor = .clear
        toolPicker.setVisible(true, forFirstResponder: canvasView)
        toolPicker.addObserver(canvasView)
        DispatchQueue.main.async {
            canvasView.becomeFirstResponder()
        }
        return canvasView
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {}
}
#endif

extension Notification.Name {
    static let clearCanvas = Notification.Name("ClearCanvasNotification")
}

// MARK: - Tuner
final class Tuner: ObservableObject {
    @Published var isRunning = false
    @Published var detectedFrequency: Double? = nil
    @Published var detectedNote: String = "—"
    @Published var centsOff: Double = 0

    private let engine = AVAudioEngine()
    private let session = AVAudioSession.sharedInstance()
    private let sampleRate: Double

    private var bufferSize: AVAudioFrameCount = 2048

    init() {
        self.sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
    }

    func start() async {
        guard !isRunning else { return }
        do {
            try await session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetooth])
            try await session.setActive(true)

            let input = engine.inputNode
            let format = input.inputFormat(forBus: 0)

            input.installTap(onBus: 0, bufferSize: bufferSize, format: format) { [weak self] buffer, _ in
                self?.process(buffer: buffer)
            }

            try engine.start()
            await MainActor.run { self.isRunning = true }
        } catch {
            await MainActor.run { self.isRunning = false }
            print("Tuner start error: \(error)")
        }
    }

    func stop() {
        guard isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        Task { try? await session.setActive(false) }
        isRunning = false
    }

    private func process(buffer: AVAudioPCMBuffer) {
        guard let channelData = buffer.floatChannelData?[0] else { return }
        let frameCount = Int(buffer.frameLength)
        let freq = PitchDetector.estimateFrequency(samples: channelData, sampleCount: frameCount, sampleRate: buffer.format.sampleRate)
        DispatchQueue.main.async {
            self.detectedFrequency = freq
            if let f = freq {
                let (note, cents) = NoteHelper.noteNameAndCents(for: f)
                self.detectedNote = note
                self.centsOff = cents
            } else {
                self.detectedNote = "—"
                self.centsOff = 0
            }
        }
    }
}

struct TunerView: View {
    @StateObject private var tuner = Tuner()

    var body: some View {
        VStack(spacing: 16) {
            Text("Tuner").font(.largeTitle).bold()
            if let f = tuner.detectedFrequency {
                Text(String(format: "%.2f Hz", f)).font(.title2)
            } else {
                Text("— Hz").font(.title2)
            }
            Text(tuner.detectedNote).font(.system(size: 64, weight: .bold, design: .rounded))
            CentsMeter(cents: tuner.centsOff)
            HStack {
                Button(tuner.isRunning ? "Stop" : "Start") {
                    if tuner.isRunning {
                        tuner.stop()
                    } else {
                        Task { await tuner.start() }
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }
}

struct CentsMeter: View {
    let cents: Double // -50 to +50 approx
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let center = width / 2
            let offset = max(-50, min(50, cents)) / 50.0
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.secondary.opacity(0.2))
                Rectangle()
                    .fill(offset == 0 ? Color.green : (abs(offset) < 0.2 ? .yellow : .red))
                    .frame(width: center + CGFloat(offset) * center)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .frame(height: 16)
        .animation(.easeOut(duration: 0.15), value: cents)
    }
}

// MARK: - Pitch detection helpers (naive YIN/ACF hybrid)
enum PitchDetector {
    static func estimateFrequency(samples: UnsafePointer<Float>, sampleCount: Int, sampleRate: Double) -> Double? {
        if sampleCount < 1024 { return nil }
        // Auto-correlation method for simplicity
        let minFreq = 50.0
        let maxFreq = 1000.0
        let minLag = Int(sampleRate / maxFreq)
        let maxLag = Int(sampleRate / minFreq)
        var bestLag = 0
        var bestValue: Float = -Float.infinity
        for lag in minLag..<maxLag {
            var sum: Float = 0
            var i = 0
            while i + lag < sampleCount {
                sum += samples[i] * samples[i + lag]
                i += 1
            }
            if sum > bestValue {
                bestValue = sum
                bestLag = lag
            }
        }
        if bestLag == 0 { return nil }
        let freq = sampleRate / Double(bestLag)
        return (freq >= minFreq && freq <= maxFreq) ? freq : nil
    }
}

enum NoteHelper {
    static let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    static func noteNameAndCents(for frequency: Double) -> (String, Double) {
        // A4 = 440 Hz
        let a4 = 440.0
        let semitoneRatio = pow(2.0, 1.0/12.0)
        let noteNumber = 12 * log2(frequency / a4) + 69
        let rounded = round(noteNumber)
        let cents = (noteNumber - rounded) * 100
        let idx = Int(rounded) % 12
        let octave = Int(rounded) / 12 - 1
        let name = "\(noteNames[(idx + 12) % 12])\(octave)"
        return (name, cents)
    }
}
