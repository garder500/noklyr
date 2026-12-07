import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/workspace/views/workspace_files_view.dart';

/// VFS en mémoire : aucune I/O disque, donc sûr sous fake async.
class _MemoryVfs extends NoklyrVfs {
  _MemoryVfs({required super.accessLock, required this.entries})
      : super(workspace: WorkspaceStore(rootDir: Directory('/nonexistent')));

  final List<VfsEntry> entries;
  final Map<String, String> files = {};
  final List<String> writes = [];

  @override
  Future<List<VfsEntry>> list(
    String rawPath, {
    int depth = 1,
    bool includeHidden = false,
  }) async =>
      rawPath == '/' ? entries : const <VfsEntry>[];

  @override
  Future<VfsReadResult> read(
    String rawPath, {
    int? startLine,
    int? endLine,
    int maxChars = 32000,
  }) async {
    final content = files[rawPath] ?? '';
    return VfsReadResult(
      path: rawPath,
      content: content,
      totalLines: content.split('\n').length,
    );
  }

  @override
  Future<VfsEntry> write(String rawPath, String content) async {
    writes.add(rawPath);
    files[rawPath] = content;
    return VfsEntry(
      path: rawPath,
      name: rawPath.split('/').last,
      isDir: false,
    );
  }
}

VfsAccessLock _planLock() =>
    VfsAccessLock.readOnlyExcept(
      allowedWritePaths: const [],
      allowedWritePrefixes: const ['/plans/'],
    );

Widget _wrap(Widget child) =>
    MaterialApp(theme: NoklyrTheme.dark(), home: child);

void main() {
  test('le verrou Plan Mode autorise /plans/*.md et refuse le reste', () async {
    final dir = await Directory.systemTemp.createTemp('noklyr_editor_policy');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final vfs = NoklyrVfs(workspace: WorkspaceStore(rootDir: dir));
    await vfs.write('/notes.md', '# Notes\ncontenu');

    vfs.setAccessLock(_planLock());

    expect(await workspaceFileIsReadOnly(vfs, '/notes.md'), isTrue);
    expect(await workspaceFileIsReadOnly(vfs, '/plans/x.md'), isFalse);
    await expectLater(
      vfs.write('/notes.md', 'modifié'),
      throwsA(
        isA<VfsException>().having(
          (e) => e.code,
          'code',
          VfsErrorCode.policyBlocked,
        ),
      ),
    );

    await vfs.write('/plans/x.md', '# Plan\ncontenu\n');
    expect((await vfs.read('/plans/x.md')).content, '# Plan\ncontenu');
  });

  testWidgets('l’éditeur est en lecture seule hors /plans en Plan Mode', (
    tester,
  ) async {
    final vfs = _MemoryVfs(
      accessLock: _planLock(),
      entries: const [
        VfsEntry(path: '/notes.md', name: 'notes.md', isDir: false),
        VfsEntry(path: '/plans', name: 'plans', isDir: true),
      ],
    );
    vfs.files['/notes.md'] = '# Notes\ncontenu';

    await tester.pumpWidget(_wrap(WorkspaceFilesView(vfs: vfs)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('notes.md'));
    await tester.pumpAndSettle();

    expect(find.text('Lecture seule'), findsOneWidget);
    final save = tester.widget<FilledButton>(
      find.byKey(const ValueKey('code-editor-save')),
    );
    expect(save.onPressed, isNull);
    expect(find.text('Normalisé'), findsNothing);
  });

  testWidgets('enregistrer /plans/x.md écrit un texte normalisé', (
    tester,
  ) async {
    final vfs = _MemoryVfs(accessLock: _planLock(), entries: const []);
    vfs.files['/plans/x.md'] = '# Plan\ncontenu';

    await tester.pumpWidget(
      _wrap(
        WorkspaceFilePreviewView(
          vfs: vfs,
          entry: const VfsEntry(path: '/plans/x.md', name: 'x.md', isDir: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Lecture seule'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('code-editor-field')),
      '# Plan modifié  \r\n\r\nligne\r\n\r\n',
    );
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(vfs.writes, contains('/plans/x.md'));
    expect(vfs.files['/plans/x.md'], '# Plan modifié\n\nligne\n');
    expect(find.text('Normalisé'), findsOneWidget);
  });
}
