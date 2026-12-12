import 'dart:async';

import 'package:almostfa/webview_screen.dart';
// ignore: depend_on_referenced_packages
import 'package:connectivity_plus_platform_interface/connectivity_plus_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

class _FakeConnectivityPlatform extends ConnectivityPlatform {
  final StreamController<List<ConnectivityResult>> _controller =
      StreamController<List<ConnectivityResult>>.broadcast();

  List<ConnectivityResult> currentResults = <ConnectivityResult>[
    ConnectivityResult.wifi,
  ];

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => currentResults;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      _controller.stream;

  Future<void> dispose() => _controller.close();
}

class _FakeWebViewPlatform extends WebViewPlatform {
  _FakeNavigationDelegate? latestDelegate;
  _FakeWebViewController? latestController;
  int webViewBuildCount = 0;

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) {
    latestDelegate = _FakeNavigationDelegate(params);
    return latestDelegate!;
  }

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) {
    latestController = _FakeWebViewController(params);
    return latestController!;
  }

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) {
    return _FakeWebViewWidget(
      params,
      onBuild: () => webViewBuildCount++,
    );
  }
}

class _FakeNavigationDelegate extends PlatformNavigationDelegate {
  _FakeNavigationDelegate(super.params) : super.implementation();

  PageEventCallback? onPageStarted;
  PageEventCallback? onPageFinished;
  ProgressCallback? onProgress;
  WebResourceErrorCallback? onWebResourceError;
  NavigationRequestCallback? onNavigationRequest;
  HttpResponseErrorCallback? onHttpError;

  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async {
    this.onPageStarted = onPageStarted;
  }

  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async {
    this.onPageFinished = onPageFinished;
  }

  @override
  Future<void> setOnProgress(ProgressCallback onProgress) async {
    this.onProgress = onProgress;
  }

  @override
  Future<void> setOnWebResourceError(
    WebResourceErrorCallback onWebResourceError,
  ) async {
    this.onWebResourceError = onWebResourceError;
  }

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback onNavigationRequest,
  ) async {
    this.onNavigationRequest = onNavigationRequest;
  }

  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback onHttpError) async {
    this.onHttpError = onHttpError;
  }
}

class _FakeWebViewController extends PlatformWebViewController {
  _FakeWebViewController(super.params) : super.implementation();

  int reloadCount = 0;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setBackgroundColor(Color color) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {}

  @override
  Future<void> setUserAgent(String? userAgent) async {}

  @override
  Future<void> loadRequest(LoadRequestParams params) async {}

  @override
  Future<void> runJavaScript(String javaScript) async {}

  @override
  Future<void> reload() async {
    reloadCount++;
  }

  @override
  Future<bool> canGoBack() async => false;
}

class _FakeWebViewWidget extends PlatformWebViewWidget {
  _FakeWebViewWidget(
    super.params, {
    required this.onBuild,
  }) : super.implementation();

  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) {
    onBuild();
    return const SizedBox.expand(key: ValueKey<String>('fake-webview'));
  }
}

