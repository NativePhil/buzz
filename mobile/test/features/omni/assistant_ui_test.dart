import 'dart:convert';

import 'package:buzz/features/omni/assistant_stream.dart';
import 'package:buzz/features/omni/mneme_citation.dart';
import 'package:buzz/features/omni/openui_program.dart';
import 'package:buzz/features/omni/openui_view.dart';
import 'package:buzz/features/omni/streaming_reply_bubble.dart';
import 'package:buzz/features/omni/tool_approval.dart';
import 'package:buzz/features/omni/tool_approval_card.dart';
import 'package:buzz/features/omni/tool_approval_provider.dart';
import 'package:buzz/features/profile/display_name_prompt.dart';
import 'package:buzz/shared/relay/relay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/widget_helpers.dart';

const _program = '''
root = Stack([summary, costs, steps, cite, chart])
summary = Card("Fuel budget", "The Q3 fuel budget is 2400 GBP.", @ToAssistant("Tell me more about fuel"))
costs = Table("Budget", ["item", "GBP"], [["fuel", 2400]])
steps = Steps("Next", ["Check the tank", "Book the supplier"])
cite = Citation([{label: "Fuel memory", memory: "mn_1"}])
chart = Chart("Spend", ["fuel"], [2400])
''';

const _digest =
    'sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

