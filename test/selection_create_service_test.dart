import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modelapp/features/catalog/create_selection_dialog.dart';
import 'package:modelapp/features/selection/selection_create_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// SEL-01 and SEL-02: one way to create a selection, nothing dropped in
/// silence, no direct table writes, client and budget read only on purpose.
/// The only transport is a MockClient; nothing leaves the test process.
void main() {
  const draft = SelectionDraft(
    title: 'Fixture project',
    requestVideoIntro: true,
    videoIntroRequirements: '30 seconds',
    clientName: 'Fixture Client',
    brandName: 'Fixture Brand',
    budget: 'FIXTURE-BUDGET',
    location: 'Fixture City',
    projectDates: 'Fixture dates',
    projectRoles: 'Fixture roles',
  );
  const requestId = '00000000-0000-4000-8000-00000000aa01';
  const missingFunction = {
    'code': 'PGRST202',
    'message':
        'Could not find the function public.create_selection_project '
        'in the schema cache',
  };

  http.Response json(Object? body, [int status = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  SelectionCreateService service(
    List<http.Request> seen,
    http.Response Function(http.Request request) answer,
  ) {
    final sb = SupabaseClient(
      'https://example.invalid',
      'test',
      httpClient: MockClient((request) async {
        seen.add(request);
        final response = answer(request);
        // The data client reads the request back from the response.
        return http.Response.bytes(
          response.bodyBytes,
          response.statusCode,
          request: request,
          headers: response.headers,
        );
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(sb.dispose);
    return SelectionCreateService(sb);
  }

  String name(http.Request request) => request.url.pathSegments.last;

  group('create', () {
    test('updated server: one call with every field', () async {
      final seen = <http.Request>[];
      final result = await service(seen, (_) => json('new-id')).create(
        draft: draft,
        profileIds: const ['p1', 'p2'],
        requestId: requestId,
      );
      expect(result.selectionId, 'new-id');
      expect(result.details, SelectionDetailsOutcome.saved);
      expect(seen.map(name), ['create_selection_project']);
      expect(seen.single.method, 'POST');
      expect(jsonDecode(seen.single.body), {
        'p_title': 'Fixture project',
        'p_profile_ids': ['p1', 'p2'],
        'p_request_video_intro': true,
        'p_video_intro_requirements': '30 seconds',
        'p_brand_name': 'Fixture Brand',
        'p_location': 'Fixture City',
        'p_project_dates': 'Fixture dates',
        'p_project_roles': 'Fixture roles',
        'p_client_name': 'Fixture Client',
        'p_budget': 'FIXTURE-BUDGET',
        'p_request_id': requestId,
      });
    });

    test('old server: old function, loss reported', () async {
      final seen = <http.Request>[];
      final result =
          await service(
            seen,
            (request) => name(request) == 'create_selection_project'
                ? json(missingFunction, 404)
                : json('old-id'),
          ).create(
            draft: draft,
            profileIds: const ['p1'],
            requestId: requestId,
          );
      expect(result.selectionId, 'old-id');
      expect(result.details, SelectionDetailsOutcome.serverNotUpdated);
      expect(seen.map(name), [
        'create_selection_project',
        'create_selection_with_items',
      ]);
      expect(jsonDecode(seen.last.body), {
        'p_title': 'Fixture project',
        'p_profile_ids': ['p1'],
        'p_request_video_intro': true,
        'p_video_intro_requirements': '30 seconds',
      });
    });

    test('old server, nothing to lose: plain success', () async {
      final seen = <http.Request>[];
      final result =
          await service(
            seen,
            (request) => name(request) == 'create_selection_project'
                ? json(missingFunction, 404)
                : json('old-id'),
          ).create(
            draft: const SelectionDraft(
              title: 'Only a title',
              requestVideoIntro: false,
              videoIntroRequirements: '',
            ),
            profileIds: const ['p1'],
            requestId: requestId,
          );
      expect(result.details, SelectionDetailsOutcome.saved);
    });

    for (final (label, status, body) in [
      (
        'plan limit',
        400,
        {'code': 'P0001', 'message': 'Free plan allows up to 3 selections'},
      ),
      (
        'no role',
        400,
        {
          'code': 'P0001',
          'message': 'Only casting agents and admins can create selections',
        },
      ),
      (
        'access denied',
        403,
        {
          'code': '42501',
          'message': 'permission denied for function create_selection_project',
        },
      ),
      ('server failure', 503, {'code': 'TEST', 'message': 'offline'}),
    ]) {
      test('$label: an error, no second attempt', () async {
        final seen = <http.Request>[];
        await expectLater(
          service(seen, (_) => json(body, status)).create(
            draft: draft,
            profileIds: const ['p1'],
            requestId: requestId,
          ),
          throwsA(isA<PostgrestException>()),
        );
        expect(seen.map(name), ['create_selection_project']);
      });
    }

    test('no function at all: an error, no table write', () async {
      final seen = <http.Request>[];
      await expectLater(
        service(seen, (_) => json(missingFunction, 404)).create(
          draft: draft,
          profileIds: const ['p1'],
          requestId: requestId,
        ),
        throwsA(isA<PostgrestException>()),
      );
      expect(seen.map(name), [
        'create_selection_project',
        'create_selection_with_items',
      ]);
      expect(
        seen.every((request) => request.url.path.contains('/rpc/')),
        isTrue,
      );
    });
  });

  group('client and budget for the agent view', () {
    test('updated server: read from the private details', () async {
      final seen = <http.Request>[];
      final details = await service(
        seen,
        (_) => json([
          {'client_name': ' Fixture Client ', 'budget': 'FIXTURE-BUDGET'},
        ]),
      ).fetchPrivateDetails('s1');
      expect(details.clientName, 'Fixture Client');
      expect(details.budget, 'FIXTURE-BUDGET');
      expect(seen.map(name), ['selection_private_details']);
      expect(seen.single.method, 'GET');
    });

    test('no row means nothing was entered', () async {
      final details = await service(
        [],
        (_) => json(const <Object>[]),
      ).fetchPrivateDetails('s1');
      expect(details.clientName, isEmpty);
      expect(details.budget, isEmpty);
    });

    test('old server: the values come from the row', () async {
      final seen = <http.Request>[];
      final details = await service(
        seen,
        (request) => name(request) == 'selection_private_details'
            ? json({
                'code': 'PGRST205',
                'message':
                    "Could not find the table 'public.selection_private_details' "
                    'in the schema cache',
              }, 404)
            : json([
                {'client_name': 'Stored Client', 'budget': 'STORED-BUDGET'},
              ]),
      ).fetchPrivateDetails('s1');
      expect(details.clientName, 'Stored Client');
      expect(details.budget, 'STORED-BUDGET');
      expect(seen.map(name), ['selection_private_details', 'selections']);
    });

    test('a refusal or a failure is an error, not an empty answer', () async {
      for (final (status, body) in [
        (
          403,
          {
            'code': '42501',
            'message': 'permission denied for table selection_private_details',
          },
        ),
        (503, {'code': 'TEST', 'message': 'offline'}),
      ]) {
        final seen = <http.Request>[];
        await expectLater(
          service(seen, (_) => json(body, status)).fetchPrivateDetails('s1'),
          throwsA(isA<PostgrestException>()),
        );
        expect(seen.map(name), ['selection_private_details']);
      }
    });
  });

  group('manager contact for the page of a selection', () {
    test('the server shares it: email and phone', () async {
      final seen = <http.Request>[];
      final contact = await service(
        seen,
        (_) => json([
          {'email': ' agent@example.invalid ', 'phone': '+00000000000'},
        ]),
      ).fetchManagerContact('s1');
      expect(contact.email, 'agent@example.invalid');
      expect(contact.phone, '+00000000000');
      expect(seen.map(name), ['get_selection_manager_contact']);
      expect(jsonDecode(seen.single.body), {'p_selection_id': 's1'});
    });

    test('no mutual subscription: nothing to show', () async {
      final contact = await service(
        [],
        (_) => json(const <Object>[]),
      ).fetchManagerContact('s1');
      expect(contact.isEmpty, isTrue);
    });

    test('old server: nothing to show, nothing read elsewhere', () async {
      final seen = <http.Request>[];
      final contact = await service(
        seen,
        (_) => json({
          'code': 'PGRST202',
          'message':
              'Could not find the function '
              'public.get_selection_manager_contact in the schema cache',
        }, 404),
      ).fetchManagerContact('s1');
      expect(contact.isEmpty, isTrue);
      expect(seen.map(name), ['get_selection_manager_contact']);
    });

    test('a failure is an error', () async {
      await expectLater(
        service(
          [],
          (_) => json({'code': 'TEST', 'message': 'offline'}, 503),
        ).fetchManagerContact('s1'),
        throwsA(isA<PostgrestException>()),
      );
    });
  });

  test('a missing table is recognised in both shapes of the error', () {
    const absent =
        "Could not find the table 'public.selection_private_details' "
        'in the schema cache';
    // A list read keeps the server code; a single-row read reports the HTTP
    // status as the code and the whole server answer as the message.
    for (final error in const [
      PostgrestException(message: absent, code: 'PGRST205'),
      PostgrestException(
        message: '{"code":"PGRST205","message":"$absent"}',
        code: '404',
      ),
      PostgrestException(
        message: 'relation "public.selection_private_details" does not exist',
        code: '42P01',
      ),
    ]) {
      expect(
        isMissingSelectionPrivateDetails(error),
        isTrue,
        reason: error.message,
      );
    }
    for (final error in const [
      PostgrestException(
        message:
            '{"code":"42501","message":"permission denied for table '
            'selection_private_details"}',
        code: '403',
      ),
      PostgrestException(
        message: 'permission denied for table selection_private_details',
        code: '42501',
      ),
      PostgrestException(
        message: '{"code":"TEST","message":"offline"}',
        code: '503',
      ),
    ]) {
      expect(
        isMissingSelectionPrivateDetails(error),
        isFalse,
        reason: error.message,
      );
    }
  });

  test('a request id is a random version 4 identifier', () {
    final ids = {for (var i = 0; i < 50; i++) newSelectionRequestId()};
    expect(ids, hasLength(50));
    final shape = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    expect(ids.every(shape.hasMatch), isTrue);
  });

  test('a draft knows whether it carries project details', () {
    expect(draft.hasProjectDetails, isTrue);
    expect(
      const SelectionDraft(
        title: 'Only a title',
        requestVideoIntro: true,
        videoIntroRequirements: '30 seconds',
        budget: '  ',
      ).hasProjectDetails,
      isFalse,
    );
  });
}
