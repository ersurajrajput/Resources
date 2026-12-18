import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:open_filex/open_filex.dart';

class DownloadNotificationHelper {
  static final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  static const int _defaultNotificationId = 1001;

  static const String _channelId = 'download_channel_v2';
  static const String _channelName = 'Downloads';
  static const MethodChannel _fileOpenChannel =
      MethodChannel('com.example.e_dac/downloads');

  // Initialize notification service.
  static Future<void> initialize() async {
    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const settings = InitializationSettings(
      android: androidSettings,
    );

    await _notifications.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: _onNotificationTap,
    );

    final android = _notifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: 'File download notifications',
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      ),
    );

    // Handle notification tap when app was terminated.
    final launchDetails =
        await _notifications.getNotificationAppLaunchDetails();

    if (launchDetails?.didNotificationLaunchApp ?? false) {
      final payload =
          launchDetails?.notificationResponse?.payload;

      if (payload != null && payload.isNotEmpty) {
        await _openDownloadedFile(payload);
      }
    }
  }

  // Handle notification click.
  static void _onNotificationTap(
    NotificationResponse response,
  ) {
    final path = response.payload;

    if (path != null && path.isNotEmpty) {
      _openDownloadedFile(path);
    }
  }

  // Open downloaded file.
  static Future<void> _openDownloadedFile(String path) async {
    try {
      var fileUri = path;
      String? mimeType;
      try {
        final payload = jsonDecode(path);
        if (payload is Map<String, dynamic>) {
          fileUri = payload['uri']?.toString() ?? path;
          mimeType = payload['mimeType']?.toString();
        }
      } on FormatException {
        // Older notifications store the file path directly as their payload.
      }

      mimeType ??= _mimeTypeForPath(fileUri);
      if (fileUri.startsWith('content://')) {
        await _fileOpenChannel.invokeMethod<void>(
          'openDownloadedFile',
          {'uri': fileUri, 'mimeType': mimeType},
        );
      } else {
        final result = await OpenFilex.open(
          fileUri,
          type: mimeType,
        );
        print('Open file result: ${result.message}');
      }
    } catch (e) {
      print('Unable to open downloaded file: $e');
    }
  }

  static String? _mimeTypeForPath(String path) {
    final lowerPath = path.toLowerCase();
    if (lowerPath.endsWith('.zip')) return 'application/zip';
    if (lowerPath.endsWith('.pdf')) return 'application/pdf';
    if (lowerPath.endsWith('.xlsx')) {
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    }
    if (lowerPath.endsWith('.png')) return 'image/png';
    if (lowerPath.endsWith('.jpg') || lowerPath.endsWith('.jpeg')) {
      return 'image/jpeg';
    }
    if (lowerPath.endsWith('.webp')) return 'image/webp';
    if (lowerPath.endsWith('.gif')) return 'image/gif';
    if (lowerPath.endsWith('.docx')) {
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    }
    if (lowerPath.endsWith('.doc')) return 'application/msword';
    if (lowerPath.endsWith('.csv')) return 'text/csv';
    return null;
  }

  // Request notification permission.
  static Future<bool> requestPermission() async {
    final android = _notifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    if (android == null) return false;

    return await android.requestNotificationsPermission() ?? false;
  }

  // Show progress notification (silent).
  static Future<void> showProgress({
    required String fileName,
    required int progress,
    int notificationId = _defaultNotificationId,
  }) async {
    const details = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: 'File download notifications',
      importance: Importance.low,
      priority: Priority.low,
      showProgress: true,
      maxProgress: 100,
      onlyAlertOnce: true,
      ongoing: true,
      playSound: false,
      enableVibration: false,
      icon: '@mipmap/ic_launcher',
    );

    await _notifications.show(
      id: notificationId,
      title: 'Downloading file',
      body: '$fileName - $progress%',
      notificationDetails: const NotificationDetails(
        android: details,
      ),
    );
  }

  // Show completed notification (with sound).
  static Future<void> showCompleted({
    required String fileName,
    required String filePath,
    bool savedToDownloads = true,
    int notificationId = _defaultNotificationId,
  }) async {
    const details = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: 'File download notifications',
      importance: Importance.high,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      ongoing: false,
      autoCancel: true,
      icon: '@mipmap/ic_launcher',
    );

    await _notifications.show(
      id: notificationId,
      title: 'Download completed',
      body: savedToDownloads
          ? '$fileName saved successfully in Downloads/e_dac.'
          : '$fileName is ready to open.',
      notificationDetails: const NotificationDetails(
        android: details,
      ),
      payload: savedToDownloads
          ? jsonEncode({
              'uri': filePath,
              'mimeType': _mimeTypeForPath(fileName),
            })
          : filePath,
    );
  }

  // Show failed notification (with sound).
  static Future<void> showFailed({
    required String fileName,
    int notificationId = _defaultNotificationId,
  }) async {
    const details = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: 'File download notifications',
      importance: Importance.high,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      ongoing: false,
      autoCancel: true,
      icon: '@mipmap/ic_launcher',
    );

    await _notifications.show(
      id: notificationId,
      title: 'Download failed',
      body: 'Unable to download $fileName',
      notificationDetails: const NotificationDetails(
        android: details,
      ),
    );
  }

  // Cancel notification.
  static Future<void> cancel({
    int notificationId = _defaultNotificationId,
  }) async {
    await _notifications.cancel(
      id: notificationId,
    );
  }
}
