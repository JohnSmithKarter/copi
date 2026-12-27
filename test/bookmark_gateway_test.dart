import 'package:copi/core/logging/app_failure.dart';
import 'package:copi/core/logging/app_log.dart';
import 'package:copi/features/access/data/method_channel_bookmark_gateway.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talker/talker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Talker talker;
  late MethodChannelBookmarkGateway gateway;

  setUp(() {
    talker = Talker(settings: TalkerSettings(useConsoleLogs: false));
    const channel = MethodChannel(bookmarkChannelName);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          throw PlatformException(
            code: 'bookmark',
            message: "The file doesn't exist.",
          );
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    gateway = MethodChannelBookmarkGateway(log: AppLog(talker));
  });

  int errors() =>
      talker.history.where((entry) => entry.logLevel == LogLevel.error).length;

  test('a stale stored permission fails without an error in the log', () async {
    await expectLater(
      gateway.startAccess('stale', quiet: true),
      throwsA(
        isA<AppFailure>().having(
          (failure) => failure.code,
          'code',
          AppFailureCode.bookmark,
        ),
      ),
    );
    expect(errors(), 0);
  });

  test('a failure while a run opens its folders is still logged', () async {
    await expectLater(gateway.startAccess('stale'), throwsA(isA<AppFailure>()));
    expect(errors(), 1);
  });
}
