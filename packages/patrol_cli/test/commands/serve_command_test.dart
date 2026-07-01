import 'dart:async';

import 'package:args/command_runner.dart';
import 'package:file/memory.dart';
import 'package:mocktail/mocktail.dart';
import 'package:patrol_cli/src/base/constants.dart' as constants;
import 'package:patrol_cli/src/base/exceptions.dart';
import 'package:patrol_cli/src/commands/serve.dart';
import 'package:patrol_cli/src/crossplatform/app_options.dart';
import 'package:patrol_cli/src/devices.dart';
import 'package:patrol_cli/src/ios/ios_test_backend.dart';
import 'package:patrol_cli/src/pubspec_reader.dart';
import 'package:patrol_cli/src/runner/flutter_command.dart';
import 'package:test/test.dart';

import '../src/mocks.dart';

void main() {
  const webDevice = Device(
    name: 'Chrome',
    id: 'chrome',
    targetPlatform: TargetPlatform.web,
    real: false,
  );
  const androidDevice = Device(
    name: 'Pixel',
    id: 'pixel',
    targetPlatform: TargetPlatform.android,
    real: false,
  );

  setUpAll(() {
    registerFallbackValue(const FlutterCommand('flutter'));
    registerFallbackValue(TargetPlatform.web);
    registerFallbackValue(const Stream<List<int>>.empty());
    registerFallbackValue(
      const WebAppOptions(
        flutter: FlutterAppOptions(
          command: FlutterCommand('flutter'),
          target: 'patrol_test/test_bundle.dart',
          flavor: null,
          buildMode: BuildMode.debug,
          dartDefines: <String, String>{},
          dartDefineFromFilePaths: <String>[],
          buildName: null,
          buildNumber: null,
        ),
      ),
    );
  });

  group('ServeCommand', () {
    late MockDeviceFinder deviceFinder;
    late MockTestFinderFactory testFinderFactory;
    late MockTestFinder testFinder;
    late MockTestBundler testBundler;
    late MockDartDefinesReader dartDefinesReader;
    late MockCompatibilityChecker compatibilityChecker;
    late MockPubspecReader pubspecReader;
    late MockWebTestBackend webTestBackend;
    late MockFlutterTool flutterTool;
    late MockAnalytics analytics;
    late MockLogger logger;
    late StreamController<List<int>> stdin;
    late CommandRunner<int> runner;

    setUp(() {
      deviceFinder = MockDeviceFinder();
      testFinderFactory = MockTestFinderFactory();
      testFinder = MockTestFinder();
      testBundler = MockTestBundler();
      dartDefinesReader = MockDartDefinesReader();
      compatibilityChecker = MockCompatibilityChecker();
      pubspecReader = MockPubspecReader();
      webTestBackend = MockWebTestBackend();
      flutterTool = MockFlutterTool();
      analytics = MockAnalytics();
      logger = MockLogger();
      stdin = StreamController<List<int>>.broadcast();

      when(() => logger.detail(any())).thenReturn(null);
      when(() => logger.info(any())).thenReturn(null);
      when(() => logger.err(any())).thenReturn(null);

      when(
        () => pubspecReader.read(),
      ).thenReturn(PatrolPubspecConfig.empty(flutterPackageName: 'test_app'));
      when(() => testFinderFactory.create(any())).thenReturn(testFinder);
      when(
        () => testFinder.findAllTests(
          excludes: any(named: 'excludes'),
          testFileSuffix: any(named: 'testFileSuffix'),
        ),
      ).thenReturn(['patrol_test/web/app_test.dart']);
      when(
        () => testFinder.findTests(any(), any()),
      ).thenReturn(['patrol_test/web/app_test.dart']);
      when(
        () => testBundler.getBundledTestFile(any(), web: any(named: 'web')),
      ).thenReturn(MemoryFileSystem().file('patrol_test/test_bundle.dart'));
      when(
        () => testBundler.createTestBundle(
          any(),
          any(),
          any(),
          any(),
          web: any(named: 'web'),
        ),
      ).thenReturn(null);
      when(() => dartDefinesReader.fromFile()).thenReturn({});
      when(
        () => dartDefinesReader.fromCli(args: any(named: 'args')),
      ).thenReturn({});
      when(
        () => dartDefinesReader.extractDartDefineConfigJsonMap(any()),
      ).thenReturn({});
      when(
        () => deviceFinder.find(
          any(),
          flutterCommand: any(named: 'flutterCommand'),
        ),
      ).thenAnswer((_) async => [webDevice]);
      when(
        () => compatibilityChecker.checkVersionsCompatibility(
          flutterCommand: any(named: 'flutterCommand'),
          targetPlatform: any(named: 'targetPlatform'),
        ),
      ).thenAnswer((_) async {});
      when(
        () => webTestBackend.serve(
          flutterTool,
          any(),
          stdin: any(named: 'stdin'),
        ),
      ).thenAnswer((_) async {});

      runner = CommandRunner<int>('patrol', 'Test runner')
        ..argParser.addOption('flutter-command', defaultsTo: 'flutter')
        ..addCommand(
          ServeCommand(
            deviceFinder: deviceFinder,
            testFinderFactory: testFinderFactory,
            testBundler: testBundler,
            dartDefinesReader: dartDefinesReader,
            compatibilityChecker: compatibilityChecker,
            pubspecReader: pubspecReader,
            webTestBackend: webTestBackend,
            flutterTool: flutterTool,
            analytics: analytics,
            logger: logger,
            stdin: stdin.stream,
          ),
        );
    });

    tearDown(() async {
      await stdin.close();
    });

    test('serves web app with default web server options', () async {
      final result = await runner.run(['serve']);

      expect(result, equals(0));
      verify(
        () =>
            testBundler.createTestBundle(any(), any(), any(), any(), web: true),
      ).called(1);
      final captured = verify(
        () => webTestBackend.serve(
          flutterTool,
          captureAny(),
          stdin: any(named: 'stdin'),
        ),
      ).captured;
      final opts = captured.single as WebAppOptions;

      expect(opts.webPort, equals(constants.defaultWebServerPort));
      expect(opts.serverTimeout, isNull);
      expect(opts.flutter.buildMode, equals(BuildMode.debug));
    });

    test('passes custom web server options to backend', () async {
      final result = await runner.run([
        'serve',
        '--web-port',
        '9000',
        '--web-server-timeout',
        '30',
      ]);

      expect(result, equals(0));
      final captured = verify(
        () => webTestBackend.serve(
          flutterTool,
          captureAny(),
          stdin: any(named: 'stdin'),
        ),
      ).captured;
      final opts = captured.single as WebAppOptions;

      expect(opts.webPort, equals(9000));
      expect(opts.serverTimeout, equals(30));
    });

    test('throws usage error for invalid web port', () async {
      await expectLater(
        runner.run(['serve', '--web-port', 'nope']),
        throwsA(
          isA<UsageException>().having(
            (err) => err.message,
            'message',
            contains('Invalid value for --web-port'),
          ),
        ),
      );
      verifyNever(
        () => webTestBackend.serve(
          flutterTool,
          any(),
          stdin: any(named: 'stdin'),
        ),
      );
    });

    test('throws usage error for invalid web server timeout', () async {
      await expectLater(
        runner.run(['serve', '--web-server-timeout', 'slow']),
        throwsA(
          isA<UsageException>().having(
            (err) => err.message,
            'message',
            contains('Invalid value for --web-server-timeout'),
          ),
        ),
      );
      verifyNever(
        () => webTestBackend.serve(
          flutterTool,
          any(),
          stdin: any(named: 'stdin'),
        ),
      );
    });

    test('throws clear error when no web devices are available', () async {
      when(
        () => deviceFinder.find(
          any(),
          flutterCommand: any(named: 'flutterCommand'),
        ),
      ).thenAnswer((_) async => []);

      await expectLater(
        runner.run(['serve']),
        throwsA(
          isA<ToolExit>().having(
            (err) => err.message,
            'message',
            'No web devices available for patrol serve.',
          ),
        ),
      );
    });

    test('throws clear error when selected device is not web', () async {
      when(
        () => deviceFinder.find(
          any(),
          flutterCommand: any(named: 'flutterCommand'),
        ),
      ).thenAnswer((_) async => [androidDevice]);

      await expectLater(
        runner.run(['serve']),
        throwsA(
          isA<ToolExit>().having(
            (err) => err.message,
            'message',
            'patrol serve is only supported for web devices.',
          ),
        ),
      );
    });
  });
}
