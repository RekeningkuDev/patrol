import 'package:args/command_runner.dart';
import 'package:file/memory.dart';
import 'package:mocktail/mocktail.dart';
import 'package:patrol_cli/src/commands/test.dart';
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

  setUpAll(() {
    registerFallbackValue(webDevice);
    registerFallbackValue(const FlutterCommand('flutter'));
    registerFallbackValue(TargetPlatform.web);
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

  group('TestCommand', () {
    late MockDeviceFinder deviceFinder;
    late MockTestFinderFactory testFinderFactory;
    late MockTestFinder testFinder;
    late MockTestBundler testBundler;
    late MockDartDefinesReader dartDefinesReader;
    late MockCompatibilityChecker compatibilityChecker;
    late MockPubspecReader pubspecReader;
    late MockAndroidTestBackend androidTestBackend;
    late MockIOSTestBackend iosTestBackend;
    late MockMacOSTestBackend macosTestBackend;
    late MockWebTestBackend webTestBackend;
    late MockCoverageTool coverageTool;
    late MockAnalytics analytics;
    late MockLogger logger;
    late CommandRunner<int> runner;

    setUp(() {
      deviceFinder = MockDeviceFinder();
      testFinderFactory = MockTestFinderFactory();
      testFinder = MockTestFinder();
      testBundler = MockTestBundler();
      dartDefinesReader = MockDartDefinesReader();
      compatibilityChecker = MockCompatibilityChecker();
      pubspecReader = MockPubspecReader();
      androidTestBackend = MockAndroidTestBackend();
      iosTestBackend = MockIOSTestBackend();
      macosTestBackend = MockMacOSTestBackend();
      webTestBackend = MockWebTestBackend();
      coverageTool = MockCoverageTool();
      analytics = MockAnalytics();
      logger = MockLogger();

      when(() => logger.detail(any())).thenReturn(null);
      when(() => logger.err(any())).thenReturn(null);
      when(() => logger.info(any())).thenReturn(null);
      when(() => logger.warn(any())).thenReturn(null);

      when(
        () => pubspecReader.read(),
      ).thenReturn(PatrolPubspecConfig.empty(flutterPackageName: 'test_app'));
      when(() => testFinderFactory.create(any())).thenReturn(testFinder);
      when(
        () => testFinder.findTests(any(), any()),
      ).thenReturn(['patrol_test/web/app_test.dart']);
      when(
        () => testBundler.getBundledTestFile(any(), web: any(named: 'web')),
      ).thenReturn(MemoryFileSystem().file('patrol_test/test_bundle.dart'));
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
        () => webTestBackend.executeWithServer(
          any(),
          any(),
          showFlutterLogs: any(named: 'showFlutterLogs'),
          hideTestSteps: any(named: 'hideTestSteps'),
          clearTestSteps: any(named: 'clearTestSteps'),
        ),
      ).thenAnswer((_) async {});

      runner = CommandRunner<int>('patrol', 'Test runner')
        ..argParser.addOption('flutter-command', defaultsTo: 'flutter')
        ..addCommand(
          TestCommand(
            deviceFinder: deviceFinder,
            testFinderFactory: testFinderFactory,
            testBundler: testBundler,
            dartDefinesReader: dartDefinesReader,
            compatibilityChecker: compatibilityChecker,
            pubspecReader: pubspecReader,
            androidTestBackend: androidTestBackend,
            iosTestBackend: iosTestBackend,
            macOSTestBackend: macosTestBackend,
            webTestBackend: webTestBackend,
            coverageTool: coverageTool,
            analytics: analytics,
            logger: logger,
          ),
        );
    });

    test('reuses web server without regenerating the test bundle', () async {
      final result = await runner.run([
        'test',
        '--target',
        'patrol_test/web/app_test.dart',
        '-d',
        'chrome',
        '--reuse-server',
        'http://localhost:9999',
      ]);

      expect(result, equals(0));
      verifyNever(
        () => testBundler.createTestBundle(
          any(),
          any(),
          any(),
          any(),
          web: any(named: 'web'),
        ),
      );
      verify(
        () => webTestBackend.executeWithServer(
          'http://localhost:9999',
          any(),
          clearTestSteps: true,
        ),
      ).called(1);
      verify(
        () => logger.warn(
          any(that: contains('do not change the already-running bundle')),
        ),
      ).called(1);
      verifyNever(
        () => webTestBackend.execute(
          any(),
          any(),
          showFlutterLogs: any(named: 'showFlutterLogs'),
          hideTestSteps: any(named: 'hideTestSteps'),
          clearTestSteps: any(named: 'clearTestSteps'),
        ),
      );
    });
  });
}
