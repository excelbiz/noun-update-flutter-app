/// IDs are data, never URLs. The same resolver handles bundled and remote rows.
enum StudentRoute {
  materials,
  courseSummary,
  examSummary,
  studyHub,
  lectures,
  voiceReader,
  growth,
  timetable,
  calendar,
  popPractice,
  mock,
  pastQuestions,
  tmaArchive,
  tmaSolver,
  community,
  fees,
  cgpa,
  wallet,
  courses,
  home,
  account,
  tools,
  premium,
  feed,
  info,
  projectWriter,
}

StudentRoute? studentRoute(String id) => switch (id) {
  'courses' || 'course-materials' => StudentRoute.materials,
  'course-summary' => StudentRoute.courseSummary,
  'exam-summary' || 'result' => StudentRoute.examSummary,
  'community' => StudentRoute.community,
  'lecture-centre' => StudentRoute.lectures,
  'smart-voice-reader' => StudentRoute.voiceReader,
  'growth-analytics' => StudentRoute.growth,
  'study-hub' || 'study-planner' => StudentRoute.studyHub,
  'personalized-timetable' ||
  'personalised-timetable' => StudentRoute.timetable,
  'past-questions' => StudentRoute.pastQuestions,
  'tma-archive' => StudentRoute.tmaArchive,
  'tma-solver' => StudentRoute.tmaSolver,
  'mock' => StudentRoute.mock,
  'calendar' => StudentRoute.calendar,
  'exam-practice.html' || 'pop-practice' => StudentRoute.popPractice,
  'fees' || 'fee-check' => StudentRoute.fees,
  'cgpa-calculator' => StudentRoute.cgpa,
  'wallet' => StudentRoute.wallet,
  'my-courses' => StudentRoute.courses,
  'dashboard' => StudentRoute.home,
  'my-account' => StudentRoute.account,
  'search' || 'noun-student-resource-centre' => StudentRoute.tools,
  'project-seminar' || 'hire-project-writer' => StudentRoute.projectWriter,
  'premium' => StudentRoute.premium,
  'news' ||
  'guides' ||
  'scholarships' ||
  'career' ||
  'career-hub' ||
  'blog' => StudentRoute.feed,
  'about' ||
  'about-noun' ||
  'support' ||
  'faqs' ||
  'privacy-policy' ||
  'terms-of-use' ||
  'editorial-policy' ||
  'corrections' ||
  'sources' ||
  'advertising' => StudentRoute.info,
  _ => null,
};

String? serviceIdFromInternalAction(String value) {
  if (!RegExp(r'^[a-z][a-z0-9-]{0,79}$').hasMatch(value)) return null;
  return studentRoute(value) == null ? null : value;
}

String canonicalService(String id) => switch(id) {
  'exam-practice.html' => 'pop-practice',
  'personalised-timetable' => 'personalized-timetable',
  'course-materials' => 'courses',
  'fee-check' => 'fees',
  'hire-project-writer' => 'project-seminar',
  'career-hub' => 'career',
  'contact' || 'help-support' => 'support',
  _ => id,
};

bool availableService(String id,{required bool play}) {
  final key=canonicalService(id);
  if (const {'result','study-planner'}.contains(key)) return false;
  final route=studentRoute(key);
  if (route==null) return false;
  return !play || !const {StudentRoute.projectWriter,StudentRoute.wallet}.contains(route);
}

List<Map<String,dynamic>> studentDirectory(Iterable<Map<String,dynamic>> entries,{required bool play}) {
  final output=<String,Map<String,dynamic>>{};
  final disabled=<String>{};
  for(final row in entries){
    final id=canonicalService('${row['id']??''}'.trim());
    if(row.containsKey('enabled') && row['enabled']!=true){disabled.add(id);continue;}
    if(!availableService(id,play:play)||const {StudentRoute.tools,StudentRoute.home,StudentRoute.account}.contains(studentRoute(id)))continue;
    final title=switch(id){
      'course-summary'=>'Smart Course Summary',
      'pop-practice'=>'POP Exam Practice',
      'tma-solver' when play=>'Saved TMA answers',
      'exam-summary' when play=>'Purchased Summaries',
      'support'=>'Support Centre',
      _=>'${row['label']??''}'.trim(),
    };
    if(title.isNotEmpty)output.putIfAbsent(id,()=>{...row,'id':id,'label':title,'mode':'native'});
  }
  output.removeWhere((key,_)=>disabled.contains(key));
  return output.values.toList();
}
