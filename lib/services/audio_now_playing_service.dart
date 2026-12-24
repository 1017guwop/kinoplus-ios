import 'dart:async';
import 'dart:io';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';

class _KinoAudioHandler extends BaseAudioHandler with SeekHandler {
  Future<void> Function()? onRemotePlay;
  Future<void> Function()? onRemotePause;
  Future<void> Function(Duration)? onRemoteSeek;
  Future<void> Function(int seconds)? onRemoteSkip;

  @override
  Future<void> play() async => await onRemotePlay?.call();

  @override
  Future<void> pause() async => await onRemotePause?.call();

  @override
  Future<void> seek(Duration position) async =>
      await onRemoteSeek?.call(position);

  @override
  Future<void> fastForward() async => await onRemoteSkip?.call(10);

  @override
  Future<void> rewind() async => await onRemoteSkip?.call(-10);

  @override
  Future<void> stop() async {
    await onRemotePause?.call();
    playbackState.add(playbackState.value.copyWith(
      playing: false,
      processingState: AudioProcessingState.idle,
    ));
  }

  void updateNowPlaying({
    required String id,
    required String title,
    String subtitle = '',
    String? artUrl,
    Duration? duration,
  }) {
    mediaItem.add(MediaItem(
      id: id,
      title: title,
      artist: subtitle.isNotEmpty ? subtitle : 'KinoPlus',
      album: 'KinoPlus',
      artUri: (artUrl != null && artUrl.isNotEmpty)
          ? Uri.tryParse(artUrl)
          : null,
      duration: duration,
    ));
  }

  void updatePlayback({
    required bool playing,
    required Duration position,
    double speed = 1.0,
    bool buffering = false,
  }) {
    playbackState.add(PlaybackState(
      controls: [
        MediaControl.rewind,
        playing ? MediaControl.pause : MediaControl.play,
        MediaControl.fastForward,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.playPause,
      },
      processingState: buffering
          ? AudioProcessingState.buffering
          : AudioProcessingState.ready,
      playing: playing,
      updatePosition: position,
      speed: speed,
    ));
  }
}

class AudioNowPlayingService {
  AudioNowPlayingService._();
  static final AudioNowPlayingService instance = AudioNowPlayingService._();

  static const MethodChannel _iosChannel =
      MethodChannel('cz.kinoplus/ios_media');

  _KinoAudioHandler? _handler;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      _handler = await AudioService.init(
        builder: () => _KinoAudioHandler(),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'cz.kinoplus.playback',
          androidNotificationChannelName: 'KinoPlus Přehrávání',
          androidNotificationOngoing: false,
        ),
      );
    } catch (_) {
      _handler = null;
    }
  }

  void attachPlayer({
    required String id,
    required String title,
    String subtitle = '',
    String artUrl = '',
    Duration? duration,
    required Future<void> Function() onPlay,
    required Future<void> Function() onPause,
    required Future<void> Function(Duration) onSeek,
    required Future<void> Function(int seconds) onSkip,
  }) {
    final h = _handler;
    if (h == null) return;
    h.onRemotePlay = onPlay;
    h.onRemotePause = onPause;
    h.onRemoteSeek = onSeek;
    h.onRemoteSkip = onSkip;
    h.updateNowPlaying(
      id: id,
      title: title,
      subtitle: subtitle,
      artUrl: artUrl,
      duration: duration,
    );
  }

  void updateMetadata({
    required String id,
    required String title,
    String subtitle = '',
    String artUrl = '',
    Duration? duration,
  }) {
    _handler?.updateNowPlaying(
      id: id,
      title: title,
      subtitle: subtitle,
      artUrl: artUrl,
      duration: duration,
    );
  }

  void updatePlaybackState({
    required bool playing,
    required Duration position,
    double speed = 1.0,
    bool buffering = false,
  }) {
    _handler?.updatePlayback(
      playing: playing,
      position: position,
      speed: speed,
      buffering: buffering,
    );
  }

  void clear() {
    final h = _handler;
    if (h == null) return;
    h.onRemotePlay = null;
    h.onRemotePause = null;
    h.onRemoteSeek = null;
    h.onRemoteSkip = null;
    unawaited(h.stop());
  }

  Future<bool> showNativeAirPlayPicker() async {
    if (!Platform.isIOS) return false;
    try {
      final res = await _iosChannel.invokeMethod<bool>('showAirPlayPicker');
      return res == true;
    } catch (_) {
      return false;
    }
  }
}