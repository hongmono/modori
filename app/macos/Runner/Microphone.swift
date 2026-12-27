import AVFoundation
import CoreAudio
import FlutterMacOS

/// The microphone as 16-bit mono at 16 kHz. It is open exactly as long as Dart listens to the
/// channel. The first listener is asked for the permission.
final class Microphone: NSObject, FlutterStreamHandler {
  private static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!

  private var sink: FlutterEventSink?
  private var engine: AVAudioEngine?
  private var changes: NSObjectProtocol?

  init(_ messenger: FlutterBinaryMessenger) {
    super.init()
    FlutterEventChannel(name: "modori/microphone", binaryMessenger: messenger).setStreamHandler(self)
  }

  func onListen(withArguments arguments: Any?, eventSink: @escaping FlutterEventSink) -> FlutterError? {
    close()
    sink = eventSink
    let run = NSObject()
    self.run = run
    AVCaptureDevice.requestAccess(for: .audio) { allowed in
      DispatchQueue.main.async { [weak self] in
        guard let self, self.run === run else { return }
        if allowed { self.open(run) } else { self.fail("denied") }
      }
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    close()
    return nil
  }

  /// One listener. What an earlier one still delivers is dropped.
  private var run: NSObject?

  private func open(_ run: NSObject) {
    let engine = AVAudioEngine()
    let input = engine.inputNode
    let source = input.outputFormat(forBus: 0)
    guard source.sampleRate > 0, source.channelCount > 0,
      let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: source.sampleRate, channels: 1, interleaved: false),
      let converter = AVAudioConverter(from: mono, to: Self.format)
    else { return fail("unavailable") }
    input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(source.sampleRate / 10), format: source) { [weak self] buffer, _ in
      guard let first = Self.firstChannel(buffer, mono), let piece = Self.convert(first, converter) else { return }
      DispatchQueue.main.async {
        guard let self, self.run === run else { return }
        self.sink?(FlutterStandardTypedData(bytes: piece))
      }
    }
    // A microphone that is unplugged or replaced stops the engine without an error.
    changes = NotificationCenter.default.addObserver(
      forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
    ) { [weak self] _ in
      guard let self, self.run === run, self.engine?.isRunning != true else { return }
      self.fail("unavailable")
    }
    self.engine = engine
    do { try engine.start() } catch { fail("unavailable") }
  }

  /// A device can have many channels. Its microphone is the first one.
  private static func firstChannel(_ buffer: AVAudioPCMBuffer, _ mono: AVAudioFormat) -> AVAudioPCMBuffer? {
    guard let samples = buffer.floatChannelData, let copy = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: buffer.frameLength),
      let target = copy.floatChannelData
    else { return nil }
    copy.frameLength = buffer.frameLength
    let step = buffer.stride
    for i in 0..<Int(buffer.frameLength) { target[0][i] = samples[0][i * step] }
    return copy
  }

  private static func convert(_ buffer: AVAudioPCMBuffer, _ converter: AVAudioConverter) -> Data? {
    let room = Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate
    guard let piece = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(room) + 64) else { return nil }
    var given = false
    var error: NSError?
    converter.convert(to: piece, error: &error) { _, status in
      status.pointee = given ? .noDataNow : .haveData
      defer { given = true }
      return given ? nil : buffer
    }
    guard error == nil, piece.frameLength > 0, let samples = piece.int16ChannelData else { return nil }
    return Data(bytes: samples[0], count: Int(piece.frameLength) * MemoryLayout<Int16>.size)
  }

  private func fail(_ code: String) {
    let sink = sink
    close()
    sink?(FlutterError(code: code, message: nil, details: nil))
  }

  private func close() {
    run = nil
    sink = nil
    if let changes { NotificationCenter.default.removeObserver(changes) }
    changes = nil
    engine?.inputNode.removeTap(onBus: 0)
    engine?.stop()
    engine = nil
  }
}

/// A virtual sound device can keep whoever opens it waiting for good. A call opens the devices on a
/// thread that the whole app waits for, and one such wait also blocks every later sound in the same
/// process. So this program is started once more to open them first, and is ended when they do not answer.
enum SoundDevices {
  static let flag = "--open-sound-devices"
  private static let patience = 4.0

  /// In the app. Tells on the main thread whether the chosen speaker and microphone can be used.
  static func check(_ done: @escaping (Bool) -> Void) {
    let trial = Process()
    trial.executableURL = Bundle.main.executableURL
    trial.arguments = [flag]
    trial.terminationHandler = { ended in
      DispatchQueue.main.async { done(ended.terminationReason == .exit && ended.terminationStatus == 0) }
    }
    do { try trial.run() } catch { return done(false) }
    DispatchQueue.main.asyncAfter(deadline: .now() + patience) {
      if trial.isRunning { kill(trial.processIdentifier, SIGKILL) }
    }
  }

  /// In the second process. Opens both without starting them, so nothing is heard or recorded.
  static func open() -> Bool {
    [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice].allSatisfy { which in
      var address = AudioObjectPropertyAddress(
        mSelector: which, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
      var device = AudioDeviceID(kAudioObjectUnknown)
      var size = UInt32(MemoryLayout<AudioDeviceID>.size)
      guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
        device != kAudioObjectUnknown
      else { return false }
      var proc: AudioDeviceIOProcID?
      return AudioDeviceCreateIOProcID(device, { _, _, _, _, _, _, _ in noErr }, nil, &proc) == noErr
    }
  }
}

/// Lets a voice call use the microphone. The call opens it itself.
final class CallAccess {
  private let channel: FlutterMethodChannel

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "modori/call", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "prepare":
        AVCaptureDevice.requestAccess(for: .audio) { allowed in
          DispatchQueue.main.async { result(allowed) }
        }
      case "settings":
        result(NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!))
      case "devices": SoundDevices.check { result($0) }
      // Only Android has something to start: a service that keeps the call going.
      case "start", "stop": result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }
}
