import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:e_dac/common/core/constants/api_endpoints.dart';
import 'package:e_dac/common/core/utils/download_notification_helper.dart';
import 'package:e_dac/common/widgets/custom_toast.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

class DownloadHelper {
  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(minutes: 5),
    ),
  );

  /// Active downloads set to prevent duplicate concurrent downloads for the same URL.
  static final Set<String> _activeDownloads = {};

  /// Checks if a URL is currently downloading.
  static bool isDownloading(String url) {
    return _activeDownloads.contains(url.trim());
  }

  static Future<void> download({
    required String url,
    required String fileName,
    bool saveToDownloads = true,
    Map<String, dynamic>? headers,
    Function(double progress)? onProgress,
    int? notificationId,
  }) async {
    final downloadKey = url.trim();

    if (_activeDownloads.contains(downloadKey)) {
      print('Download already in progress for $fileName ($downloadKey)');
      return;
    }

    _activeDownloads.add(downloadKey);
    final notifId = notificationId ?? (downloadKey.hashCode.abs() % 100000 + 1000);

    final safeFileName = fileName.replaceAll(
      RegExp(r'[\\/:*?"<>|]'),
      '_',
    );

    try {
      // 1. Validate URL.
      final uri = Uri.tryParse(url);

      if (uri == null ||
          !uri.hasScheme ||
          (uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty) {
        throw Exception('Invalid download URL');
      }

      // 2. Validate filename.
      if (safeFileName.trim().isEmpty) {
        throw Exception('Invalid file name');
      }

      // 3. Request notification permission.
      await DownloadNotificationHelper.requestPermission();

      // 4. Check storage permission.
      final permissionGranted = await _checkPermission();

      if (!permissionGranted) {
        throw Exception('Storage permission denied');
      }

      // 5. Show initial progress notification.
      await DownloadNotificationHelper.showProgress(
        fileName: safeFileName,
        progress: 0,
        notificationId: notifId,
      );

      // 6. Download file.
      final response = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          headers: headers,
          receiveTimeout: const Duration(minutes: 5),
        ),
        onReceiveProgress: (received, total) {
          if (total > 0) {
            final progress = received / total;
            final percentage = (progress * 100).clamp(0, 100).toInt();

            onProgress?.call(progress);

            // Update progress notification.
            DownloadNotificationHelper.showProgress(
              fileName: safeFileName,
              progress: percentage,
              notificationId: notifId,
            );
          }
        },
      );

      // 7. Validate response.
      if (response.statusCode != 200 || response.data == null) {
        throw Exception(
          'Download failed: HTTP ${response.statusCode}',
        );
      }

      if (response.data!.isEmpty) {
        throw Exception('Downloaded file is empty');
      }

      // 8. Extract filename and extension.
      final extension = safeFileName.contains('.')
          ? safeFileName.split('.').last.toLowerCase()
          : 'bin';

      final name = safeFileName.contains('.')
          ? safeFileName.substring(
              0,
              safeFileName.lastIndexOf('.'),
            )
          : safeFileName;

      // 9. Convert response to bytes.
      final bytes = Uint8List.fromList(response.data!);

      // 10. Save file and obtain saved path.
      String? savedPath;

      if (Platform.isAndroid && saveToDownloads) {
        savedPath = await FileSaver.instance.saveToDownloads(
          name: name,
          bytes: bytes,
          fileExtension: extension,
          mimeType: _getMimeType(extension),
          subfolder: 'e_dac',
        );
      } else {
        savedPath = await FileSaver.instance.saveFile(
          name: name,
          bytes: bytes,
          fileExtension: extension,
          mimeType: _getMimeType(extension),
        );
      }

      if (savedPath == null || savedPath.isEmpty) {
        throw Exception('Unable to obtain saved file path');
      }

      // 11. Update progress.
      onProgress?.call(1.0);

      // 12. Show completed notification with clickable file path.
      await DownloadNotificationHelper.showCompleted(
        fileName: safeFileName,
        filePath: savedPath,
        savedToDownloads: Platform.isAndroid && saveToDownloads,
        notificationId: notifId,
      );

      print('Download completed: $safeFileName');
      print('Saved file path: $savedPath');
    } on DioException catch (e) {
      print('Network error: ${e.message}');

      await DownloadNotificationHelper.showFailed(
        fileName: safeFileName.trim().isNotEmpty ? safeFileName : fileName,
        notificationId: notifId,
      );

      throw Exception('Download failed: ${e.message}');
    } catch (e) {
      print('Download error: $e');

      await DownloadNotificationHelper.showFailed(
        fileName: safeFileName.trim().isNotEmpty ? safeFileName : fileName,
        notificationId: notifId,
      );

      rethrow;
    } finally {
      _activeDownloads.remove(downloadKey);
    }
  }

  // Android permission handling.
  static Future<bool> _checkPermission() async {
    if (!Platform.isAndroid) return true;

    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final sdkVersion = androidInfo.version.sdkInt;

    // Android 10+ uses scoped storage.
    if (sdkVersion >= 29) return true;

    final status = await Permission.storage.request();

    return status.isGranted;
  }

  // MIME type mapping.
  static MimeType _getMimeType(String extension) {
    switch (extension.toLowerCase()) {
      case 'jpg':
      case 'jpeg':
        return MimeType.jpeg;

      case 'png':
        return MimeType.png;

      case 'pdf':
        return MimeType.pdf;

      case 'txt':
        return MimeType.text;

      default:
        return MimeType.other;
    }
  }

  /// Direct helper to download an EDAC post/announcement asset via [downloadAsset] API.
  /// Handles deduplication and triggers asynchronously in the background.
  static Future<void> downloadAsset(
    BuildContext context,
    String? rawAssetUri, {
    String? fileName,
  }) async {
    if (rawAssetUri == null || rawAssetUri.trim().isEmpty) {
      CustomToast.fail(context, 'No asset URL available to download');
      return;
    }

    final cleanUri = rawAssetUri.trim();
    final fullUri = (cleanUri.startsWith('http://') || cleanUri.startsWith('https://'))
        ? cleanUri
        : '${ApiEndpoints.assetCdnUrl}${cleanUri.startsWith('/') ? cleanUri.substring(1) : cleanUri}';

    final downloadUrl = ApiEndpoints.downloadAsset(fullUri);

    String saveFileName = (fileName != null && fileName.trim().isNotEmpty)
        ? fileName.trim()
        : (Uri.tryParse(fullUri)?.pathSegments.lastWhere((s) => s.isNotEmpty, orElse: () => '') ?? '');

    if (saveFileName.isEmpty) {
      saveFileName = 'edac_asset_${DateTime.now().millisecondsSinceEpoch}';
    }

    if (!saveFileName.contains('.')) {
      final lower = fullUri.toLowerCase();
      if (lower.contains('.png')) {
        saveFileName += '.png';
      } else if (lower.contains('.jpg') || lower.contains('.jpeg')) {
        saveFileName += '.jpg';
      } else if (lower.contains('.pdf')) {
        saveFileName += '.pdf';
      } else if (lower.contains('.webp')) {
        saveFileName += '.webp';
      } else if (lower.contains('.gif')) {
        saveFileName += '.gif';
      } else if (lower.contains('.doc') || lower.contains('.docx')) {
        saveFileName += '.docx';
      }
    }

    if (isDownloading(downloadUrl)) {
      CustomToast.alert(context, 'Download already in progress for $saveFileName');
      return;
    }

    unawaited(
      download(
        url: downloadUrl,
        fileName: saveFileName,
        headers: const {
          'Accept': '*/*',
          'User-Agent':
              'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1',
        },
      ).catchError((e) {
        print('Async download failure: $e');
        if (context.mounted) {
          CustomToast.fail(context, 'Download failed for $saveFileName');
        }
      }),
    );
  }

  /// Shows a bottom modal sheet to list and download multiple assets.
  static void showAssetsDownloadSheet(
    BuildContext context, {
    required String postTitle,
    required List<({String? url, String? name, bool isImage})> assets,
    Color? themeColor,
  }) {
    final primaryColor = themeColor ?? Theme.of(context).primaryColor;
    final validAssets = assets
        .where((a) => a.url != null && a.url!.trim().isNotEmpty)
        .toList();

    if (validAssets.isEmpty) {
      CustomToast.fail(context, 'No downloadable assets available');
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Download Assets (${validAssets.length})',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).textTheme.titleLarge?.color,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (validAssets.length > 1)
                      TextButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          for (final a in validAssets) {
                            downloadAsset(context, a.url, fileName: a.name);
                          }
                        },
                        icon: Icon(Icons.download_rounded, size: 16, color: primaryColor),
                        label: Text(
                          'Download All',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: primaryColor,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  postTitle.isNotEmpty ? postTitle : 'Tap any asset to download it directly.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).textTheme.bodySmall?.color,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: validAssets.length,
                    separatorBuilder: (context, index) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final item = validAssets[index];
                      final name = (item.name != null && item.name!.trim().isNotEmpty)
                          ? item.name!.trim()
                          : 'Attachment ${index + 1}';

                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: primaryColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            item.isImage ? Icons.image_rounded : Icons.insert_drive_file_rounded,
                            color: primaryColor,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          name,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          item.isImage ? 'Image Asset' : 'Document Asset',
                          style: const TextStyle(fontSize: 11),
                        ),
                        trailing: ElevatedButton.icon(
                          onPressed: () {
                            downloadAsset(context, item.url, fileName: name);
                          },
                          icon: const Icon(Icons.file_download_rounded, size: 16),
                          label: const Text('Download'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryColor,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
