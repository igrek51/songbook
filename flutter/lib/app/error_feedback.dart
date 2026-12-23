import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api/api_exception.dart';
import '../l10n/app_strings.dart';

const int _maxSummaryLength = 140;
const int _maxResponsePreviewLength = 2000;

/// Returns a concise, single-line human-readable summary for [error] suitable
/// for snackbars or inline labels without dumping raw exception wrappers.
String formatErrorSummary(AppStrings s, Object error) {
  final rawSummary = _extractErrorSummary(s, error);
  final singleLine = rawSummary.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (singleLine.isEmpty) {
    return s.t('Unexpected error occurred.', 'Wystąpił nieoczekiwany błąd.');
  }
  if (singleLine.length <= _maxSummaryLength) {
    return singleLine;
  }
  return '${singleLine.substring(0, _maxSummaryLength - 3)}...';
}

String _extractErrorSummary(AppStrings s, Object error) {
  if (error is ApiException) {
    final message = error.message.trim();
    if (error.isNetworkError) {
      return message.isNotEmpty
          ? message
          : s.t(
              'Unable to reach server. Check your internet connection.',
              'Brak połączenia z serwerem. Sprawdź połączenie z internetem.',
            );
    }
    if (message.isNotEmpty) {
      if (error.statusCode != null && !message.contains('${error.statusCode}')) {
        return '$message (HTTP ${error.statusCode})';
      }
      return message;
    }
    if (error.statusCode != null) {
      return s.t(
        'Server returned an error (HTTP ${error.statusCode}).',
        'Serwer zwrócił błąd (HTTP ${error.statusCode}).',
      );
    }
    return error.code;
  }
  if (error is DioException) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return s.t(
          'Connection timed out. Please try again.',
          'Przekroczono czas połączenia. Spróbuj ponownie.',
        );
      case DioExceptionType.connectionError:
        return s.t(
          'Unable to reach server. Check your internet connection.',
          'Brak połączenia z serwerem. Sprawdź połączenie z internetem.',
        );
      case DioExceptionType.cancel:
        return s.t('Request was cancelled.', 'Żądanie zostało anulowane.');
      case DioExceptionType.badResponse:
        final status = error.response?.statusCode;
        final data = error.response?.data;
        if (data is Map) {
          final detail = data['detail'] ?? data['message'] ?? data['error'];
          if (detail is String && detail.trim().isNotEmpty) {
            return detail.trim();
          }
        }
        if (status == 401 || status == 403) {
          return s.t(
            'Authorization expired. Please sign in again.',
            'Sesja wygasła. Zaloguj się ponownie.',
          );
        }
        if (status != null) {
          return s.t(
            'Server returned an error (HTTP $status).',
            'Serwer zwrócił błąd (HTTP $status).',
          );
        }
        return s.t(
          'Network error occurred. Please try again.',
          'Wystąpił błąd sieci. Spróbuj ponownie.',
        );
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return s.t(
          'Network error occurred. Please try again.',
          'Wystąpił błąd sieci. Spróbuj ponownie.',
        );
    }
  }
  final raw = error.toString().trim();
  for (final prefix in const [
    'Exception: ',
    'StateError: ',
    'Bad state: ',
    'FormatException: ',
  ]) {
    if (raw.startsWith(prefix)) {
      final clean = raw.substring(prefix.length).trim();
      if (clean.isNotEmpty) return clean;
    }
  }
  return raw;
}

/// Builds a detailed, secret-safe plain-text report for [error] suitable for
/// display in a selectable details dialog and copying to the clipboard.
/// Never includes request headers or query parameters.
String formatErrorDetails(
  Object error, {
  String? contextMessage,
  StackTrace? stackTrace,
}) {
  final buffer = StringBuffer();
  final cleanContext = contextMessage?.trim();
  if (cleanContext != null && cleanContext.isNotEmpty) {
    buffer.writeln('Context: $cleanContext');
  }
  if (error is ApiException) {
    buffer.writeln('Type: ApiException');
    buffer.writeln('Message: ${error.message}');
    if (error.statusCode != null) {
      buffer.writeln('Status: ${error.statusCode}');
    }
    buffer.writeln('Code: ${error.code}');
    if (error.errorType != null && error.errorType!.trim().isNotEmpty) {
      buffer.writeln('Error type: ${error.errorType}');
    }
    final cause = error.cause;
    if (cause != null) {
      buffer.writeln('---');
      _appendCauseDetails(buffer, cause);
    }
  } else if (error is DioException) {
    _appendDioDetails(buffer, error);
  } else {
    buffer.write(error.toString());
  }
  if (stackTrace != null) {
    final stack = stackTrace.toString().trim();
    if (stack.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('---')
        ..writeln('Stack trace:')
        ..write(stack);
    }
  }
  return buffer.toString().trimRight();
}

