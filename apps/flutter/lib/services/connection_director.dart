/// 连接失败分类：只有已建立会话后的意外中断才会自动重连。
enum ConnectFailureKind {
  permissionDenied,
  identityMismatch,
  firstConnectFailed,
  recoverableLost,
}

/// 扫描到的候选设备。
class DeviceCandidate {
  const DeviceCandidate({required this.path, this.permission = true});

  final String path;
  final bool permission;
}

/// 一次成功握手后绑定的设备身份。
class BoundDevice {
  const BoundDevice({
    required this.path,
    required this.sn,
    required this.otherPaths,
  });

  /// 手选或实际打开的路径
  final String path;

  /// 握手得到的 SN
  final String sn;

  /// 绑定当时同时在场的其他候选路径，重连时不得接管这些设备
  final Set<String> otherPaths;
}

enum ReconnectAction { connect, waitForDevice, waitForUser }

class ReconnectDecision {
  const ReconnectDecision._(this.action, [this.path]);

  const ReconnectDecision.connect(String path) : this._(ReconnectAction.connect, path);

  const ReconnectDecision.waitForDevice() : this._(ReconnectAction.waitForDevice);

  const ReconnectDecision.waitForUser() : this._(ReconnectAction.waitForUser);

  final ReconnectAction action;
  final String? path;
}

class DeviceIdentityMismatch implements Exception {
  DeviceIdentityMismatch({required this.expectedSn, required this.actualSn});

  final String expectedSn;
  final String actualSn;

  @override
  String toString() => '设备身份不匹配：期望 SN $expectedSn，实际为 $actualSn';
}

class UsbPermissionDenied implements Exception {
  const UsbPermissionDenied([this.message = '未获得 USB 访问权限']);

  final String message;

  @override
  String toString() => message;
}

bool serialMatches(String expected, String actual) {
  final left = expected.trim();
  final right = actual.trim();
  if (left.isEmpty || right.isEmpty || left == '--' || right == '--') return false;
  return left == right;
}

ConnectFailureKind classifyConnectFailure(Object error, {required bool reconnect}) {
  if (error is UsbPermissionDenied) return ConnectFailureKind.permissionDenied;
  if (error is DeviceIdentityMismatch) return ConnectFailureKind.identityMismatch;
  final text = error.toString();
  if (text.contains('未获得 USB 访问权限') || text.contains('尚未授予 USB 权限')) {
    return ConnectFailureKind.permissionDenied;
  }
  if (text.contains('设备身份不匹配')) return ConnectFailureKind.identityMismatch;
  return reconnect ? ConnectFailureKind.recoverableLost : ConnectFailureKind.firstConnectFailed;
}

/// 重连目标：优先原路径；路径变化时排除绑定当时已在场的其他设备。
ReconnectDecision chooseReconnectTarget({
  required BoundDevice bound,
  required List<DeviceCandidate> candidates,
  Set<String> rejectedPaths = const <String>{},
}) {
  for (final candidate in candidates) {
    if (candidate.path == bound.path && !rejectedPaths.contains(candidate.path)) {
      return ReconnectDecision.connect(candidate.path);
    }
  }

  final unknown = <DeviceCandidate>[
    for (final candidate in candidates)
      if (candidate.path != bound.path &&
          !bound.otherPaths.contains(candidate.path) &&
          !rejectedPaths.contains(candidate.path))
        candidate,
  ];

  if (unknown.isEmpty) return const ReconnectDecision.waitForDevice();
  if (unknown.length == 1) return ReconnectDecision.connect(unknown.single.path);
  return const ReconnectDecision.waitForUser();
}

/// 记录手动连接、授权、身份绑定与自动重连开关。
class ConnectionDirector {
  bool userClosed = false;
  bool sessionEstablished = false;
  bool permissionDenied = false;
  bool awaitingUserSelection = false;
  bool reconnecting = false;
  BoundDevice? bound;
  final Set<String> rejectedPaths = <String>{};

  bool get shouldAutoReconnect =>
      sessionEstablished && !userClosed && !permissionDenied;

  /// 自动重连只给已识别目标一次授权机会；用户拒绝后不再弹窗。
  bool allowPermissionPrompt({required bool manual}) => manual || !permissionDenied;

  void beginManualConnect() {
    userClosed = false;
    permissionDenied = false;
    awaitingUserSelection = false;
    reconnecting = false;
    rejectedPaths.clear();
  }

  void beginReconnect() {
    reconnecting = true;
    awaitingUserSelection = false;
  }

  void onManualDisconnect() {
    userClosed = true;
    sessionEstablished = false;
    reconnecting = false;
    awaitingUserSelection = false;
  }

  void onSessionReady({
    required String path,
    required String sn,
    required Iterable<String> candidatePaths,
  }) {
    bound = BoundDevice(
      path: path,
      sn: sn,
      otherPaths: <String>{
        for (final item in candidatePaths)
          if (item.isNotEmpty && item != path) item,
      },
    );
    sessionEstablished = true;
    userClosed = false;
    permissionDenied = false;
    awaitingUserSelection = false;
    reconnecting = false;
    rejectedPaths.clear();
  }

  void onUnexpectedLoss() {
    reconnecting = false;
  }

  void onWaitForDevice() {
    awaitingUserSelection = false;
    reconnecting = false;
  }

  void onWaitForUser() {
    awaitingUserSelection = true;
    reconnecting = false;
  }

  void onFailure(ConnectFailureKind kind, {String? path}) {
    reconnecting = false;
    switch (kind) {
      case ConnectFailureKind.permissionDenied:
        permissionDenied = true;
      case ConnectFailureKind.identityMismatch:
        if (path != null && path.isNotEmpty) rejectedPaths.add(path);
        awaitingUserSelection = true;
      case ConnectFailureKind.firstConnectFailed:
        sessionEstablished = false;
      case ConnectFailureKind.recoverableLost:
        break;
    }
  }
}
