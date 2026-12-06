import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Persists Plan Mode `ask_user` questions so a question survives a restart and
/// can be answered from the timeline instead of blocking the agent loop.
class PlanQuestionRepository {
  PlanQuestionRepository({required NoklyrDatabase database, Uuid? uuid})
    : _db = database,
      _uuid = uuid ?? const Uuid();

  final NoklyrDatabase _db;
  final Uuid _uuid;

  /// Stores a new pending question and returns it (id generated here).
  Future<PlanQuestion> createPending({
    required String conversationId,
    required String prompt,
    PlanQuestionKind kind = PlanQuestionKind.freeText,
    List<String> options = const [],
    bool allowOther = true,
  }) async {
    final row = PlanQuestionsTableData(
      id: _uuid.v4(),
      conversationId: conversationId,
      prompt: prompt.trim(),
      kind: kind.name,
      optionsJson: jsonEncode(_clean(options)),
      allowOther: allowOther,
      answerOptionsJson: '[]',
      status: PlanQuestionStatus.pending.name,
      createdAt: DateTime.now(),
    );
    await _db.into(_db.planQuestionsTable).insert(row);
    return _map(row);
  }

  /// Records the user's answer and marks the question answered.
  Future<PlanQuestion> answer(
    String id, {
    List<String> options = const [],
    String? text,
  }) async {
    final existing = await getById(id);
    if (existing == null) {
      throw StateError('Question de plan introuvable : $id');
    }
    final trimmed = text?.trim() ?? '';
    final answered = PlanQuestion(
      id: existing.id,
      conversationId: existing.conversationId,
      prompt: existing.prompt,
      kind: existing.kind,
      options: existing.options,
      allowOther: existing.allowOther,
      answerOptions: _clean(options),
      answerText: trimmed.isEmpty ? null : trimmed,
      status: PlanQuestionStatus.answered,
      createdAt: existing.createdAt,
      answeredAt: DateTime.now(),
    );
    await _db.update(_db.planQuestionsTable).replace(_toRow(answered));
    return answered;
  }

  /// Hides a question the user does not want to answer.
  Future<PlanQuestion> dismiss(String id) async {
    final existing = await getById(id);
    if (existing == null) {
      throw StateError('Question de plan introuvable : $id');
    }
    final dismissed = existing.copyWith(
      status: PlanQuestionStatus.dismissed,
      answeredAt: DateTime.now(),
    );
    await _db.update(_db.planQuestionsTable).replace(_toRow(dismissed));
    return dismissed;
  }

  /// Every question of a thread, oldest first (transcript order).
  Future<List<PlanQuestion>> listForConversation(String conversationId) async {
    final rows =
        await (_db.select(_db.planQuestionsTable)
              ..where((t) => t.conversationId.equals(conversationId))
              ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
            .get();
    return [for (final r in rows) _map(r)];
  }

  /// Most recent question still waiting for an answer, or `null`.
  Future<PlanQuestion?> pendingForConversation(String conversationId) async {
    // `created_at` is stored as unix seconds, so two questions asked within the
    // same second would tie: `rowid` gives the deterministic "most recent one".
    final row = await _db
        .customSelect(
          'SELECT * FROM plan_questions_table '
          'WHERE conversation_id = ? AND status = ? '
          'ORDER BY created_at DESC, rowid DESC LIMIT 1',
          variables: [
            Variable.withString(conversationId),
            Variable.withString(PlanQuestionStatus.pending.name),
          ],
          readsFrom: {_db.planQuestionsTable},
        )
        .getSingleOrNull();
    if (row == null) return null;
    return _map(_db.planQuestionsTable.map(row.data));
  }

  Future<PlanQuestion?> getById(String id) async {
    final row = await (_db.select(
      _db.planQuestionsTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : _map(row);
  }

  static PlanQuestionsTableData _toRow(PlanQuestion q) => PlanQuestionsTableData(
    id: q.id,
    conversationId: q.conversationId,
    prompt: q.prompt,
    kind: q.kind.name,
    optionsJson: jsonEncode(q.options),
    allowOther: q.allowOther,
    answerOptionsJson: jsonEncode(q.answerOptions),
    answerText: q.answerText,
    status: q.status.name,
    createdAt: q.createdAt,
    answeredAt: q.answeredAt,
  );

  static PlanQuestion _map(PlanQuestionsTableData row) => PlanQuestion(
    id: row.id,
    conversationId: row.conversationId,
    prompt: row.prompt,
    kind: PlanQuestionKind.fromName(row.kind),
    options: _decodeList(row.optionsJson),
    allowOther: row.allowOther,
    answerOptions: _decodeList(row.answerOptionsJson),
    answerText: row.answerText,
    status: PlanQuestionStatus.fromName(row.status),
    createdAt: row.createdAt,
    answeredAt: row.answeredAt,
  );

  static List<String> _decodeList(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return [for (final v in decoded) if (v is String) v];
      }
    } catch (_) {}
    return const [];
  }

  static List<String> _clean(Iterable<String> raw) {
    final out = <String>[];
    for (final value in raw) {
      final trimmed = value.trim();
      if (trimmed.isEmpty || out.contains(trimmed)) continue;
      out.add(trimmed);
    }
    return out;
  }
}
