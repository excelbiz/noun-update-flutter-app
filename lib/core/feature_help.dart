import 'native_routes.dart';

class FeatureHelp {
  const FeatureHelp(
    this.id,
    this.title,
    this.purpose,
    this.steps, {
    this.aliases = const [],
    this.openTool = true,
  });

  final String id;
  final String title;
  final String purpose;
  final List<String> steps;
  final List<String> aliases;
  final bool openTool;
}

const featureHelp = [
  FeatureHelp(
    'dashboard',
    'Home',
    'See your next exam, saved courses and shortcuts in one place.',
    [
      'Use the bottom menu to open Study, Tools or your account.',
      'Tap a named shortcut such as Course Materials or Premium Past Questions.',
      'Open App guide again whenever you want step-by-step help.',
    ],
    aliases: ['student dashboard'],
  ),
  FeatureHelp(
    'sign-in',
    'Sign in or create an account',
    'Use one NOUN Update account across the app and website.',
    [
      'Enter the email address or matric number on your account.',
      'Enter your password and tap Sign in.',
      'Choose Create account if you are new, or Forgot password to request a reset.',
    ],
    aliases: ['your student space', 'welcome back'],
    openTool: false,
  ),
  FeatureHelp(
    'my-courses',
    'My Courses',
    'Keep the courses you are studying within easy reach.',
    [
      'Enter a course code such as GST101 and select the matching course.',
      'Tap Add course, then open the course from your list.',
      'Use the course page to find its materials, summary or practice tools.',
    ],
    aliases: ['registered courses', 'course hub'],
  ),
  FeatureHelp(
    'courses',
    'Course Materials',
    'Find the NOUN courseware for a course you are taking.',
    [
      'Search with a course code or choose one of your saved courses.',
      'Open the result that matches your course code.',
      'Use the reading controls to study or save an available resource.',
    ],
    aliases: ['course material', 'study library', 'study'],
  ),
  FeatureHelp(
    'course-summary',
    'Smart Course Summary',
    'Study a course unit by unit with guided revision notes.',
    [
      'Search for your course and open its Smart Course Summary.',
      'Read the available unit or review the unlock price.',
      'After unlocking, open the units from the same course page.',
    ],
    aliases: ['smart summary', 'summary units', 'unlock course'],
  ),
  FeatureHelp(
    'exam-summary',
    'Exam Summary',
    'Find revision PDFs and reopen your summary purchases.',
    [
      'Search by course code and select the summary you need.',
      'Review the price and confirm payment from your Central Wallet.',
      'Open your purchase to read it in the app.',
    ],
    aliases: [
      'exam summaries',
      'exam summary shop',
      'my exam summaries',
      'purchase history',
    ],
  ),
  FeatureHelp(
    'premium-papers',
    'Premium Past Questions',
    'Find verified written exam papers and reopen your purchases.',
    [
      'Sign in and choose a semester or search for your course.',
      'Open a paper you own or review the price before buying access.',
      'Use My purchases to find and read the paper later.',
    ],
    aliases: ['premium papers', 'protected reader'],
  ),
  FeatureHelp(
    'past-questions',
    'Past Questions',
    'Search the archive for earlier exam questions.',
    [
      'Enter your course code and tap Search.',
      'Check the course code and exam details in the result.',
      'Tap the available paper to open it.',
    ],
  ),
  FeatureHelp(
    'mock',
    'Mock E-Exam',
    'Practise computer-based exam questions and review your answers.',
    [
      'Choose a course and select a practice mode.',
      'Start the mock and answer the questions. Use the question navigator to move between them.',
      'Submit when ready, then review the questions you missed.',
    ],
    aliases: [
      'mock exam',
      'select course',
      'question navigator',
      'mock history',
      'mock result',
      'answer review',
    ],
  ),
  FeatureHelp(
    'pop-practice',
    'POP Exam Practice',
    'Practise written exam answers and see your marks after submitting.',
    [
      'Choose a course and difficulty, then tap Generate new paper or open a saved paper.',
      'Type your answers in the spaces provided and check the timer.',
      'Submit your answers to see your marks and percentage.',
    ],
    aliases: ['written examination', 'examination submitted'],
  ),
  FeatureHelp(
    'tma-archive',
    'TMA Archive',
    'Find earlier tutor-marked assignment questions for revision.',
    [
      'Search with your course code.',
      'Open an available assignment from the archive.',
      'Use it to practise the topic before your current assignment.',
    ],
  ),
  FeatureHelp(
    'tma-solver',
    'TMA Solver',
    'Get help understanding a question from a tutor-marked assignment.',
    [
      'Enter the course code, question and answer options if provided.',
      'Read the quoted price and confirm when ready.',
      'Review the explanation alongside your course material.',
    ],
  ),
  FeatureHelp(
    'study-hub',
    'Study Hub',
    'Practise your current semester courses and review your progress. Watch YouTube lectures free in Lecture Centre.',
    [
      'Open Daily revision plan to see due cards, mistakes and your next exam.',
      'Tap a flashcard to reveal its answer, then rate your recall.',
      'Save activities in a course journey to have them on your phone offline.',
    ],
    aliases: [
      'scholar ai',
      'study tips',
      'pomodoro focus',
      'active recall',
      'study today',
    ],
  ),
  FeatureHelp(
    'personalized-timetable',
    'Personalised Timetable',
    'Find exams for your own courses after the timetable is published.',
    [
      'Add your courses in My Courses first.',
      'Open the timetable and check that the semester is correct.',
      'Read the date and time beside each course.',
    ],
    aliases: ['personalized timetable', 'my timetable', 'next exam'],
  ),
  FeatureHelp(
    'calendar',
    'Academic Calendar',
    'Check registration, assignment and examination dates.',
    [
      'Open the calendar and scroll through the term dates.',
      'Tap an event to see its details.',
      'Check the semester when planning an important deadline.',
    ],
    aliases: ['academic date'],
  ),
  FeatureHelp(
    'reminders',
    'Basic Reminders',
    'Set reminders for deadlines or study time.',
    [
      'Tap Add reminder and enter what you want to remember.',
      'Pick a date and time, then save.',
      'Allow notifications if you want the app to alert you.',
    ],
    aliases: ['study reminders'],
  ),
  FeatureHelp(
    'news',
    'News and Announcements',
    'Read updates about NOUN and your studies.',
    [
      'Choose News, Announcements or Exam posts.',
      'Tap a headline to read the full update.',
      'Check the date and source, especially for instructions or deadlines.',
    ],
    aliases: [
      'news & posts',
      'announcement posts',
      'exam posts',
      'general news',
      'noun news and updates',
    ],
  ),
  FeatureHelp(
    'statuses',
    'Status Views',
    'View updates from your groups and official NOUN Update announcements.',
    [
      'Open Community to see updates from the groups you share.',
      'Use the previous and next controls to browse.',
      'Choose one group when sharing a status. It is visible there for 24 hours.',
    ],
  ),
  FeatureHelp(
    'quote-dashboard',
    'Quote of the Day',
    'Read a short daily motivation and save quotes you want to revisit.',
    [
      'Open the quote on Home.',
      'Use its actions to save or share it.',
      'Find saved quotes in your account.',
    ],
    aliases: ['saved motivation', 'motivation'],
  ),
  FeatureHelp(
    'fees',
    'Fee Checker',
    'Estimate fees for your programme, level and semester.',
    [
      'Choose your programme, level and semester.',
      'Tap Check fees to see the course and fee breakdown.',
      'Review the total and confirm the official amount on your university portal before paying.',
    ],
  ),
  FeatureHelp(
    'cgpa-calculator',
    'CGPA Calculator',
    'Estimate your grade average from course units and grades.',
    [
      'Enter the units for a course and choose its grade.',
      'Tap Add course and repeat for your other courses.',
      'Read the estimated CGPA and compare it with your university record.',
    ],
  ),
  FeatureHelp(
    'wallet',
    'Wallet and Transactions',
    'Fund your Central Wallet and check payments or purchases.',
    [
      'Open Wallet from your account and sign in.',
      'Choose Fund Wallet, enter an amount and select a payment method.',
      'Check Transactions for the status before repeating a payment.',
    ],
    aliases: [
      'wallet & transactions',
      'wallet history',
      'wallet balance',
      'wallet',
    ],
  ),
  FeatureHelp(
    'premium',
    'Premium Membership',
    'Review plans, prices and access before you subscribe.',
    [
      'Open Premium and read what each plan includes.',
      'Select a plan and review the amount before confirming payment.',
      'Return here to see your membership status.',
    ],
    aliases: ['premium subscription', 'premium'],
  ),
  FeatureHelp(
    'community',
    'Student Community',
    'Discuss courses, chat privately and read campus posts from NOUN students.',
    [
      'Sign in, read the community rules and choose a group.',
      'Tap Reply below a message, or use its options to start a private chat.',
      'Use Status Views to share a 24-hour update with one group.',
    ],
  ),
  FeatureHelp(
    'community-chat',
    'Community chat',
    'Send a message, reply to a student or manage this chat on your device.',
    [
      'Write a message and tap Send, or choose Attach media for photos, video or audio.',
      'Swipe right on a message to reply. Hold the microphone to record or tap it for hands-free.',
      'Open Chat options to pin this conversation or clear your local history.',
    ],
    openTool: false,
  ),
  FeatureHelp(
    'community-updates',
    'Community posts',
    'Share a campus post or a study centre notice.',
    [
      'Choose Write a post.',
      'Select your audience when posting, then add text, a photo or a video.',
      'Press and hold an update, then tap an emoji. You can also tap React.',
    ],
    aliases: ['write a student post'],
    openTool: false,
  ),
  FeatureHelp(
    'my-account',
    'My Account',
    'Manage your student details, wallet and app preferences.',
    [
      'Sign in using your NOUN Update account.',
      'Add your study centre, programme and courses to personalise the app.',
      'Open Settings for text size and display. Open App guide whenever you need help.',
    ],
    aliases: ['profile', 'student details', 'account and progress', 'security'],
  ),
  FeatureHelp(
    'settings',
    'Settings',
    'Choose a comfortable text size and display style.',
    [
      'Open Text size and choose Large or Extra Large if you prefer.',
      'Use first-use introductions to show a short walkthrough when you first open a feature.',
      'Change display mode whenever you need to.',
    ],
    aliases: ['appearance', 'app settings', 'study connections'],
  ),
  FeatureHelp(
    'search',
    'All Tools',
    'Find a tool by what you want to do.',
    [
      'Type a word such as timetable, fees or past questions.',
      'Read the description beneath each tool before opening it.',
      'Open Tools to pin your favourites.',
    ],
    aliases: ['tools', 'tools & wallet', 'study tools'],
  ),
  FeatureHelp(
    'saved-items',
    'Saved Items and Downloads',
    'Find bookmarked study resources or files you have saved.',
    [
      'Open your account and choose Saved items or Downloads.',
      'Tap a title to reopen it in the app.',
      'Use the item’s controls to remove a saved copy when you choose.',
    ],
    aliases: ['saved items', 'downloads'],
  ),
  FeatureHelp(
    'hire-project-writer',
    'Project or Seminar Support',
    'Describe your academic project or seminar to get relevant support.',
    [
      'Choose the kind of support you need.',
      'Enter your course and project details.',
      'Review the request before sending it.',
    ],
    aliases: ['project writer', 'project support', 'project & seminar'],
  ),
  FeatureHelp(
    'support',
    'Help and Student Information',
    'Find answers about NOUN and reach NOUN Update support.',
    [
      'Open the page for your question.',
      'Read the instructions and check for links to official information.',
      'Use the account support section if you still need help.',
    ],
    aliases: ['faqs', 'about noun', 'help & support'],
  ),
];

FeatureHelp? guideForService(String id) {
  for (final guide in featureHelp) {
    if (guide.id == id) return guide;
  }
  final route = studentRoute(id);
  if (route == null) return null;
  for (final guide in featureHelp) {
    if (studentRoute(guide.id) == route) return guide;
  }
  return null;
}

FeatureHelp? guideForTitle(String title) {
  final key = title.trim().toLowerCase();
  FeatureHelp? best;
  var length = 0;
  for (final guide in featureHelp) {
    for (final name in [guide.title.toLowerCase(), ...guide.aliases]) {
      if (key == name) return guide;
      if (name.length > length && name.length > 5 && key.contains(name)) {
        best = guide;
        length = name.length;
      }
    }
  }
  return best;
}
