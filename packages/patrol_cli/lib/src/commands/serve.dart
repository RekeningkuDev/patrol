import 'dart:async';

import 'package:args/command_runner.dart';
import 'package:patrol_cli/src/analytics/analytics.dart';
import 'package:patrol_cli/src/base/constants.dart' as constants;
import 'package:patrol_cli/src/base/exceptions.dart';
import 'package:patrol_cli/src/base/extensions/core.dart';
import 'package:patrol_cli/src/base/logger.dart';
import 'package:patrol_cli/src/commands/dart_define_utils.dart';
import 'package:patrol_cli/src/compatibility_checker/compatibility_checker.dart';
import 'package:patrol_cli/src/crossplatform/app_options.dart';
import 'package:patrol_cli/src/crossplatform/flutter_tool.dart';
import 'package:patrol_cli/src/dart_defines_reader.dart';
import 'package:patrol_cli/src/devices.dart';
import 'package:patrol_cli/src/pubspec_reader.dart';
import 'package:patrol_cli/src/runner/patrol_command.dart';
import 'package:patrol_cli/src/test_bundler.dart';
import 'package:patrol_cli/src/test_finder.dart';
import 'package:patrol_cli/src/web/web_test_backend.dart';

class ServeCommand extends PatrolCommand {
  ServeCommand({
    required DeviceFinder deviceFinder,
    required TestFinderFactory testFinderFactory,
    required TestBundler testBundler,
    required DartDefinesReader dartDefinesReader,
    required CompatibilityChecker compatibilityChecker,
    required PubspecReader pubspecReader,
    required WebTestBackend webTestBackend,
    required FlutterTool flutterTool,
    required Analytics analytics,
    required Logger logger,
    required Stream<List<int>> stdin,
  }) : _deviceFinder = deviceFinder,
       _testFinderFactory = testFinderFactory,
       _testBundler = testBundler,
       _dartDefinesReader = dartDefinesReader,
       _compatibilityChecker = compatibilityChecker,
       _pubspecReader = pubspecReader,
       _webTestBackend = webTestBackend,
       _flutterTool = flutterTool,
       _analytics = analytics,
       _logger = logger,
       _stdin = stdin {
    usesTargetOption();
    usesDeviceOption();
    usesBuildModeOption();
    usesDartDefineOption();
    usesDartDefineFromFileOption();
    usesLabelOption();
    usesTagsOption();
    usesExcludeTagsOption();
    usesCheckCompatibilityOption();
    usesBuildNameOption();
    usesBuildNumberOption();
    usesAppNameOption();
    usesWebServerOptions();
  }

  final DeviceFinder _deviceFinder;
  final TestFinderFactory _testFinderFactory;
  final TestBundler _testBundler;
  final DartDefinesReader _dartDefinesReader;
  final CompatibilityChecker _compatibilityChecker;
  final PubspecReader _pubspecReader;
  final WebTestBackend _webTestBackend;
  final FlutterTool _flutterTool;
  final Analytics _analytics;
  final Logger _logger;
  final Stream<List<int>> _stdin;

  @override
  String get name => 'serve';

  @override
  String get description =>
      'Start a reusable Flutter web server for Patrol tests.';

