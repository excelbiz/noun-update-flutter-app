import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_ui.dart';
import 'premium_analytics.dart';

class MockDashboard extends StatefulWidget {
  const MockDashboard({super.key, required this.api, required this.onOpenHistory});

  final ApiClient api;
  final VoidCallback onOpenHistory;

  @override
  State<MockDashboard> createState() => _MockDashboardState();
}

class _MockDashboardState extends State<MockDashboard> {
  late Future<List<Map<String, dynamic>>> _data = _load();

  Future<List<Map<String, dynamic>>> _load() => Future.wait([
    widget.api.getJson('/mock/dashboard').then(unpack),
    widget.api.getJson('/mock/analytics').then(unpack),
  ]);

  Future<void> _refresh() async {
    setState(() => _data = _load());
    try {
      await _data;
    } catch (_) {
      // The dashboard presents this error with a retry action.
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Mock dashboard',
    child: FutureBuilder<List<Map<String, dynamic>>>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Padding(
            padding: const EdgeInsets.all(16),
            child: StudyError(feature: 'Mock dashboard', error: snapshot.error!, retry: _refresh),
          ));
        }
        final data = snapshot.data;
        if (data == null) return const Center(child: CircularProgressIndicator());
        final semester = data[0];
        final courses = records(semester['courses']);
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 22),
            children: [
              GlassHero(
                title: semester['semester'] is String && semester['semester'] != ''
                    ? 'Mock semester ${semester['semester']}'
                    : 'Mock e-Exam',
                subtitle: semester['active'] == true
                    ? '${semester['slots_used']} of ${semester['slot_limit']} courses registered'
                    : 'Programme practice and results',
                icon: Icons.school_outlined,
                compact: true,
              ),
              const SizedBox(height: 10),
              GlassRow(
                icon: Icons.history_rounded,
                title: 'Attempt history',
                subtitle: 'Review saved results',
                onTap: widget.onOpenHistory,
              ),
              if (semester['linked'] == true)
                GlassRow(
                  icon: Icons.emoji_events_outlined,
                  title: 'Leaderboard',
                  onTap: () => pushNu(context, _MockLeaderboard(api: widget.api, courses: courses)),
                ),
              const NuTitle('Registered courses'),
              if (courses.isEmpty)
                Text(semester['linked'] == true
                    ? 'Your course selections for this semester appear here.'
                    : 'Connect your website Mock account to see your existing courses.'),
              for (final course in courses)
                GlassRow(
                  icon: Icons.menu_book_outlined,
                  title: '${course['code']}',
                  subtitle: '${course['title'] ?? ''}',
                  onTap: course['available'] == true ? () => Navigator.pop(context, course) : null,
                ),
              const SizedBox(height: 12),
              PracticeAnalyticsSection(data: data[1]),
            ],
          ),
        );
      },
    ),
  );
}

class _MockLeaderboard extends StatefulWidget {
  const _MockLeaderboard({required this.api, required this.courses});

  final ApiClient api;
  final List<Map<String, dynamic>> courses;

  @override
  State<_MockLeaderboard> createState() => _MockLeaderboardState();
}

class _MockLeaderboardState extends State<_MockLeaderboard> {
  int _course = 0;
  late Future<Map<String, dynamic>> _ranking = _load();

  Future<Map<String, dynamic>> _load() => widget.api.getJson(
    _course == 0 ? '/mock/leaderboard' : '/mock/leaderboard?course_id=$_course',
  ).then(unpack);

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Mock leaderboard',
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 5),
          child: DropdownButtonFormField<int>(
            initialValue: _course,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Ranking'),
            items: [
              const DropdownMenuItem(value: 0, child: Text('Overall')),
              for (final course in widget.courses)
                if (course['id'] is int)
                  DropdownMenuItem(value: course['id'] as int, child: Text('${course['code']}')),
            ],
            onChanged: (value) {
              if (value != null) setState(() {
                _course = value;
                _ranking = _load();
              });
            },
          ),
        ),
        Expanded(
          child: FutureBuilder<Map<String, dynamic>>(
            future: _ranking,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: StudyError(feature: 'Mock leaderboard', error: snapshot.error!,
                    retry: () => setState(() => _ranking = _load())),
                ));
              }
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final rows = records(snapshot.data?['items']);
              if (rows.isEmpty) return const Center(child: Text('No ranked results yet.'));
              return ListView.builder(
                padding: const EdgeInsets.all(14),
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  return GlassRow(
                    icon: Icons.emoji_events_outlined,
                    title: '${index + 1}. ${row['name']}',
                    subtitle: '${row['program'] ?? ''}',
                    end: Text(row['total'] == null ? '${row['score']}' : '${row['score']} / ${row['total']}'),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}
