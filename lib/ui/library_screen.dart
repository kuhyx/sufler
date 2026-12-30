import 'dart:async';
import 'dart:typed_data';

import 'package:design_system/design_system.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sufler/model/script.dart';
import 'package:sufler/storage/backup_gate.dart';
import 'package:sufler/ui/feedback.dart';
import 'package:sufler/ui/import_panel.dart';
import 'package:sufler/ui/labels.dart';
import 'package:sufler/ui/library_grid.dart';
import 'package:sufler/ui/parse_refresh.dart';
import 'package:sufler/ui/script_screen.dart';
import 'package:sufler/ui/services.dart';

/// Imported scripts. On start it opens the last used script straight away
/// (back from it lands here); importing is the "+" action.
class LibraryScreen extends StatefulWidget {
  /// Creates the screen.
  const new({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  List<Script>? _scripts;
  bool _busy = false;
  bool _started = false;

  Services get _services => ServicesScope.of(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_start());
  }

  Future<void> _start() async {
    final id = await _services.library.startScriptId();
    await _reload();
    if (id != null && mounted) await _open(id);
  }

  Future<void> _reload() async {
    final list = await _services.library.scripts();
    if (mounted) setState(() => _scripts = list);
  }

  Future<void> _import(
    Future<({Script script, Uint8List? bytes})?> Function() load,
  ) async {
    setState(() => _busy = true);
    try {
      final got = await load();
      if (got == null) return;
      final note = await storeImport(_services, got.script, bytes: got.bytes);
      await _reload();
      if (!mounted) return;
      if (note != null) showDone(context, spoken: note);
      await _open(got.script.id);
    } on Object catch (e) {
      if (mounted) showFailure(context, 'Import nie powiódł się: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _importFile() => unawaited(
    _import(() async {
      final file = await _services.files.pick(['pdf', 'docx', 'odt', 'txt']);
      if (file == null) return null;
      final script = await _services.importDocument(
        fileName: file.name,
        bytes: file.bytes,
      );
      return (script: script, bytes: file.bytes);
    }),
  );

  void _importLink(String url) => unawaited(
    _import(() async {
      final script = await _services.importGoogleDoc(url);
      return (script: script, bytes: null);
    }),
  );

  Future<void> _openImport() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md + MediaQuery.viewInsetsOf(sheet).bottom,
      ),
      child: ImportPanel(
        busy: false,
        onFile: () {
          Navigator.of(sheet).pop();
          _importFile();
        },
        onLink: (url) {
          Navigator.of(sheet).pop();
          _importLink(url);
        },
      ),
    ),
  );

  /// Asks for storage access; what a reinstall lost comes back.
  Future<void> _enableBackup(BackupGate backup) async {
    final restored = await backup.enable();
    await _reload();
    if (restored > 0 && mounted) {
      showDone(context, spoken: 'Przywrócono: $restored');
    }
  }

  Future<void> _open(String id) async {
    await _services.library.rememberScript(id);
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => ScriptScreen(scriptId: id)));
    await _reload();
  }

  Future<void> _delete(Script s) async {
    final ok = await confirmDelete(context);
    if (!ok) return;
    await _services.library.deleteScript(s.id);
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final scripts = _scripts;
    final wide = MediaQuery.sizeOf(context).width >= wideLayout;
    return Scaffold(
      appBar: AppBar(
        actions: [
          if (_services.backup case final backup?)
            ValueListenableBuilder<bool>(
              valueListenable: backup.active,
              builder: (_, on, _) => on
                  ? const SizedBox.shrink()
                  : IconButton(
                      key: const Key('library-backup'),
                      icon: const Icon(
                        Icons.cloud_off_outlined,
                        semanticLabel: 'Włącz kopię zapasową',
                      ),
                      onPressed: () => unawaited(_enableBackup(backup)),
                    ),
            ),
          if (scripts != null && scripts.isNotEmpty)
            IconButton(
              key: const Key('library-import'),
              icon: const Icon(Icons.add, semanticLabel: 'Importuj'),
              onPressed: _busy ? null : _openImport,
            ),
          // kuhy's credit; the panel opens below, the bar is at the top.
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: KuhyCredit(size: 36, below: true),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: wide ? double.infinity : kProseMaxWidth,
          ),
          child: scripts != null && scripts.isNotEmpty
              ? _library(scripts)
              : _emptyOrLoading(scripts),
        ),
      ),
    );
  }

  Widget _library(List<Script> scripts) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_busy) const LinearProgressIndicator(),
      Expanded(
        child: LibraryGrid(
          scripts: scripts,
          onOpen: (id) => unawaited(_open(id)),
          onDelete: (s) => unawaited(_delete(s)),
        ),
      ),
    ],
  );

  /// Loading spinner or the import prompt; short enough to stay a list.
  Widget _emptyOrLoading(List<Script>? scripts) => ListView(
    padding: const EdgeInsets.all(AppSpacing.md),
    children: [
      if (_busy) const LinearProgressIndicator(),
      if (scripts == null)
        const Center(child: CircularProgressIndicator())
      else ...[
        Icon(
          key: const Key('library-empty'),
          Icons.theater_comedy_outlined,
          size: 64,
          color: Theme.of(context).colorScheme.outline,
          semanticLabel: 'Brak skryptów',
        ),
        ImportPanel(busy: _busy, onFile: _importFile, onLink: _importLink),
      ],
    ],
  );
}
