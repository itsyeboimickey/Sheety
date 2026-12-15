import SwiftUI
import Combine
import AVFoundation
#if canImport(PencilKit)
import PencilKit
#endif

struct SheetyRootView: View {
    var body: some View {
        TabView {
            ComposeScreen()
                .tabItem { Image(systemName: "pencil.and.outline"); Text("Compose") }
            TunerScreen()
                .tabItem { Image(systemName: "tuningfork"); Text("Tuner") }
            MetronomeScreen()
                .tabItem { Image(systemName: "metronome"); Text("Metronome") }
        }
    }
}

// MARK: - Compose
struct ComposeScreen: View {
    @State private var drawing = PKDrawing()
    @State private var showLoadError = false
    @State private var mode: ComposeMode = .freehand
    @State private var notes: [PlacedNote] = []
    @State private var draggingIndex: Int? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack {
                    StaffBackgroundView()
                    if mode == .freehand {
                        DrawingCanvasView(drawing: $drawing)
                    } else {
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                TapGesture().onEnded { location in }
                            )
                    }
                    NoteLayer(notes: notes)
                }
                .overlay(
                    GeometryReader { geo in
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(TapGesture().onEnded { _ in })
                            .highPriorityGesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        guard mode == .notes else { return }
                                        let point = value.location
                                        if draggingIndex == nil {
                                            // pick nearest note within 20pt
                                            if let idx = nearestNoteIndex(to: point, in: notes) { draggingIndex = idx }
                                        }
                                        if let idx = draggingIndex {
                                            var arr = notes
                                            let mapping = StaffMapping(bounds: geo.frame(in: .local))
                                            arr[idx].x = point.x
                                            arr[idx].staffStep = mapping.snap(y: point.y)
                                            notes = arr
                                        }
                                    }
                                    .onEnded { value in
                                        if draggingIndex == nil {
                                            // treat as tap to place new note
                                            guard mode == .notes else { return }
                                            let point = value.location
                                            let mapping = StaffMapping(bounds: geo.frame(in: .local))
                                            let snapped = mapping.snap(y: point.y)
                                            let new = PlacedNote(x: point.x, staffStep: snapped)
                                            notes.append(new)
                                        }
                                        draggingIndex = nil
                                    }
                            )
                    }
                )
                HStack {
                    Picker("Mode", selection: $mode) {
                        Text("Freehand").tag(ComposeMode.freehand)
                        Text("Notes").tag(ComposeMode.notes)
                    }
                    .pickerStyle(.segmented)
                    Button { drawing = PKDrawing() } label: { Label("Clear", systemImage: "trash") }
                    Button { notes.removeAll() } label: { Label("Clear Notes", systemImage: "eraser") }
                    Spacer()
                    Button { saveDrawing() } label: { Label("Save", systemImage: "square.and.arrow.down") }
                    Button { loadDrawing() } label: { Label("Load", systemImage: "square.and.arrow.up") }
                }
                .buttonStyle(.bordered)
                .padding()
            }
            .navigationTitle("Sheety – Compose")
            .alert("Failed to load drawing", isPresented: $showLoadError) { Button("OK", role: .cancel) {} }
        }
    }

    private func saveDrawing() {
        #if canImport(PencilKit)
        let data = drawing.dataRepresentation()
        do {
            let dir = try drawingsDirectory()
            try data.write(to: dir.appendingPathComponent("latest.drawing"))
            let json = try JSONEncoder().encode(notes)
            try json.write(to: dir.appendingPathComponent("latest.notes.json"))
        } catch { print("Save error: \(error)") }
        #endif
    }

    private func loadDrawing() {
        #if canImport(PencilKit)
        do {
            let dir = try drawingsDirectory()
            let durl = dir.appendingPathComponent("latest.drawing")
            let nurl = dir.appendingPathComponent("latest.notes.json")
            let data = try Data(contentsOf: durl)
            drawing = try PKDrawing(data: data)
            if FileManager.default.fileExists(atPath: nurl.path) {
                let ndata = try Data(contentsOf: nurl)
                notes = try JSONDecoder().decode([PlacedNote].self, from: ndata)
            }
        } catch { print("Load error: \(error)"); showLoadError = true }
        #endif
    }

    private func drawingsDirectory() throws -> URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let sub = dir.appendingPathComponent("Drawings", isDirectory: true)
        if !FileManager.default.fileExists(atPath: sub.path) {
            try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        }
        return sub
    }

    private func nearestNoteIndex(to point: CGPoint, in notes: [PlacedNote]) -> Int? {
        var best: (idx: Int, dist: CGFloat)? = nil
        for (i, n) in notes.enumerated() {
            let d = hypot(CGFloat(n.x) - point.x, CGFloat(n.staffStep) * 6 - 0) // rough x-only proximity
            if best == nil || d < best!.dist { best = (i, d) }
        }
        if let best, best.dist < 20 { return best.idx }
        return nil
    }
}

