import Flutter
import UIKit
import AVFoundation
import MediaPlayer

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var backgroundAudio: BackgroundAudioController?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // UIScene 方式: プラグイン登録とメソッドチャンネル作成はここで行う
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "beauty_timer/background",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    let controller = BackgroundAudioController(channel: channel)
    self.backgroundAudio = controller
    channel.setMethodCallHandler { [weak controller] call, result in
      controller?.handle(call, result: result)
    }
  }
}

/// ロック中もアプリを動かし続けるための無音再生と、
/// ロック画面（Now Playing）の表示・操作を担当する。
final class BackgroundAudioController: NSObject {
  private let channel: FlutterMethodChannel
  private var player: AVAudioPlayer?
  private var commandsRegistered = false
  private var observing = false

  init(channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      start()
      result(nil)
    case "stop":
      stop()
      result(nil)
    case "updateNowPlaying":
      if let args = call.arguments as? [String: Any] {
        updateNowPlaying(args)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - 開始 / 終了

  private func start() {
    activateSession()
    if player == nil {
      player = makeSilentPlayer()
    }
    if player?.isPlaying == false {
      player?.play()
    }
    registerRemoteCommands()
    observeInterruptions()
  }

  private func stop() {
    player?.stop()
    player = nil
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    unregisterRemoteCommands()
    do {
      try AVAudioSession.sharedInstance().setActive(
        false, options: .notifyOthersOnDeactivation)
    } catch {
      // 無視（他のアプリが使用中など）
    }
  }

  private func activateSession() {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(.playback, mode: .default, options: [])
      try session.setActive(true)
    } catch {
      NSLog("BeautyTimer: audio session error: \(error)")
    }
  }

  // MARK: - 無音プレイヤー

  /// 1秒の無音 WAV をメモリ上で作ってループ再生する
  private func makeSilentPlayer() -> AVAudioPlayer? {
    let sampleRate: UInt32 = 8000
    let numSamples = Int(sampleRate)            // 1秒
    let dataSize = UInt32(numSamples * 2)       // 16bit mono
    var d = Data()

    func appendString(_ s: String) { d.append(s.data(using: .ascii)!) }
    func appendUInt32(_ v: UInt32) {
      var x = v.littleEndian
      d.append(Data(bytes: &x, count: 4))
    }
    func appendUInt16(_ v: UInt16) {
      var x = v.littleEndian
      d.append(Data(bytes: &x, count: 2))
    }

    appendString("RIFF")
    appendUInt32(36 + dataSize)
    appendString("WAVE")
    appendString("fmt ")
    appendUInt32(16)
    appendUInt16(1)                 // PCM
    appendUInt16(1)                 // mono
    appendUInt32(sampleRate)
    appendUInt32(sampleRate * 2)    // byte rate
    appendUInt16(2)                 // block align
    appendUInt16(16)                // bits
    appendString("data")
    appendUInt32(dataSize)
    d.append(Data(count: Int(dataSize)))

    do {
      let p = try AVAudioPlayer(data: d)
      p.numberOfLoops = -1
      p.volume = 1.0
      p.prepareToPlay()
      return p
    } catch {
      NSLog("BeautyTimer: silent player error: \(error)")
      return nil
    }
  }

  // MARK: - 割り込み（電話・Siri など）

  private func observeInterruptions() {
    if observing { return }
    observing = true
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleInterruption(_:)),
      name: AVAudioSession.interruptionNotification,
      object: AVAudioSession.sharedInstance()
    )
  }

  @objc private func handleInterruption(_ note: Notification) {
    guard let info = note.userInfo,
          let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
    if type == .ended && player != nil {
      activateSession()
      player?.play()
    }
  }

  // MARK: - ロック画面の操作ボタン

  private func registerRemoteCommands() {
    if commandsRegistered { return }
    commandsRegistered = true
    let center = MPRemoteCommandCenter.shared()

    center.playCommand.isEnabled = true
    center.playCommand.addTarget { [weak self] _ in
      self?.channel.invokeMethod("remote", arguments: "play")
      return .success
    }
    center.pauseCommand.isEnabled = true
    center.pauseCommand.addTarget { [weak self] _ in
      self?.channel.invokeMethod("remote", arguments: "pause")
      return .success
    }
    center.togglePlayPauseCommand.isEnabled = true
    center.togglePlayPauseCommand.addTarget { [weak self] _ in
      self?.channel.invokeMethod("remote", arguments: "toggle")
      return .success
    }

    // タイマーでは使わない操作は無効化
    center.nextTrackCommand.isEnabled = false
    center.previousTrackCommand.isEnabled = false
    center.skipForwardCommand.isEnabled = false
    center.skipBackwardCommand.isEnabled = false
    center.seekForwardCommand.isEnabled = false
    center.seekBackwardCommand.isEnabled = false
    center.changePlaybackPositionCommand.isEnabled = false
  }

  private func unregisterRemoteCommands() {
    guard commandsRegistered else { return }
    commandsRegistered = false
    let center = MPRemoteCommandCenter.shared()
    center.playCommand.removeTarget(nil)
    center.pauseCommand.removeTarget(nil)
    center.togglePlayPauseCommand.removeTarget(nil)
    center.playCommand.isEnabled = false
    center.pauseCommand.isEnabled = false
    center.togglePlayPauseCommand.isEnabled = false
  }

  // MARK: - ロック画面の表示

  private func updateNowPlaying(_ args: [String: Any]) {
    var info: [String: Any] = [:]
    info[MPMediaItemPropertyTitle] = (args["title"] as? String) ?? "Beauty Timer"
    info[MPMediaItemPropertyArtist] = (args["subtitle"] as? String) ?? ""

    let elapsed = (args["elapsed"] as? Double) ?? 0
    let duration = (args["duration"] as? Double) ?? 0
    let playing = (args["playing"] as? Bool) ?? false

    info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
    if duration > 0 {
      info[MPMediaItemPropertyPlaybackDuration] = duration
    }
    info[MPNowPlayingInfoPropertyPlaybackRate] = playing ? 1.0 : 0.0
    info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = 1.0

    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }
}
