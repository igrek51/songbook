import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/error_feedback.dart';
import 'package:songbook/core/api/api_exception.dart';
import 'package:songbook/l10n/app_strings.dart';

void main() {
  const en = AppStrings(Locale('en'));
  const pl = AppStrings(Locale('pl'));

  test('formatErrorSummary formats ApiException, DioException, and truncation cleanly', () {
    const apiErr = ApiException(
      message: 'Room not found',
      statusCode: 404,
      code: 'not_found',
    );
    expect(formatErrorSummary(en, apiErr), 'Room not found (HTTP 404)');

    const apiWithStatus = ApiException(
      message: 'Server returned HTTP 500',
      statusCode: 500,
      code: 'internal_error',
    );
    expect(formatErrorSummary(en, apiWithStatus), 'Server returned HTTP 500');

    final timeout = DioException(
      requestOptions: RequestOptions(path: '/sync'),
      type: DioExceptionType.connectionTimeout,
    );
    expect(
      formatErrorSummary(en, timeout),
      'Connection timed out. Please try again.',
    );
    expect(
      formatErrorSummary(pl, timeout),
      'Przekroczono czas połączenia. Spróbuj ponownie.',
    );

    final longErr = StateError('A' * 200);
    final summary = formatErrorSummary(en, longErr);
    expect(summary.length, 140);
    expect(summary.endsWith('...'), isTrue);
  });

  test('formatErrorDetails excludes sensitive headers and query parameters', () {
    final dioError = DioException(
      requestOptions: RequestOptions(
        method: 'GET',
        path: '/api/v2/cast/rejoin?token=SECRET_QUERY&code=OAUTH_CODE',
        headers: {
          'X-Songbook-Device-Id': 'DEVICE_SECRET_123',
          'X-Auth-Token': 'ADMIN_SECRET_456',
        },
      ),
      response: Response<Object?>(
        requestOptions: RequestOptions(path: '/api/v2/cast/rejoin'),
        statusCode: 404,
        data: {'error': 'No active previous room'},
      ),
      type: DioExceptionType.badResponse,
    );
    final apiError = ApiException.fromDioException(dioError);
    final details = formatErrorDetails(
      apiError,
      contextMessage: 'Restore failed',
    );

    expect(details, contains('Context: Restore failed'));
    expect(details, contains('Type: ApiException'));
    expect(details, contains('Status: 404'));
    expect(details, contains('Request: GET /api/v2/cast/rejoin'));
    expect(details, isNot(contains('SECRET_QUERY')));
    expect(details, isNot(contains('OAUTH_CODE')));
    expect(details, isNot(contains('DEVICE_SECRET_123')));
    expect(details, isNot(contains('ADMIN_SECRET_456')));
  });

  testWidgets('showCommunicationErrorSnackBar opens DETAILS dialog and copies full error', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<dynamic, dynamic>?)?['text']
              ?.toString();
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    const error = ApiException(
      message: 'Backend unavailable',
      statusCode: 503,
      code: 'internal_error',
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: kSupportedAppLocales,
        localizationsDelegates: const [
          AppStrings.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showCommunicationErrorSnackBar(
                context,
                error,
                contextMessage: 'Google Drive sync failed',
              ),
              child: const Text('Trigger'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Trigger'));
    await tester.pumpAndSettle();

    expect(
      find.text('Communication breakdown: Backend unavailable (HTTP 503)'),
      findsOneWidget,
    );
    expect(find.text('DETAILS'), findsOneWidget);

    await tester.tap(find.text('DETAILS'));
    await tester.pumpAndSettle();

    final textWidget = tester.widget<SelectableText>(
      find.byKey(const ValueKey<String>('error_details_text')),
    );
    expect(textWidget.data, contains('Context: Google Drive sync failed'));
    expect(textWidget.data, contains('Code: internal_error'));

    await tester.tap(find.byKey(const ValueKey<String>('error_details_copy_btn')));
    await tester.pumpAndSettle();
    expect(copied, equals(textWidget.data));
    expect(find.text('Error details copied to clipboard'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('error_details_close_btn')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Error details'), findsNothing);
  });

  testWidgets('showCommunicationErrorSnackBar localizes labels in Polish', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('pl'),
        supportedLocales: kSupportedAppLocales,
        localizationsDelegates: const [
          AppStrings.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showCommunicationErrorSnackBar(
                context,
                const ApiException(
                  message: 'Brak pokoju',
                  statusCode: 404,
                  code: 'not_found',
                ),
              ),
              child: const Text('Trigger'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Trigger'));
    await tester.pumpAndSettle();

    expect(find.text('Błąd komunikacji: Brak pokoju (HTTP 404)'), findsOneWidget);
    expect(find.text('SZCZEGÓŁY'), findsOneWidget);
  });
}
