import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sufler/audio/audio_pack.dart';
import 'package:sufler/model/script.dart';
import 'package:sufler/storage/prefs.dart';
import 'package:sufler/ui/icon_tip.dart';
import 'package:sufler/ui/labels.dart';
import 'package:sufler/ui/line_picker_screen.dart';
import 'package:sufler/ui/practice_tab.dart';
import 'package:sufler/ui/scenes_header.dart';
import 'package:sufler/ui/sections_tab.dart';
import 'package:sufler/ui/tools_tab.dart';

/// The script hub's tabs: "Sceny", "Piosenki", "Próba",
/// "Narzędzia". A bottom navigation bar on a phone, a side rail on a wide
/// desktop window.
class ScriptTabs extends StatefulWidget {
  /// Creates the tabs; every action is the screen's.
  const new({
    required this.script,
    required this.prefs,
    required this.settings,
    required this.pack,
    required this.canRender,
    required this.onRoles,
    required this.onStart,
    required this.onMissed,
    required this.onResume,
    required this.onRecord,
    required this.onPick,
    required this.onSpeed,
    required this.onSettings,
    required this.onPack,
    required this.onCorrect,
    required this.onTimings,
    this.onRefreshParse,
    super.key,
  });

  /// The script.
  final Script script;

  /// Per-script prefs.
  final RehearsalPrefs prefs;

  /// App-wide settings.
  final AppSettings settings;

  /// Loaded voice pack.
  final AudioPack? pack;

  /// Whether voices can be generated.
  final bool canRender;

  /// Open "Moje role".
  final VoidCallback onRoles;

  /// Rehearse a range.
  final RangeAction onStart;

  /// Rehearse only the lines I missed.
  final VoidCallback onMissed;

  /// Continue the last rehearsal.
  final ValueChanged<ResumePoint> onResume;

  /// Record my timings over a range.
  final RangeAction onRecord;

  /// Open the line picker.
  final ValueChanged<PickMode> onPick;

  /// New speed.
  final ValueChanged<double> onSpeed;

  /// New settings.
  final ValueChanged<AppSettings> onSettings;

  /// A pack was stored.
  final ValueChanged<AudioPack> onPack;

  /// Open corrections.
  final VoidCallback onCorrect;

  /// Open timings.
  final VoidCallback onTimings;

  /// Pick the document to refresh an old parse; null: nothing to refresh.
  final VoidCallback? onRefreshParse;

  @override
  State<ScriptTabs> createState() => _ScriptTabsState();
}

const List<({String name, IconData icon})> _tabs = [
  (name: 'Sceny', icon: Icons.theaters),
  (name: 'Piosenki', icon: Icons.music_note),
  (name: 'Próba', icon: Icons.tune),
  (name: 'Narzędzia', icon: Icons.build_outlined),
];

class _ScriptTabsState extends State<ScriptTabs> {
  int _tab = 0;

  Widget _page(int tab) {
    final w = widget;
    Widget list(Widget child) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kProseMaxWidth),
        child: child,
      ),
    );
    return list(switch (tab) {
      0 => SectionsTab(
        script: w.script,
        sections: w.script.scenes,
        icon: Icons.theaters,
        prefs: w.prefs,
        onStart: w.onStart,
        onRecord: w.onRecord,
        header: scenesHeader(w),
      ),
      1 => SectionsTab(
        script: w.script,
        sections: w.script.songs,
        icon: Icons.music_note,
        prefs: w.prefs,
        onStart: w.onStart,
        onRecord: w.onRecord,
        songs: true,
      ),
      2 => PracticeTab(tabs: w),
      _ => ToolsTab(tabs: w),
    });
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= wideLayout;
    final appBar = AppBar(
      title: Text(widget.script.title),
      actions: [
        IconTip(
          'Role',
          child: IconButton(
            onPressed: widget.onRoles,
            icon: const Icon(Icons.person_outline, semanticLabel: 'Moje role'),
          ),
        ),
      ],
    );
    void go(int i) => setState(() => _tab = i);
    final places = [
      for (final t in _tabs)
        NavigationDestination(icon: Icon(t.icon), label: t.name, tooltip: ''),
    ];
    if (!wide) {
      return Scaffold(
        appBar: appBar,
        body: _page(_tab),
        // The destination label is its spoken name only: never painted
        // (alwaysHide) and no long-press tooltip.
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: go,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
          destinations: places,
        ),
      );
    }
    return Scaffold(
      appBar: appBar,
      body: Column(
        children: [
          AppPlaces(
            selectedIndex: _tab,
            onDestinationSelected: go,
            destinations: places,
          ),
          Expanded(child: _page(_tab)),
        ],
      ),
    );
  }
}
