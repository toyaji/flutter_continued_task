import 'package:flutter/services.dart';
import 'package:flutter_continued_task/flutter_continued_task.dart';
import 'package:flutter_continued_task/src/method_channel_continued_task.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MethodChannelContinuedTask platform;
  late List<MethodCall> outgoingCalls;

  setUp(() {
    outgoingCalls = [];
    platform = MethodChannelContinuedTask();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platform.methodChannel, (call) async {
      outgoingCalls.add(call);
      if (call.method == 'start') return true;
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platform.methodChannel, null);
  });

  Future<void> emitNativeEvent(String method, Map<String, dynamic> args) async {
    final encoded =
        platform.methodChannel.codec.encodeMethodCall(MethodCall(method, args));
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      platform.methodChannel.name,
      encoded,
      (_) {},
    );
  }

  group('MethodChannelContinuedTask runId routing', () {
    test(
      'ignores stale assertionLost from previous run while keeping global handler contract',
      () async {
        final globalEvents = <String>[];
        final taskEvents = <String>[];

        platform.setEventHandlers(onEvent: globalEvents.add);
        platform.setTaskEventHandler('upload_task', taskEvents.add);

        const config = ContinuedTaskConfig(taskId: 'upload_task');
        expect(await platform.start(config), isTrue);
        final firstRunId =
            (outgoingCalls.last.arguments as Map)['runId'] as int;

        await platform.stop(taskId: 'upload_task');
        expect(await platform.start(config), isTrue);
        final secondRunId =
            (outgoingCalls.last.arguments as Map)['runId'] as int;
        expect(secondRunId, greaterThan(firstRunId));

        // Delayed assertionLost from run 1 arrives after run 2 started.
        await emitNativeEvent('assertionLost', {
          'taskId': 'upload_task',
          'runId': firstRunId,
        });

        // 0.1.x global listener still receives every native event.
        expect(globalEvents, ['assertionLost']);
        // Run 2's per-task handler ignores the stale run 1 event.
        expect(taskEvents, isEmpty);

        // Events for run 2 are delivered normally.
        await emitNativeEvent('assertionAcquired', {
          'taskId': 'upload_task',
          'runId': secondRunId,
        });
        expect(taskEvents, ['assertionAcquired']);
      },
    );

    test('delivers untagged events without runId for backward compatibility',
        () async {
      final taskEvents = <String>[];
      platform.setTaskEventHandler('upload_task', taskEvents.add);

      await platform.start(const ContinuedTaskConfig(taskId: 'upload_task'));
      await emitNativeEvent('stopRequested', {'taskId': 'upload_task'});

      expect(taskEvents, ['stopRequested']);
    });

    test('includes active runId on update() calls', () async {
      await platform.start(const ContinuedTaskConfig(taskId: 'upload_task'));
      final runId = (outgoingCalls.last.arguments as Map)['runId'] as int;

      await platform.update(
        taskId: 'upload_task',
        progress: 1,
        maxProgress: 5,
      );

      expect(outgoingCalls.last.method, 'update');
      expect((outgoingCalls.last.arguments as Map)['runId'], runId);
    });
  });
}
