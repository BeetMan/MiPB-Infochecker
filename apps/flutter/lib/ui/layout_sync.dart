/// 宽屏断点与页签同步。
///
/// 宽屏多一个「支持型号」（index 3）。缩到 720dp 以下时该页不存在，回到概览；
/// 其他页保持当前选择。
library;

const double wideLayoutBreakpoint = 720;

bool isWideLayout(double width) => width >= wideLayoutBreakpoint;

int syncedPageIndex({required int index, required bool wide}) {
  if (index < 0) return 0;
  if (!wide && index >= 3) return 0;
  if (wide && index > 3) return 3;
  if (!wide && index > 2) return 0;
  return index;
}