void main() {
  test('parses the phase-1 program and rejects a bad digest', () {
    final node = parseOpenUiProgram(_program);
    expect(node, isNotNull);
    expect(node!.name, 'Stack');
    expect(parseOpenUiProgram(_program, digest: 'sha256:${'ab' * 32}'), isNull);
    expect(parseOpenUiProgram('this is not a program'), isNull);
    expect(openUiDigest(_program), startsWith('sha256:'));
    expect(
      parseOpenUiProgram(_program, digest: openUiDigest(_program)),
      isNotNull,
    );
  });

  test('stream frames stay in order and hold a gap', () {
    expect(contiguousStreamText({0: 'Hel', 1: 'lo', 3: '!'}), 'Hello');
    expect(contiguousStreamText({1: 'later'}), isEmpty);
  });

  test('thinking shows until another person answers', () {
    final me = 'a' * 64;
    final own = _event(id: 'own', pubkey: me, createdAt: 100, content: 'hi');
    final waiting = reduceAssistantStream(
      frames: const {},
      messages: [own],
      myPubkey: me,
      channelHasBot: true,
      nowSeconds: 110,
    );
    expect(waiting.thinking, isTrue);
    final answered = reduceAssistantStream(
      frames: const {},
      messages: [
        own,
        _event(id: 'bot', pubkey: 'b' * 64, createdAt: 120, content: 'yo'),
      ],
      myPubkey: me,
      channelHasBot: true,
      nowSeconds: 130,
    );
    expect(answered.visible, isFalse);
  });

  test('prose streams and a partial program stays on thinking', () {
    final me = 'a' * 64;
    final own = _event(id: 'own', pubkey: me, createdAt: 100, content: 'hi');
    final prose = reduceAssistantStream(
      frames: {
        'own': {0: 'On', 1: ' it'},
      },
      messages: [own],
      myPubkey: me,
      channelHasBot: true,
      nowSeconds: 101,
    );
    expect(prose.text, 'On it');
    final partial = reduceAssistantStream(
      frames: {
        'own': {0: 'root = Stack([card])\ncard = Card("Hi", "The'},
      },
      messages: [own],
      myPubkey: me,
      channelHasBot: true,
      nowSeconds: 101,
    );
    expect(partial.thinking, isTrue);
    expect(partial.program, isNull);
  });

  test('mneme label needs cited ids and is hidden on your own messages', () {
    const trailer = 'Answer\n\n— recalled from Mneme: #12, mn_1';
    final cited = readMnemeCitation(trailer, ownMessage: false);
    expect(cited.showLabel, isTrue);
    expect(cited.ids, ['#12', 'mn_1']);
    expect(cited.body, 'Answer');
    expect(
      readMnemeCitation(
        'Answer\n\n— recalled from Mneme:',
        ownMessage: false,
      ).showLabel,
      isFalse,
    );
    expect(readMnemeCitation(trailer, ownMessage: true).showLabel, isFalse);
  });

  test('approval response echoes the digest the owner saw', () {
    final request = _request();
    final response = buildToolApprovalResponse(
      request: request,
      decision: 'deny',
    );
    expect(
      response.tags.any(
        (tag) => tag.length == 2 && tag[0] == 'decision' && tag[1] == 'deny',
      ),
      isTrue,
    );
    final body = jsonDecode(response.content) as Map<String, dynamic>;
    expect(body['request_id'], request.requestId);
    expect(body['argument_digest'], request.argumentDigest);
    expect(body['decision'], 'deny');
  });

  testWidgets('renders cards, tables, steps, citations, charts, and replies', (
    tester,
  ) async {
    String? sent;
    final node = parseOpenUiProgram(_program)!;
    await tester.pumpWidget(
      WidgetHelpers.testable(
        child: SingleChildScrollView(
          child: OpenUiView(
            root: node,
            onReply: (text) async {
              sent = text;
            },
          ),
        ),
      ),
    );

    expect(find.text('Fuel budget'), findsOneWidget);
    expect(find.text('fuel'), findsWidgets);
    expect(find.text('2400'), findsWidgets);
    expect(find.text('1. Check the tank'), findsOneWidget);
    expect(find.text('Fuel memory · mn_1'), findsOneWidget);
    expect(find.text('Spend'), findsOneWidget);

    await tester.tap(find.text('Tell me more about fuel'));
    await tester.pump();
    expect(sent, 'Tell me more about fuel');
  });

  testWidgets('a malformed program falls back to the message text', (
    tester,
  ) async {
    await tester.pumpWidget(
      WidgetHelpers.testable(
        child: StreamingReplyBubble(
          view: const AssistantStreamView(
            visible: true,
            thinking: false,
            text: 'Plain answer',
          ),
          onReply: (_) async {},
        ),
      ),
    );
    expect(find.text('Plain answer'), findsOneWidget);
    expect(find.byKey(const Key('assistant-stream')), findsOneWidget);

    await tester.pumpWidget(
      WidgetHelpers.testable(
        child: StreamingReplyBubble(
          view: const AssistantStreamView(
            visible: true,
            thinking: true,
            text: '',
          ),
          onReply: (_) async {},
        ),
      ),
    );
    expect(find.text('Thinking'), findsOneWidget);
    expect(find.text('Omni is thinking'), findsNothing);
  });

  testWidgets('approval card sends approve and deny through the publisher', (
    tester,
  ) async {
    final decisions = <String>[];
    final request = _request();
    await tester.pumpWidget(
      WidgetHelpers.testable(
        overrides: [
          toolApprovalDecisionProvider.overrideWith((ref, _) => null),
          toolApprovalPublisherProvider.overrideWith(
            (ref) => (request, decision) async {
              decisions.add(decision);
              final response = buildToolApprovalResponse(
                request: request,
                decision: decision,
              );
              expect(response.tags.first, ['h', request.channelId]);
            },
          ),
        ],
        child: ToolApprovalCard(request: request),
      ),
    );

    expect(find.text('Send the launch note'), findsOneWidget);
    expect(find.text('send_email · Risk: high'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tool-approval-deny')));
    await tester.pump();
    expect(decisions, ['deny']);
    expect(find.text('Denied'), findsOneWidget);
  });

  testWidgets(
    'display name prompt saves a typed name and blocks an empty one',
    (tester) async {
      String? saved;
      await tester.pumpWidget(
        WidgetHelpers.testable(
          child: DisplayNamePromptForm(
            onSave: (name) async {
              saved = name;
            },
          ),
        ),
      );
      expect(find.text('What should people call you?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('display-name-save')));
      await tester.pump();
      expect(saved, isNull);

      await tester.enterText(
        find.byKey(const Key('display-name-field')),
        'Phillip',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('display-name-save')));
      await tester.pump();
      expect(saved, 'Phillip');
    },
  );

  test('prompt waits for a hydrated blank profile', () {
    expect(
      shouldPromptForDisplayName(
        hydrated: false,
        displayName: null,
        hostedProfileSheetOpen: false,
      ),
      isFalse,
    );
    expect(
      shouldPromptForDisplayName(
        hydrated: true,
        displayName: '  ',
        hostedProfileSheetOpen: false,
      ),
      isTrue,
    );
    expect(
      shouldPromptForDisplayName(
        hydrated: true,
        displayName: 'Phillip',
        hostedProfileSheetOpen: false,
      ),
      isFalse,
    );
  });
}

ToolApprovalRequest _request() => parseToolApprovalRequest(
  eventId: 'e' * 64,
  kind: toolApprovalRequestKind,
  content: jsonEncode({
    'v': 1,
    'request_id': 'req-1',
    'tool': 'send_email',
    'title': 'Send the launch note',
    'summary': 'Email Ada the draft.',
    'risk': 'high',
    'argument_digest': _digest,
  }),
  tags: [
    ['h', '11111111-1111-4111-8111-111111111111'],
    ['approval', 'request'],
    ['request', 'req-1'],
    ['digest', _digest],
  ],
)!;

NostrEvent _event({
  required String id,
  required String pubkey,
  required int createdAt,
  required String content,
}) {
  return NostrEvent(
    id: id,
    pubkey: pubkey,
    createdAt: createdAt,
    kind: EventKind.streamMessage,
    tags: const [],
    content: content,
    sig: '',
  );
}
