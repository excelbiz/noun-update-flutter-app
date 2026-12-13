import 'package:flutter/material.dart';

import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';

enum PlannedStudyTool {
  community(
    'Student Community',
    Icons.groups_outlined,
    'Find study groups and connect with students in your programme.',
  ),
  lectures(
    'Lecture Centre',
    Icons.ondemand_video_outlined,
    'Find video lectures by course and continue from your last lesson.',
  ),
  voiceReader(
    'Smart Voice Reader',
    Icons.record_voice_over_outlined,
    'Listen to course materials and summaries with chapter controls and adjustable speed.',
  ),
  tutor(
    'AI Tutor',
    Icons.psychology_outlined,
    'Work through questions with explanations grounded in your course materials.',
  ),
  notebook(
    'Study Notebook',
    Icons.edit_note_outlined,
    'Organise your study notes by course and topic.',
  ),
  flashcards(
    'Flashcards',
    Icons.style_outlined,
    'Revise key terms and return to the cards you find difficult.',
  ),
  planner(
    'Study Planner',
    Icons.event_note_outlined,
    'Plan revision around your available time and exam dates.',
  ),
  research(
    'Research & Project Centre',
    Icons.folder_open_outlined,
    'Track project milestones, build a reading list, and prepare for your defence.',
  ),
  offline(
    'Offline Learning Centre',
    Icons.cloud_download_outlined,
    'Save selected lessons and learning tools for use with a weak connection.',
  ),
  calculators(
    'Academic Calculators',
    Icons.calculate_outlined,
    'Use course-specific calculators and worked examples.',
  );

  const PlannedStudyTool(this.title, this.icon, this.description);
  final String title, description;
  final IconData icon;
}

class StudyRoadmap extends StatelessWidget {
  const StudyRoadmap({super.key});

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Coming Soon',
    child: ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
      itemCount: PlannedStudyTool.values.length,
      itemBuilder: (context, index) {
        final tool = PlannedStudyTool.values[index];
        return GlassRow(
          icon: tool.icon,
          title: tool.title,
          subtitle: tool.description,
          onTap: () => pushNu(context, PlannedStudyPage(tool: tool)),
        );
      },
    ),
  );
}

class PlannedStudyPage extends StatelessWidget {
  const PlannedStudyPage({super.key, required this.tool});
  final PlannedStudyTool tool;

  @override
  Widget build(BuildContext context) => NuPage(
    title: tool.title,
    child: ListView(
      padding: const EdgeInsets.all(14),
      children: [
        GlassHero(
          title: 'Coming Soon',
          subtitle: tool.description,
          icon: tool.icon,
          compact: true,
        ),
      ],
    ),
  );
}
