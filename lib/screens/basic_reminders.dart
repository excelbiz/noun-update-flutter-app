import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/notification_service.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import 'native_timetable.dart';

typedef _ReminderDraft = ({String title, DateTime dueAt});

class _Reminder {
  const _Reminder(this.id, this.title, this.dueAt, {this.done = false});

  final String id, title;
  final DateTime dueAt;
  final bool done;

  static _Reminder? fromJson(Object? value) {
    if (value is! Map || value['id'] is! String || value['title'] is! String) {
      return null;
    }
    final due = DateTime.tryParse('${value['due_at']}');
    if (due == null || (value['title'] as String).trim().isEmpty) return null;
    return _Reminder(
      value['id'],
      value['title'],
      due,
      done: value['done'] == true,
    );
  }

  Map<String, Object> toJson() => {
    'id': id,
    'title': title,
    'due_at': dueAt.toUtc().toIso8601String(),
    'done': done,
  };
}

class BasicReminders extends StatefulWidget {
  const BasicReminders({
    super.key,
    required this.scope,
    required this.calendar,
    required this.loadCalendar,
    required this.onCalendar,
    required this.onTimetable,
    this.nextExam,
  });

  final String scope;
  final Future<Map<String, dynamic>> calendar;
  final Future<Map<String, dynamic>> Function() loadCalendar;
  final VoidCallback onCalendar, onTimetable;
  final TimetableEntry? nextExam;

  @override
  State<BasicReminders> createState() => _BasicRemindersState();
}

class _BasicRemindersState extends State<BasicReminders> {
  late Future<Map<String, dynamic>> _calendar = widget.calendar;
  List<_Reminder> _reminders = [];
  bool _loading = true, _saving = false, _loadFailed = false;

