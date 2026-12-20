import 'package:flutter_test/flutter_test.dart';
import 'package:mipb_infochecker/services/connection_director.dart';

void main() {
  const first = DeviceCandidate(path: '/dev/bus/usb/001/002');
  const second = DeviceCandidate(path: '/dev/bus/usb/001/003');
  const secondReplug = DeviceCandidate(path: '/dev/bus/usb/001/009');
  const firstReplug = DeviceCandidate(path: '/dev/bus/usb/001/008');

  BoundDevice boundSecond() => const BoundDevice(
        path: '/dev/bus/usb/001/003',
        sn: 'SN-SECOND',
        otherPaths: {'/dev/bus/usb/001/002'},
      );

  test('手动连接会取消关闭标记并允许再次自动恢复', () {
    final director = ConnectionDirector()
      ..onSessionReady(
        path: second.path,
        sn: 'SN-SECOND',
        candidatePaths: [first.path, second.path],
      )
      ..onManualDisconnect();

    expect(director.userClosed, isTrue);
    expect(director.shouldAutoReconnect, isFalse);

    director.beginManualConnect();
    expect(director.userClosed, isFalse);
    expect(director.permissionDenied, isFalse);

    director.onSessionReady(
      path: second.path,
      sn: 'SN-SECOND',
      candidatePaths: [first.path, second.path],
    );
    director.onUnexpectedLoss();
    expect(director.shouldAutoReconnect, isTrue);
  });

  test('首次连接失败与拒绝授权都不会自动重连', () {
    final director = ConnectionDirector()..beginManualConnect();
    director.onFailure(ConnectFailureKind.firstConnectFailed);
    expect(director.shouldAutoReconnect, isFalse);

    director.beginManualConnect();
    director.onFailure(ConnectFailureKind.permissionDenied);
    expect(director.permissionDenied, isTrue);
    expect(director.shouldAutoReconnect, isFalse);
    expect(director.allowPermissionPrompt(manual: false), isFalse);
    expect(director.allowPermissionPrompt(manual: true), isTrue);
  });

  test('选择第二台后拔出，第一台不能接管会话', () {
    final decision = chooseReconnectTarget(
      bound: boundSecond(),
      candidates: const [first],
    );
    expect(decision.action, ReconnectAction.waitForDevice);
    expect(decision.path, isNull);
  });

  test('原设备以新路径重新出现时可恢复，仍在场的第一台被排除', () {
    final decision = chooseReconnectTarget(
      bound: boundSecond(),
      candidates: const [first, secondReplug],
    );
    expect(decision.action, ReconnectAction.connect);
    expect(decision.path, secondReplug.path);
  });

  test('原路径仍在时优先原路径', () {
    final decision = chooseReconnectTarget(
      bound: boundSecond(),
      candidates: const [first, second],
    );
    expect(decision.action, ReconnectAction.connect);
    expect(decision.path, second.path);
  });

  test('两台都以新路径出现时身份不明确，等待用户选择', () {
    final decision = chooseReconnectTarget(
      bound: boundSecond(),
      candidates: const [firstReplug, secondReplug],
    );
    expect(decision.action, ReconnectAction.waitForUser);
  });

  test('身份不匹配的路径会被拒绝，避免反复打开另一台设备', () {
    final director = ConnectionDirector()
      ..onSessionReady(
        path: second.path,
        sn: 'SN-SECOND',
        candidatePaths: [first.path, second.path],
      );
    director.onFailure(ConnectFailureKind.identityMismatch, path: firstReplug.path);

    final decision = chooseReconnectTarget(
      bound: director.bound!,
      candidates: const [firstReplug],
      rejectedPaths: director.rejectedPaths,
    );
    expect(decision.action, ReconnectAction.waitForDevice);
    expect(serialMatches('SN-SECOND', 'SN-FIRST'), isFalse);
    expect(serialMatches('SN-SECOND', 'SN-SECOND'), isTrue);
  });

  test('意外中断后保持自动重连，主动关闭后停止', () {
    final director = ConnectionDirector()
      ..onSessionReady(
        path: second.path,
        sn: 'SN-SECOND',
        candidatePaths: [second.path],
      );
    director.onUnexpectedLoss();
    expect(director.shouldAutoReconnect, isTrue);

    director.onManualDisconnect();
    expect(director.shouldAutoReconnect, isFalse);
  });
}
