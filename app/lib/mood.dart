/// How the floating pig feels about memory use.
enum Mood { calm, sweaty, panicked }

/// [memoryShare] goes from 0 to 1.
Mood moodFor(double memoryShare) {
  if (memoryShare >= 0.9) return Mood.panicked;
  if (memoryShare >= 0.8) return Mood.sweaty;
  return Mood.calm;
}
