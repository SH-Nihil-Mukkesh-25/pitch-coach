/// What someone is getting ready for. It sets the question, the time, who listens, and what the notes look for.
/// Keep the words in step with web/src/occasions.ts.
library;

import 'package:flutter/foundation.dart';

import 'coach.dart';

enum Occasion {
  interview('Interview', 'Placements, internships, jobs', JudgeKind.interviewer, [60, 120, 180], 120, '', 'Your answer',
      'They are practising a job interview answer. In "heard", say first whether they answered the question that was asked.'),
  presentation('Presentation', 'Class, seminar, project review', JudgeKind.professor, [120, 180, 300], 180, 'What is it about?', 'Your presentation',
      'They are a student practising a presentation. Look for a clear opening, one main idea, links between the parts, terms left unexplained, and a proper ending.'),
  pitch('Pitch', 'Hackathon, startup, idea', JudgeKind.investor, [60, 120, 180, 300], 120, 'What are you pitching?', 'Your pitch',
      'They are practising a pitch. Look for who has the problem, proof that it works, and what they are asking for.');

  const Occasion(this.title, this.line, this.judge, this.times, this.time, this.ask, this.untitled, this.coach);
  final String title, line, ask, untitled, coach;
  final JudgeKind judge;
  final List<int> times;
  final int time;
}

/// Shared by the tabs, so an interview picked in one stays an interview in the others.
final occasion = ValueNotifier(Occasion.interview);
