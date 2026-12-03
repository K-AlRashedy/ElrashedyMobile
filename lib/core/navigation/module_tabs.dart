import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';

/// Keeps the screen's tab IDs stable after the ERP filters its destinations.
class ModuleTabs {
  ModuleTabs(
    BuildContext context,
    TickerProvider vsync,
    int initialId,
    List<List<String>> destinations,
  ) {
    final auth = context.read<AuthProvider>();
    final permitted = [
      for (var id = 0; id < destinations.length; id++)
        if (auth.allowsAny(destinations[id])) id,
    ];
    ids = permitted.isEmpty ? [initialId] : permitted;
    final index = ids.indexOf(initialId);
    _controller = TabController(
      length: ids.length,
      vsync: vsync,
      initialIndex: index < 0 ? 0 : index,
    );
  }

  late final List<int> ids;
  late final TabController _controller;

  int get index => ids[_controller.index];
  bool get indexIsChanging => _controller.indexIsChanging;

  void addListener(VoidCallback listener) => _controller.addListener(listener);

  PreferredSizeWidget? bar(List<Widget> tabs) {
    if (ids.length <= 1) return null;
    return TabBar(
      controller: _controller,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      tabs: [for (final id in ids) tabs[id]],
    );
  }

  Widget view(List<Widget> tabs) {
    if (ids.length == 1) return tabs[ids.first];
    return TabBarView(
      controller: _controller,
      children: [for (final id in ids) tabs[id]],
    );
  }

  void dispose() => _controller.dispose();
}