struct StaffBackgroundView: View {
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let top = max(24, height * 0.2)
            let spacing = min(18.0, height * 0.06)
            Canvas { context, _ in
                var path = Path()
                for i in 0..<5 {
                    let y = top + CGFloat(i) * spacing
                    path.move(to: CGPoint(x: 16, y: y))
                    path.addLine(to: CGPoint(x: width - 16, y: y))
                }
                context.stroke(path, with: .color(.secondary), lineWidth: 1)
            }
        }
    }
}

struct DrawingCanvasView: View {
    #if canImport(PencilKit)
    @Binding var drawing: PKDrawing
    @State private var canvas = PKCanvasView()
    @State private var toolPicker = PKToolPicker()

    init(drawing: Binding<PKDrawing>) {
        self._drawing = drawing
    }
    #endif

    var body: some View {
        #if canImport(PencilKit)
        CanvasBridge(drawing: $drawing, canvas: $canvas, toolPicker: $toolPicker)
        #else
        Text("Drawing not supported on this platform")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
    }
}

#if canImport(PencilKit)
struct CanvasBridge: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    @Binding var canvas: PKCanvasView
    @Binding var toolPicker: PKToolPicker

    func makeUIView(context: Context) -> PKCanvasView {
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .clear
        canvas.drawing = drawing
        toolPicker.setVisible(true, forFirstResponder: canvas)
        toolPicker.addObserver(canvas)
        DispatchQueue.main.async { canvas.becomeFirstResponder() }
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        uiView.drawing = drawing
    }
}
#endif

// MARK: - Tuner
final class SheetyTuner: ObservableObject {
    @Published var isRunning = false
    @Published var frequency: Double? = nil
    @Published var note: String = "—"
    @Published var cents: Double = 0

    private let engine = AVAudioEngine()
    private let session = AVAudioSession.sharedInstance()

    func start() async {
        guard !isRunning else { return }
        do {
            try await session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetooth])
            try await session.setActive(true)
            let input = engine.inputNode
            let format = input.inputFormat(forBus: 0)
            input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
                self?.process(buffer: buffer)
            }
            try engine.start()
            await MainActor.run { self.isRunning = true }
        } catch {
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
        guard let data = buffer.floatChannelData?[0] else { return }
        let count = Int(buffer.frameLength)
        let sr = buffer.format.sampleRate
        let freq = Pitch.estimate(samples: data, count: count, sampleRate: sr)
        DispatchQueue.main.async {
            self.frequency = freq
            if let f = freq {
                let (n, c) = Note.nameAndCents(frequency: f)
                self.note = n
                self.cents = c
            } else {
                self.note = "—"
                self.cents = 0
            }
        }
    }
}

struct TunerScreen: View {
    @StateObject private var tuner = SheetyTuner()
    var body: some View {
        VStack(spacing: 16) {
            Text("Sheety – Tuner").font(.largeTitle).bold()
            if let f = tuner.frequency {
                Text(String(format: "%.2f Hz", f)).font(.title2)
            } else {
                Text("— Hz").font(.title2)
            }
            Text(tuner.note).font(.system(size: 64, weight: .bold, design: .rounded))
            CentsBar(cents: tuner.cents)
            HStack {
                Button(tuner.isRunning ? "Stop" : "Start") {
                    if tuner.isRunning { tuner.stop() } else { Task { await tuner.start() } }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }
}

struct CentsBar: View {
    let cents: Double
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let center = width / 2
            let clamped = max(-50, min(50, cents)) / 50
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.2))
                RoundedRectangle(cornerRadius: 8)
                    .fill(clamped == 0 ? Color.green : (abs(clamped) < 0.2 ? .yellow : .red))
                    .frame(width: center + CGFloat(clamped) * center)
            }
        }
        .frame(height: 16)
        .animation(.easeOut(duration: 0.15), value: cents)
    }
}

// MARK: - Metronome
final class Metronome: ObservableObject {
    @Published var isPlaying = false
    @Published var bpm: Double = 100
    @Published var subdivision: Int = 4

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    var clickBuffer: AVAudioPCMBuffer?
    private var timer: Timer?

    init() {
        setupClick()
    }

    private func setupClick() {
        let sampleRate: Double = 44100
        let duration: Double = 0.02 // 20ms click
        let frames = AVAudioFrameCount(sampleRate * duration)
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let ptr = buffer.floatChannelData![0]
        // simple decay click
        for i in 0..<Int(frames) {
            let t = Double(i) / sampleRate
            let env = exp(-t * 80)
            ptr[i] = Float(env * sin(2 * .pi * 1000 * t))
        }
        clickBuffer = buffer

        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
    }

    func start() {
        guard !isPlaying, let buffer = clickBuffer else { return }
        do {
            try engine.start()
        } catch {
            print("Engine start error: \(error)")
            return
        }
        isPlaying = true
        player.play()
        scheduleLoop(buffer: buffer)
    }

