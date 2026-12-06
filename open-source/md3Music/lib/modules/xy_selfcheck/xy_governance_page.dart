import 'package:flutter/material.dart';

import 'xy_governance_view.dart';

/// [XY] 音源治理页（路由 `/xy_governance` 入口）
///
/// 实际内容全部来自 [XyGovernanceView]，本类只保留路由兼容。
class XyGovernancePage extends StatelessWidget {
  const XyGovernancePage({super.key});

  @override
  Widget build(BuildContext context) => const XyGovernanceView();
}