void _appendCauseDetails(StringBuffer buffer, Object cause) {
  if (cause is DioException) {
    _appendDioDetails(buffer, cause);
    return;
  }
  buffer.write('Cause: $cause');
}

void _appendDioDetails(StringBuffer buffer, DioException error) {
  buffer.writeln('Type: DioException (${error.type.name})');
  final req = error.requestOptions;
  if (req.method.isNotEmpty || req.path.isNotEmpty) {
    final cleanPath = Uri.tryParse(req.path)?.path ?? req.path;
    buffer.writeln('Request: ${req.method} $cleanPath');
  }
  final status = error.response?.statusCode;
  if (status != null) {
    buffer.writeln('Status: $status');
  }
  final msg = error.message?.trim();
  if (msg != null && msg.isNotEmpty) {
    buffer.writeln('Message: $msg');
  }
  final data = error.response?.data;
  if (data != null) {
    final text = data.toString().trim();
    if (text.isNotEmpty) {
      final preview = text.length > _maxResponsePreviewLength
          ? '${text.substring(0, _maxResponsePreviewLength)}...'
          : text;
      buffer.write('Response: $preview');
    }
  }
}

/// Shows a modal dialog displaying the full selectable error message and a
/// Copy button for sharing diagnostics.
Future<void> showErrorDetailsDialog(
  BuildContext context, {
  required String summary,
  required String details,
  String? title,
  AppStrings? strings,
  ScaffoldMessengerState? messenger,
}) async {
  final s = strings ?? AppStrings.of(context);
  final resolvedMessenger = messenger ?? ScaffoldMessenger.maybeOf(context);
  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final colorScheme = theme.colorScheme;
      return AlertDialog(
        title: Text(title ?? s.t('Error details', 'Szczegóły błędu')),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SelectableText(
                  summary,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colorScheme.error,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: SelectableText(
                    details,
                    key: const ValueKey<String>('error_details_text'),
                    style: const TextStyle(
                      fontFamily: 'RobotoMono',
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            key: const ValueKey<String>('error_details_copy_btn'),
            onPressed: () {
              unawaited(Clipboard.setData(ClipboardData(text: details)));
              resolvedMessenger
                ?..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(
                      s.t(
                        'Error details copied to clipboard',
                        'Skopiowano szczegóły błędu do schowka',
                      ),
                    ),
                  ),
                );
            },
            icon: const Icon(Icons.copy, size: 18),
            label: Text(s.t('Copy', 'Kopiuj')),
          ),
          FilledButton(
            key: const ValueKey<String>('error_details_close_btn'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(s.t('Close', 'Zamknij')),
          ),
        ],
      );
    },
  );
}

/// Shows `"Communication breakdown: <summary>"` with a `DETAILS` action that
/// opens the full error dialog with clipboard copy support.
void showCommunicationErrorSnackBar(
  BuildContext context,
  Object error, {
  String? contextMessage,
  StackTrace? stackTrace,
  Duration duration = const Duration(seconds: 6),
}) {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final s = AppStrings.of(context);
  showCommunicationErrorSnackBarWithKeys(
    messenger: messenger,
    navigator: navigator,
    strings: s,
    error: error,
    contextMessage: contextMessage,
    stackTrace: stackTrace,
    duration: duration,
  );
}

/// Same as [showCommunicationErrorSnackBar], accepting explicit messenger and
/// navigator handles for global listeners such as `SongbookApp`.
void showCommunicationErrorSnackBarWithKeys({
  required ScaffoldMessengerState messenger,
  required NavigatorState navigator,
  required AppStrings strings,
  required Object error,
  String? contextMessage,
  StackTrace? stackTrace,
  Duration duration = const Duration(seconds: 6),
}) {
  final summary = formatErrorSummary(strings, error);
  final details = formatErrorDetails(
    error,
    contextMessage: contextMessage,
    stackTrace: stackTrace,
  );
  final prefix = strings.t('Communication breakdown', 'Błąd komunikacji');
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: duration,
        persist: false,
        content: Text(
          '$prefix: $summary',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        action: SnackBarAction(
          label: strings.t('DETAILS', 'SZCZEGÓŁY'),
          onPressed: () {
            if (!navigator.mounted) return;
            unawaited(
              showErrorDetailsDialog(
                navigator.context,
                summary: summary,
                details: details,
                strings: strings,
                messenger: messenger,
              ),
            );
          },
        ),
      ),
    );
}
