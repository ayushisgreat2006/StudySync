/// Long local list of motivational quotes. No network call, no tracking.
class Quotes {
  const Quotes._();

  static const List<String> all = <String>[
    'Discipline beats motivation. Motivation is a mood. Discipline is a plan.',
    'You do not need more time. You need fewer distractions.',
    'One page today is more than ten pages someday.',
    'Study while they sleep. Then sleep while they study.',
    'The pain of discipline weighs grams. The pain of regret weighs tonnes.',
    'Small hours add up to big years.',
    'Show up on the days you do not feel like it. That is the whole secret.',
    'Your future self is watching. Give them something to thank you for.',
    'Do the work when nobody claps.',
    'The streak is not about perfection. It is about returning.',
    'Focus is a muscle. Train it daily.',
    'Read the hard chapter first. Everything after it feels light.',
    'Silence your phone. Not your ambition.',
    'You are one study session away from a better week.',
    'Progress hides in boring repetition.',
    'Consistency is a superpower that anyone can buy with patience.',
    'Start before you feel ready. Readiness comes from starting.',
    'The exam does not care about your mood. Prepare anyway.',
    'Rest is part of the plan, not a break from it.',
    'A clear desk is a clear mind.',
    'Study the subject you avoid. That is where the marks live.',
    'Every hour you protect is an hour you own.',
    'Your partner studies too. Do not let the team down.',
    'Hard days are the ones that build the streak.',
    'Write it down. Memory lies. Paper does not.',
    'Slow is smooth. Smooth is fast.',
    'Two focused hours beat eight distracted ones.',
    'You cannot finish a book you never open.',
    'Make the first five minutes easy. The rest follows.',
    'The best time to start was yesterday. The second best is now.',
    'Do not count the days. Make the days count.',
    'Silence the noise. Keep the goal.',
    'Focus on the next small step. The mountain is only a path.',
    'Study like your future depends on it. It does.',
    'Your phone is a tool. Do not let it use you.',
    'One more question. One more page. One more minute.',
    'Discomfort while studying is the feeling of growing.',
    'You already know what to do. Do it.',
    'A streak is a promise you keep to yourself.',
    'The quiet hours are the productive hours.',
    'Prepare in peace. Perform with confidence.',
    'Do not wait for the perfect plan. Start the imperfect one.',
    'Being tired is not the same as being finished.',
    'Review the notes you hate. That is where the gaps are.',
    'Your attention is the most valuable thing you own.',
    'Study smart, then study more.',
    'The clock is honest. Watch it.',
    'Fewer tabs. More depth.',
    'Be the person who finishes.',
    'Every expert was once a beginner who did not quit.',
  ];

  /// Same quote for the whole day, different every day, no network needed.
  static String ofDay(DateTime day) {
    final int index = (day.year * 372 + day.month * 31 + day.day) % all.length;
    return all[index];
  }
}