  String get _storageKey => 'nu-personal-reminders-v1-${widget.scope}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = jsonDecode(prefs.getString(_storageKey) ?? '[]');
      final rows = raw is List
          ? raw.map(_Reminder.fromJson).nonNulls.toList()
          : <_Reminder>[];
      if (mounted) {
        setState(() {
          _reminders = rows;
          _loading = false;
          _loadFailed = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
        });
      }
    }
  }

  Future<void> _save(List<_Reminder> next) async {
    if (_saving || _loading || _loadFailed) return;
    setState(() => _saving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setString(
        _storageKey,
        jsonEncode(next.map((reminder) => reminder.toJson()).toList()),
      );
      if (!saved) throw StateError('Reminder could not be saved.');
      if (mounted) setState(() => _reminders = next);
      unawaited(NotificationService.activateReminders(widget.scope));
    } catch (_) {
      if (mounted)
        nuMessage(context, 'The reminder could not be saved. Try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _add() async {
    final draft = await showDialog<_ReminderDraft>(
      context: context,
      builder: (_) => const _ReminderEditor(),
    );
    if (draft == null || !mounted) return;

    await _save([
      ..._reminders,
      _Reminder(
        '${DateTime.now().microsecondsSinceEpoch}',
        draft.title,
        draft.dueAt,
      ),
    ]);
    if (mounted && NotificationService.deviceAvailable) {
      unawaited(NotificationService.requestPermission());
    }
  }

  Future<void> _remove(_Reminder reminder) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove reminder?'),
        content: Text(reminder.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (mounted && confirm == true) {
      await _save(_reminders.where((item) => item.id != reminder.id).toList());
    }
  }

  Future<void> _refreshCalendar() async {
    final next = widget.loadCalendar();
    setState(() {
      _calendar = next;
    });
    try {
      await next;
    } catch (_) {
      // The calendar panel provides a retry action.
    }
  }

  String _dateTime(BuildContext context, DateTime value) {
    final local = value.toLocal();
    final localizations = MaterialLocalizations.of(context);
    return '${localizations.formatMediumDate(local)} · ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final personal = _reminders.toList()
      ..sort((a, b) {
        if (a.done != b.done) return a.done ? 1 : -1;
        return a.dueAt.compareTo(b.dueAt);
      });
    final exam = widget.nextExam;
    return NuPage(
      title: 'Reminders',
      actions: [
        IconButton(
          tooltip: 'Add reminder',
          onPressed: _loading || _saving || _loadFailed ? null : _add,
          icon: const Icon(Icons.add_rounded),
        ),
      ],
      child: RefreshIndicator(
        onRefresh: _refreshCalendar,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 24),
          children: [
            NuTitle(
              'My Reminders',
              trailing: TextButton.icon(
                onPressed: _loading || _saving || _loadFailed ? null : _add,
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Add reminder'),
              ),
            ),
            if (_loading)
              const LinearProgressIndicator(minHeight: 2)
            else if (_loadFailed)
              AsyncError('Reminders could not load on this device.', _load)
            else if (personal.isEmpty)
              const NuPanel(
                child: Text('Add a reminder for something you need to do.'),
              ),
            for (final item in personal)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: GlassSurface(
                  child: ListTile(
                    leading: Checkbox(
                      value: item.done,
                      semanticLabel: item.done
                          ? 'Reopen ${item.title}'
                          : 'Complete ${item.title}',
                      onChanged: _saving
                          ? null
                          : (value) => _save([
                              for (final reminder in _reminders)
                                if (reminder.id == item.id)
                                  _Reminder(
                                    item.id,
                                    item.title,
                                    item.dueAt,
                                    done: value == true,
                                  )
                                else
                                  reminder,
                            ]),
                    ),
                    title: Text(item.title),
                    subtitle: Text(
                      '${item.done
                          ? 'Completed · '
                          : item.dueAt.isBefore(now)
                          ? 'Due · '
                          : ''}${_dateTime(context, item.dueAt)}',
                    ),
                    trailing: IconButton(
                      tooltip: 'Remove ${item.title}',
                      onPressed: _saving ? null : () => _remove(item),
                      icon: const Icon(Icons.close_rounded, size: 19),
                    ),
                  ),
                ),
              ),
            NuTitle(
              'Academic Reminders',
              trailing: TextButton(
                onPressed: widget.onCalendar,
                child: const Text('Calendar'),
              ),
            ),
            if (exam?.examDateTime?.isAfter(now) == true)
              GlassRow(
                icon: Icons.assignment_outlined,
                title: 'Next exam · ${exam!.courseCode}',
                subtitle:
                    '${_dateTime(context, exam.examDateTime!)} · ${exam.formatLabel}',
                onTap: widget.onTimetable,
                highlight: true,
              ),
            FutureBuilder<Map<String, dynamic>>(
              future: _calendar,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return AsyncError(
                    'Upcoming calendar dates could not load.',
                    _refreshCalendar,
                  );
                }
                if (!snapshot.hasData)
                  return const LinearProgressIndicator(minHeight: 2);
                final events = _upcomingCalendarDates(
                  snapshot.data?['events'],
                  now,
                );
                if (events.isEmpty &&
                    exam?.examDateTime?.isAfter(now) != true) {
                  return const NuPanel(
                    child: Text('Your next published dates will appear here.'),
                  );
                }
                return Column(
                  children: [
                    for (final event in events.take(6))
                      GlassRow(
                        icon: Icons.event_outlined,
                        title: event.$1,
                        subtitle: MaterialLocalizations.of(context)
                            .formatFullDate(event.$2.toLocal()),
                        onTap: widget.onCalendar,
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

List<(String, DateTime)> _upcomingCalendarDates(Object? events, DateTime now) {
  final dates = <(String, DateTime)>[];
  if (events is! List) return dates;
  for (final entry in events.whereType<Map>()) {
    final title = '${entry['title'] ?? ''}'.trim();
    final start = DateTime.tryParse('${entry['start_at']}');
    final end = DateTime.tryParse('${entry['end_at']}');
    if (title.isEmpty ||
        start == null ||
        (end != null && end.difference(start).inDays > 120)) {
      continue;
    }
    final closes = RegExp(
      r'\b(registration|tma|payment|submission|deadlines?)\b',
      caseSensitive: false,
    ).hasMatch('${entry['category'] ?? ''} $title');
    final deadline = !start.isAfter(now) && closes && end != null;
    final date = deadline ? end : start;
    if (date.isAfter(now)) {
      dates.add((deadline ? '$title closes' : title, date));
    }
  }
  return dates..sort((a, b) => a.$2.compareTo(b.$2));
}

class _ReminderEditor extends StatefulWidget {
  const _ReminderEditor();

  @override
  State<_ReminderEditor> createState() => _ReminderEditorState();
}

class _ReminderEditorState extends State<_ReminderEditor> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  DateTime _due = DateTime.now().add(const Duration(hours: 1));

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateUtils.dateOnly(DateTime.now());
    final date = await showDatePicker(
      context: context,
      initialDate: DateUtils.dateOnly(_due),
      firstDate: now,
      lastDate: DateTime(now.year + 3, now.month, now.day),
    );
    if (!mounted || date == null) return;
    setState(
      () => _due = DateTime(
        date.year,
        date.month,
        date.day,
        _due.hour,
        _due.minute,
      ),
    );
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_due),
    );
    if (!mounted || time == null) return;
    setState(
      () => _due = DateTime(
        _due.year,
        _due.month,
        _due.day,
        time.hour,
        time.minute,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final local = MaterialLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      title: const Text('Add reminder'),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              controller: _title,
              maxLength: 100,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Reminder title'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter a reminder title.'
                  : null,
            ),
            TextButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(local.formatMediumDate(_due)),
            ),
            TextButton.icon(
              onPressed: _pickTime,
              icon: const Icon(Icons.schedule),
              label: Text(local.formatTimeOfDay(TimeOfDay.fromDateTime(_due))),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (_form.currentState?.validate() == true) {
              Navigator.pop(context, (title: _title.text.trim(), dueAt: _due));
            }
          },
          child: const Text('Save reminder'),
        ),
      ],
    );
  }
}
