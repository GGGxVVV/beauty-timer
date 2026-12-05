import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// iOS のバックグラウンド再生 / ロック画面コントロール連携。
///
/// - ロック中もアプリが止まらないよう、無音を再生し続ける（ネイティブ側）
/// - ロック画面の「再生中」に経過時間と 再生/一時停止 ボタンを表示する
///
/// iOS 以外（Web / Android）では何もしない。
class BackgroundService {
  static const MethodChannel _channel =
      MethodChannel('beauty_timer/background');

  /// ロック画面からの操作（'play' / 'pause' / 'toggle'）
  void Function(String command)? onRemoteCommand;

  bool _handlerSet = false;

  bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  void _ensureHandler() {
    if (_handlerSet) return;
    _handlerSet = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'remote') {
        final cmd = call.arguments;
        if (cmd is String) onRemoteCommand?.call(cmd);
      }
      return null;
    });
  }

  /// バックグラウンド再生を開始（オーディオセッション有効化 + 無音ループ）
  Future<void> start() async {
    if (!_supported) return;
    _ensureHandler();
    try {
      await _channel.invokeMethod('start');
    } catch (e) {
      if (kDebugMode) debugPrint('BackgroundService.start error: $e');
    }
  }

  /// バックグラウンド再生を終了（ロック画面の表示も消す）
  Future<void> stop() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod('stop');
    } catch (e) {
      if (kDebugMode) debugPrint('BackgroundService.stop error: $e');
    }
  }

  /// ロック画面の「再生中」表示を更新
  /// [durationSeconds] が 0 以下なら 上限なし（経過時間のみ）として扱う
  Future<void> updateNowPlaying({
    required String title,
    required String subtitle,
    required double elapsedSeconds,
    required double durationSeconds,
    required bool playing,
  }) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod('updateNowPlaying', <String, dynamic>{
        'title': title,
        'subtitle': subtitle,
        'elapsed': elapsedSeconds,
        'duration': durationSeconds,
        'playing': playing,
      });
    } catch (e) {
      if (kDebugMode) debugPrint('BackgroundService.update error: $e');
    }
  }
}
