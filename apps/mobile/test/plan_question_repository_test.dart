import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/plan_question_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Plan Mode asks the user, and the answer must survive a restart: this is the
/// persistence layer behind `ask_user`, so it is tested without any UI.
void main() {
  late NoklyrDatabase db;
  late PlanQuestionRepository repo;

  setUp(() {
    db = NoklyrDatabase.memory();
    repo = PlanQuestionRepository(database: db);
  });

  tearDown(() => db.close());

  test('createPending stores a pending question with options and kind', () async {
    final q = await repo.createPending(
      conversationId: 'conv-1',
      prompt: 'Quelle branche ?',
      kind: PlanQuestionKind.singleChoice,
      options: const ['main', 'dev'],
    );

    expect(q.id, isNotEmpty);
    expect(q.status, PlanQuestionStatus.pending);
    expect(q.kind, PlanQuestionKind.singleChoice);
    expect(q.options, ['main', 'dev']);
    expect(q.isPending, isTrue);

    final back = await repo.getById(q.id);
    expect(back, isNotNull);
    expect(back!.prompt, 'Quelle branche ?');
    expect(back.options, ['main', 'dev']);
    expect(back.allowOther, isTrue);
  });

  test('answer records choices + free text and clears the pending state', () async {
    final q = await repo.createPending(
      conversationId: 'conv-1',
      prompt: 'Tes préférences ?',
      kind: PlanQuestionKind.multiChoice,
      options: const ['tests', 'docs'],
    );

    final answered = await repo.answer(
      q.id,
      options: const ['tests'],
      text: 'et un changelog',
    );

    expect(answered.status, PlanQuestionStatus.answered);
    expect(answered.answeredAt, isNotNull);
    expect(answered.answerSummary, contains('tests'));
    expect(answered.answerSummary, contains('et un changelog'));

    expect(await repo.pendingForConversation('conv-1'), isNull);
  });

  test('pendingForConversation returns the most recent pending question only', () async {
    await repo.createPending(
      conversationId: 'conv-1',
      prompt: 'Première question ?',
    );
    // Horodatages distincts : deux insertions dans la même milliseconde
    // rendraient « la plus récente » ambiguë par construction.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final latest = await repo.createPending(
      conversationId: 'conv-1',
      prompt: 'Deuxième question ?',
    );
    await repo.createPending(
      conversationId: 'conv-2',
      prompt: 'Autre fil ?',
    );

    final pending = await repo.pendingForConversation('conv-1');
    expect(pending?.id, latest.id);
    expect(pending?.prompt, 'Deuxième question ?');
    expect(await repo.listForConversation('conv-1'), hasLength(2));
  });

  test('dismiss marks the question dismissed without an answer', () async {
    final q = await repo.createPending(
      conversationId: 'conv-1',
      prompt: 'On continue ?',
    );
    await repo.dismiss(q.id);

    final back = await repo.getById(q.id);
    expect(back?.status, PlanQuestionStatus.dismissed);
    expect(await repo.pendingForConversation('conv-1'), isNull);
  });

  test('answer on an unknown id fails loudly instead of silently creating', () async {
    expect(
      () => repo.answer('missing', text: 'x'),
      throwsA(isA<StateError>()),
    );
  });
}
