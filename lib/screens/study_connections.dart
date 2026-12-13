import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/archive_catalogue.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';

class StudyConnections extends StatefulWidget {
  const StudyConnections({super.key, required this.api});
  final ApiClient api;

  @override
  State<StudyConnections> createState() => _StudyConnectionsState();
}

class _StudyConnectionsState extends State<StudyConnections> {
  late var report = check();

  Future<List<({String name, String message, bool ready})>> check() async {
    Future<String> count(String path, String empty) async {
      final rows = unpack(await widget.api.getJson(path))['items'];
      if (rows is! List)
        throw const ApiException('The server returned an invalid catalogue.');
      if (rows.isEmpty) throw ApiException(empty);
      return 'Available · ${rows.length} result${rows.length == 1 ? '' : 's'} in this check';
    }

    final signedIn = await widget.api.hasSession();
    final entries = <(String, Future<String> Function())>[
      (
        'Course Materials',
        () => count('/materials?q=GST101', 'No materials returned for GST101.')
      ),
      (
        'Past Questions',
        () async {
          final list =
              await widget.api.archiveSearch(ArchiveKind.past, 'GST101');
          if (list.isEmpty)
            throw const ApiException(
                'No published Past Questions were found for GST101.');
          return 'Available · ${list.length} published GST101 files';
        }
      ),
      (
        'TMA Archive',
        () async {
          final list =
              await widget.api.archiveSearch(ArchiveKind.tma, 'GST101');
          if (list.isEmpty)
            throw const ApiException('No archived TMAs were found for GST101.');
          return 'Available · ${list.length} published GST101 files';
        }
      ),
      (
        'Smart Course Summary',
        () => count('/course-summaries/catalogue',
            'No Smart Course Summaries are listed yet.')
      ),
      (
        'Exam Summaries',
        () => count('/exam-summaries?q=GST101',
            'No Exam Summaries were found for GST101.')
      ),
      (
        'POP Exam Practice',
        () async {
          if (!signedIn) {
            return count('/pop-practice', 'Sign in to check the website POP question bank.');
          }
          try {
            final status = unpack(await widget.api.getJson('/pop-bank/status'));
            if (status['question_bank'] != true ||
                status['preparation_storage'] != true ||
                status['grading_storage'] != true) {
              throw const ApiException('The website returned an incomplete POP connection check.');
            }
            return 'Connected to the POP question bank and grading storage';
          } on ApiException catch (error) {
            if (error.statusCode == 404 || error.code == 'NOT_AVAILABLE') {
              throw const ApiException('The website needs the current POP connection update.');
            }
            rethrow;
          }
        }
      ),
      if (signedIn) ...[
        (
          'Mock e-Exam',
          () async {
            final status = unpack(await widget.api.getJson('/mock/status'));
            if (status['question_bank'] != true || status['attempt_storage'] != true) {
              throw const ApiException('The Mock question bank or attempt storage is unavailable.');
            }
            return 'Connected to the question bank and saved attempts';
          }
        ),
        (
          'Summary checkout',
          () async {
            final data =
                unpack(await widget.api.getJson('/study-status/checkout'));
            if (data['exam_summaries'] != true ||
                data['smart_course_summary'] != true) {
              throw const ApiException(
                  'The Central Wallet checkout for one or both summary services is not ready.');
            }
            return 'Connected to the Central Wallet. No purchase was made.';
          }
        ),
        (
          'Premium wallet checkout',
          () async {
            final config = unpack(await widget.api.getJson('/premium/config'));
            if (config['new_subscriptions_enabled'] != true || config['wallet_checkout_ready'] == false) {
              throw const ApiException('Premium sales or wallet storage need to be enabled on the server.');
            }
            return 'Subscriptions can be paid from the Central Wallet';
          }
        ),
        (
          'TMA Solver',
          () async {
            final data = unpack(await widget.api.getJson('/tma-solver/config'));
            if (data['enabled'] != true || data['amount_minor'] is! int) {
              throw const ApiException(
                  'The website solver is not ready for mobile requests.');
            }
            return 'Current price verified · ${naira(data['amount_minor'])} per new successful answer';
          }
        ),
      ],
    ];
    return Future.wait(entries.map((entry) async {
      try {
        return (name: entry.$1, message: await entry.$2(), ready: true);
      } catch (error) {
        final apiError = error is ApiException ? error : null;
        final reason = apiError?.statusCode == 401
            ? 'Check your sign-in or ask support whether the mobile route is enabled.'
            : apiError?.code == 'NOT_AVAILABLE'
                ? 'The website has not enabled this mobile route.'
                : apiError?.message ??
                    (error is TimeoutException
                        ? 'The server took too long to respond. Run the checks again.'
                        : 'The connection could not be checked.');
        return (name: entry.$1, message: reason, ready: false);
      }
    }));
  }

  @override
  Widget build(BuildContext context) => NuPage(
        title: 'Study connections',
        child: FutureBuilder(
          future: report,
          builder: (context, snapshot) => ListView(
            padding: const EdgeInsets.all(13),
            children: [
              const GlassHero(
                  title: 'Check study resources',
                  subtitle:
                      'Read-only checks. These tests do not make purchases or change your wallet.',
                  icon: Icons.network_check_rounded),
              const SizedBox(height: 12),
              if (snapshot.connectionState != ConnectionState.done)
                const LinearProgressIndicator()
              else if (snapshot.hasError)
                const Text('The checks did not run. Please retry.')
              else ...[
                for (final row in snapshot.data ??
                    <({String name, String message, bool ready})>[])
                  GlassRow(
                    icon: row.ready
                        ? Icons.check_circle_outline
                        : Icons.info_outline,
                    title: row.name,
                    subtitle: row.message,
                    end: const SizedBox.shrink(),
                  ),
              ],
              const SizedBox(height: 10),
              const Text(
                  'Sign in before checking services that use your account. Availability can differ by course.'),
              const SizedBox(height: 10),
              GlassAction(
                label: 'Run checks again',
                icon: Icons.refresh,
                onPressed: snapshot.connectionState == ConnectionState.done
                    ? () => setState(() => report = check())
                    : null,
              ),
            ],
          ),
        ),
      );
}