  @override
  Future<int> run() async {
    unawaited(
      _analytics.sendCommand(FlutterVersion.fromCLI(flutterCommand), name),
    );

    final config = _pubspecReader.read();
    final testDirectory = config.testDirectory;
    final testFileSuffix = config.testFileSuffix;
    final testFinder = _testFinderFactory.create(testDirectory);

    final target = stringsArg('target');
    final targets = target.isNotEmpty
        ? testFinder.findTests(target, testFileSuffix)
        : testFinder.findAllTests(
            excludes: stringsArg('exclude').toSet(),
            testFileSuffix: testFileSuffix,
          );

    _logger.detail('Received ${targets.length} test target(s)');
    for (final t in targets) {
      _logger.detail('Received test target: $t');
    }

    final devices = await _deviceFinder.find(
      stringsArg('device'),
      flutterCommand: flutterCommand,
    );
    _logger.detail('Received ${devices.length} device(s) to serve on');
    for (final device in devices) {
      _logger.detail('Received device: ${device.name} (${device.id})');
    }

    if (devices.isEmpty) {
      throwToolExit('No web devices available for patrol serve.');
    } else if (devices.length > 1) {
      throwToolExit('Only one web device can be used with patrol serve.');
    }

    final device = devices.single;
    if (device.targetPlatform != TargetPlatform.web) {
      throwToolExit('patrol serve is only supported for web devices.');
    }

    final tags = stringArg('tags');
    final excludeTags = stringArg('exclude-tags');
    if (tags != null) {
      _logger.detail('Received tag(s): $tags');
    }
    if (excludeTags != null) {
      _logger.detail('Received exclude tag(s): $excludeTags');
    }

    final entrypoint = _testBundler.getBundledTestFile(
      testDirectory,
      web: true,
    );
    if (boolArg('generate-bundle')) {
      _testBundler.createTestBundle(
        testDirectory,
        targets,
        tags,
        excludeTags,
        web: true,
      );
    }

    if (boolArg('check-compatibility')) {
      await _compatibilityChecker.checkVersionsCompatibility(
        flutterCommand: flutterCommand,
        targetPlatform: TargetPlatform.web,
      );
    }

    final packageName = config.android.packageName;
    final bundleId = config.ios.bundleId;
    final macosBundleId = config.macos.bundleId;
    final appName = stringArg('app-name');
    final androidAppName = appName ?? config.android.appName;
    final iosAppName = appName ?? config.ios.appName;
    final macosAppName = appName ?? config.macos.appName;
    final displayLabel = boolArg('label');

    final customDartDefines = {
      ..._dartDefinesReader.fromFile(),
      ..._dartDefinesReader.fromCli(args: stringsArg('dart-define')),
    };
    final internalDartDefines = {
      'PATROL_APP_PACKAGE_NAME': packageName,
      'PATROL_APP_BUNDLE_ID': bundleId,
      'PATROL_MACOS_APP_BUNDLE_ID': macosBundleId,
      'PATROL_ANDROID_APP_NAME': androidAppName,
      'PATROL_IOS_APP_NAME': iosAppName,
      'PATROL_MACOS_APP_NAME': macosAppName,
      'INTEGRATION_TEST_SHOULD_REPORT_RESULTS_TO_NATIVE': 'false',
      'PATROL_TEST_LABEL_ENABLED': displayLabel.toString(),
      'PATROL_TEST_DIRECTORY': config.testDirectory,
      'COVERAGE_ENABLED': false.toString(),
    }.withNullsRemoved();

    final dartDefines = {...customDartDefines, ...internalDartDefines};
    _logger.detail(
      'Received ${dartDefines.length} --dart-define(s) '
      '(${customDartDefines.length} custom, ${internalDartDefines.length} internal)',
    );
    for (final dartDefine in customDartDefines.entries) {
      _logger.detail('Received custom --dart-define: ${dartDefine.key}');
    }
    for (final dartDefine in internalDartDefines.entries) {
      _logger.detail(
        'Received internal --dart-define: ${dartDefine.key}=${dartDefine.value}',
      );
    }

    final dartDefineFromFilePaths = stringsArg('dart-define-from-file');
    final mergedDartDefines = mergeDartDefines(
      dartDefineFromFilePaths,
      dartDefines,
      _dartDefinesReader,
    );

    final flutterOpts = FlutterAppOptions(
      command: flutterCommand,
      target: entrypoint.path,
      flavor: null,
      buildMode: buildMode,
      dartDefines: mergedDartDefines,
      dartDefineFromFilePaths: dartDefineFromFilePaths,
      buildName: stringArg('build-name'),
      buildNumber: stringArg('build-number'),
      noTreeShakeIcons: boolArg('no-tree-shake-icons'),
    );

    final webOpts = WebAppOptions(
      flutter: flutterOpts,
      webPort: _intArgOrThrow('web-port') ?? constants.defaultWebServerPort,
      serverTimeout: _intArgOrThrow('web-server-timeout'),
    );

    await _webTestBackend.serve(_flutterTool, webOpts, stdin: _stdin);

    return 0;
  }

  int? _intArgOrThrow(String name) {
    final value = stringArg(name);
    if (value == null) {
      return null;
    }

    final parsed = int.tryParse(value);
    if (parsed == null) {
      throw UsageException(
        'Invalid value for --$name: "$value". Expected an integer.',
        usage,
      );
    }

    return parsed;
  }
}