void main() {
  late _FakeWebViewPlatform fakeWebViewPlatform;
  late _FakeConnectivityPlatform fakeConnectivityPlatform;

  setUp(() {
    fakeWebViewPlatform = _FakeWebViewPlatform();
    fakeConnectivityPlatform = _FakeConnectivityPlatform();
    WebViewPlatform.instance = fakeWebViewPlatform;
    ConnectivityPlatform.instance = fakeConnectivityPlatform;
  });

  tearDown(() async {
    await fakeConnectivityPlatform.dispose();
  });

  Widget buildApp() {
    return const MaterialApp(home: WebViewScreen());
  }

  testWidgets(
    'unmounting first-load overlay stops pulse ticker and leaves zero scheduled frames',
    (WidgetTester tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pump(const Duration(milliseconds: 50));

      // During first load, the overlay is mounted and its repeating ticker
      // keeps scheduling frames.
      expect(find.text('جاري التحميل...'), findsOneWidget);
      expect(find.byType(SpinKitPulse), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isTrue);

      // Finish initial load to unmount _FirstLoadOverlay.
      fakeWebViewPlatform.latestDelegate!.onPageFinished!(
        'https://almostfa.site',
      );

      // pumpAndSettle succeeds only when no repeating tickers remain active.
      await tester.pumpAndSettle();

      expect(find.text('جاري التحميل...'), findsNothing);
      expect(find.byType(SpinKitPulse), findsNothing);
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  testWidgets(
    'progress updates during first load and subsequent navigations do not rebuild WebViewWidget',
    (WidgetTester tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pump(const Duration(milliseconds: 50));

      final delegate = fakeWebViewPlatform.latestDelegate!;
      final buildsBeforeFirstLoadProgress =
          fakeWebViewPlatform.webViewBuildCount;

      expect(find.text('0%'), findsOneWidget);

      delegate.onProgress!(35);
      await tester.pump();
      expect(find.text('35%'), findsOneWidget);
      expect(
        fakeWebViewPlatform.webViewBuildCount,
        buildsBeforeFirstLoadProgress,
      );

      delegate.onProgress!(75);
      await tester.pump();
      expect(find.text('75%'), findsOneWidget);
      expect(
        fakeWebViewPlatform.webViewBuildCount,
        buildsBeforeFirstLoadProgress,
      );

      // Complete first load.
      delegate.onPageFinished!('https://almostfa.site');
      await tester.pumpAndSettle();

      // Start a subsequent navigation (first-load overlay stays unmounted).
      delegate.onPageStarted!('https://almostfa.site/products');
      await tester.pump();
      expect(find.text('جاري التحميل...'), findsNothing);

      final buildsBeforeNavProgress = fakeWebViewPlatform.webViewBuildCount;

      for (final p in <int>[15, 45, 70, 90]) {
        delegate.onProgress!(p);
        await tester.pump();

        final bars = tester
            .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))
            .toList();
        expect(bars, isNotEmpty);
        expect(bars.first.widthFactor, closeTo(p / 100.0, 0.0001));
      }

      // None of the progress ticks should have rebuilt WebViewWidget.
      expect(fakeWebViewPlatform.webViewBuildCount, buildsBeforeNavProgress);

      delegate.onPageFinished!('https://almostfa.site/products');
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  testWidgets(
    'error during first load stops pulse ticker and retry remounts overlay cleanly',
    (WidgetTester tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('جاري التحميل...'), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isTrue);

      // Trigger a load error before first load completes.
      fakeWebViewPlatform.latestDelegate!.onWebResourceError!(
        const WebResourceError(
          errorCode: -2,
          description: 'ERR_INTERNET_DISCONNECTED',
        ),
      );

      // Error icon plays a finite 800ms forward animation; once settled there
      // must be zero active repeating tickers.
      await tester.pumpAndSettle();

      expect(find.text('جاري التحميل...'), findsNothing);
      expect(find.text('حدث خطأ في التحميل'), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Tap retry to remount _FirstLoadOverlay and restart the pulse cleanly.
      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pump(const Duration(milliseconds: 50));

      expect(fakeWebViewPlatform.latestController!.reloadCount, 1);
      expect(find.text('جاري التحميل...'), findsOneWidget);
      expect(find.byType(SpinKitPulse), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isTrue);

      // Finish load so teardown settles cleanly.
      fakeWebViewPlatform.latestDelegate!.onPageFinished!(
        'https://almostfa.site',
      );
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  testWidgets(
    'onProgress arriving after dispose does not write to disposed ValueNotifier',
    (WidgetTester tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pump(const Duration(milliseconds: 50));

      final delegate = fakeWebViewPlatform.latestDelegate!;

      // Unmount WebViewScreen to trigger dispose().
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pumpAndSettle();

      // Late progress callback after disposal must be a safe no-op.
      expect(() => delegate.onProgress!(50), returnsNormally);
    },
  );
}
