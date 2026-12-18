/// Utility class and helper functions for String operations in E-DAC.
class StringUtils {
  StringUtils._();

  /// Slices [text] to a maximum [length] (default: 15).
  ///
  /// If [text] length is greater than [length], it returns the sliced string.
  /// When [withEllipsis] is true and [length] > 3, it appends '...' within the slice limit.
  static String slice(
    String? text, {
    int length = 15,
    bool withEllipsis = true,
  }) {
    if (text == null || text.isEmpty) return '';
    final trimmed = text.trim();
    if (trimmed.length <= length) return trimmed;
    if (withEllipsis && length > 3) {
      return '${trimmed.substring(0, length - 3).trimRight()}...';
    }
    return trimmed.substring(0, length);
  }
}

/// Convenience top-level function to slice a string to a given [length] (default: 15).
///
/// Example:
/// ```dart
/// sliceString('AKS International School') // returns 'AKS Internat...'
/// sliceString('AKS International School', 10) // returns 'AKS Int...'
/// sliceString('EDAC School', 15) // returns 'EDAC School'
/// ```
String sliceString(
  String? text, [
  int length = 15,
  bool withEllipsis = true,
]) =>
    StringUtils.slice(text, length: length, withEllipsis: withEllipsis);