    func stop() {
        guard isPlaying else { return }
        player.stop()
        engine.stop()
        timer?.invalidate()
        timer = nil
        isPlaying = false
    }

    func scheduleLoop(buffer: AVAudioPCMBuffer) {
        timer?.invalidate()
        let interval = 60.0 / bpm / Double(subdivision)
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self = self, self.isPlaying else { return }
            self.player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        }
        timer?.tolerance = 0.005
        timer?.fire()
    }
}

struct MetronomeScreen: View {
    @StateObject private var metro = Metronome()
    var body: some View {
        VStack(spacing: 24) {
            Text("Sheety – Metronome").font(.largeTitle).bold()
            HStack(spacing: 16) {
                Text("BPM: \(Int(metro.bpm))").monospacedDigit()
                Slider(value: $metro.bpm, in: 30...240) {
                    // update timer on bpm change
                    metro.scheduleLoop(buffer: metro.clickBuffer!)
                }
            }
            HStack(spacing: 16) {
                Text("Subdivision")
                Picker("Subdivision", selection: $metro.subdivision) {
                    ForEach([1,2,3,4,6,8], id: \.self) { v in Text("\(v)").tag(v) }
                }
                .pickerStyle(.segmented)
                .onChange(of: metro.subdivision) { _ in
                    metro.scheduleLoop(buffer: metro.clickBuffer!)
                }
            }
            HStack {
                Button(metro.isPlaying ? "Stop" : "Start") {
                    metro.isPlaying ? metro.stop() : metro.start()
                }
                .buttonStyle(.borderedProminent)
            }
            Spacer()
        }
        .padding()
    }
}

// MARK: - Helpers
enum ComposeMode: Hashable { case freehand, notes }

struct PlacedNote: Codable, Hashable {
    var x: CGFloat
    var staffStep: Int // 0 = bottom line, 1 = space above, etc.
}

struct NoteLayer: View {
    var notes: [PlacedNote]
    var body: some View {
        GeometryReader { geo in
            let mapping = StaffMapping(bounds: geo.frame(in: .local))
            Canvas { context, size in
                for note in notes {
                    let y = mapping.y(forStep: note.staffStep)
                    let rect = CGRect(x: note.x - 6, y: y - 4, width: 12, height: 8)
                    let path = Path(ellipseIn: rect)
                    context.fill(path, with: .color(.primary))
                    // simple stem
                    let stemUp = note.staffStep >= 2
                    let stemPath = Path { p in
                        if stemUp {
                            p.move(to: CGPoint(x: rect.maxX, y: rect.midY))
                            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY - 28))
                        } else {
                            p.move(to: CGPoint(x: rect.minX, y: rect.midY))
                            p.addLine(to: CGPoint(x: rect.minX, y: rect.midY + 28))
                        }
                    }
                    context.stroke(stemPath, with: .color(.primary), lineWidth: 1)
                }
            }
        }
    }
}

struct StaffMapping {
    let bounds: CGRect
    // Match StaffBackgroundView: top offset and spacing
    var top: CGFloat { max(24, bounds.height * 0.2) }
    var spacing: CGFloat { min(18.0, bounds.height * 0.06) }

    func snap(y: CGFloat) -> Int {
        // bottom line = step 0, each space/line increments by 1
        let bottomY = top + spacing * 4
        let steps = (y - bottomY) / (-spacing/2) // half-steps (line/space)
        return Int(round(steps))
    }

    func y(forStep step: Int) -> CGFloat {
        let bottomY = top + spacing * 4
        return bottomY - CGFloat(step) * (spacing/2)
    }
}

enum Pitch {
    static func estimate(samples: UnsafePointer<Float>, count: Int, sampleRate: Double) -> Double? {
        if count < 1024 { return nil }
        let minFreq = 50.0, maxFreq = 1000.0
        let minLag = Int(sampleRate / maxFreq)
        let maxLag = Int(sampleRate / minFreq)
        var bestLag = 0
        var bestValue: Float = -Float.infinity
        for lag in minLag..<maxLag {
            var sum: Float = 0
            var i = 0
            while i + lag < count { sum += samples[i] * samples[i + lag]; i += 1 }
            if sum > bestValue { bestValue = sum; bestLag = lag }
        }
        if bestLag == 0 { return nil }
        let freq = sampleRate / Double(bestLag)
        return (freq >= minFreq && freq <= maxFreq) ? freq : nil
    }
}

enum Note {
    static let names = ["C","C#","D","D#","E","F","F#","G","G#","A","A#","B"]
    static func nameAndCents(frequency f: Double) -> (String, Double) {
        let a4 = 440.0
        let noteNumber = 12 * log2(f / a4) + 69
        let rounded = round(noteNumber)
        let cents = (noteNumber - rounded) * 100
        let idx = Int(rounded) % 12
        let octave = Int(rounded) / 12 - 1
        let name = "\(names[(idx + 12) % 12])\(octave)"
        return (name, cents)
    }
}

