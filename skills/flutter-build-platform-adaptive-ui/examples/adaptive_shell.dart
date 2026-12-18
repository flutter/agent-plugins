// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

/// One top-level destination, defined once and shared by every layout.
class Destination {
  const Destination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.builder,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// Builds the first page of this destination's own navigation stack.
  final WidgetBuilder builder;
}

/// Navigation that adapts to window width and platform.
///
/// Only the navigation chrome changes. The tab navigators are built once, so
/// each tab keeps its pages when the user switches tabs or resizes the window.
class AdaptiveShell extends StatefulWidget {
  const AdaptiveShell({super.key, required this.destinations});

  final List<Destination> destinations;

  @override
  State<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends State<AdaptiveShell> {
  var _index = 0;
  final _bodyKey = GlobalKey();
  late final _navigatorKeys = [
    for (final _ in widget.destinations) GlobalKey<NavigatorState>(),
  ];

  void _select(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    final isApple = switch (Theme.of(context).platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => true,
      _ => false,
    };

    // The global key lets Flutter move this subtree between layouts instead
    // of rebuilding it, which would reset every tab's navigator.
    final body = KeyedSubtree(
      key: _bodyKey,
      child: IndexedStack(
        index: _index,
        children: [
          for (final (i, destination) in widget.destinations.indexed)
            Navigator(
              key: _navigatorKeys[i],
              onGenerateRoute: (settings) => isApple
                  ? CupertinoPageRoute<void>(
                      settings: settings,
                      builder: destination.builder,
                    )
                  : MaterialPageRoute<void>(
                      settings: settings,
                      builder: destination.builder,
                    ),
            ),
        ],
      ),
    );

    if (isApple) {
      return CupertinoPageScaffold(
        child: isWide
            ? Row(
                children: [
                  _CupertinoSidebar(
                    destinations: widget.destinations,
                    selectedIndex: _index,
                    onSelected: _select,
                  ),
                  Expanded(child: body),
                ],
              )
            : Column(
                children: [
                  Expanded(child: body),
                  CupertinoTabBar(
                    currentIndex: _index,
                    onTap: _select,
                    items: [
                      for (final destination in widget.destinations)
                        BottomNavigationBarItem(
                          icon: Icon(destination.icon),
                          activeIcon: Icon(destination.selectedIcon),
                          label: destination.label,
                        ),
                    ],
                  ),
                ],
              ),
      );
    }

    return Scaffold(
      body: isWide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: _select,
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (final destination in widget.destinations)
                      NavigationRailDestination(
                        icon: Icon(destination.icon),
                        selectedIcon: Icon(destination.selectedIcon),
                        label: Text(destination.label),
                      ),
                  ],
                ),
                Expanded(child: body),
              ],
            )
          : body,
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: _select,
              destinations: [
                for (final destination in widget.destinations)
                  NavigationDestination(
                    icon: Icon(destination.icon),
                    selectedIcon: Icon(destination.selectedIcon),
                    label: destination.label,
                  ),
              ],
            ),
    );
  }
}

/// An iPadOS-style sidebar. Flutter has no sidebar widget, so this is built
/// from Cupertino list tiles.
class _CupertinoSidebar extends StatelessWidget {
  const _CupertinoSidebar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<Destination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final selectedColor = CupertinoColors.systemFill.resolveFrom(context);
    return SizedBox(
      width: 280,
      child: ColoredBox(
        color: CupertinoColors.systemGroupedBackground.resolveFrom(context),
        child: SafeArea(
          right: false,
          child: ListView(
            children: [
              for (final (i, destination) in destinations.indexed)
                CupertinoListTile(
                  backgroundColor: i == selectedIndex ? selectedColor : null,
                  leading: Icon(
                    i == selectedIndex
                        ? destination.selectedIcon
                        : destination.icon,
                  ),
                  title: Text(destination.label),
                  onTap: () => onSelected(i),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
