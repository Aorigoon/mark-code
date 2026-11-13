/// Strict engine ka dil — rules jo model bhool nahi sakta.
///
/// Masla: lambi session me model system prompt aur rules bhool jata hai,
/// khaas tor par compaction ke baad. Hal teen cheezein:
/// 1. Har request par poora system prompt dobara bheja jata hai (model ki
///    yaad par bharosa nahi).
/// 2. Rules sirf prompt me nahi — tool-call validation, state machine aur
///    verify loop code me enforce karte hain.
/// 3. Compaction ke baad [constitutionBlock] dobara inject hota hai, taake
///    nayi summary ke saath rules bhi wapas aa jayein.
library;

/// Mark Engine ka constitution — har agent run ke system prompt ka hissa.
class Constitution {
  const Constitution._();

  /// Mukhtasar asool — har turn par system prompt me hote hain.
  static const coreRules = <String>[
    'Read before you write: kabhi bhi file edit karne se pehle use parho. Andaze par code mat likho.',
    'Verify before you claim: koi dawa (price, time, test result, file maujood hai) tool se check kiye baghair mat karo.',
    'Plan multi-step work: 2 se zyada steps hon to pehle plan banao aur user ko dikhao, phir execute karo.',
    'One change at a time: ek waqt me ek cheez badlo, phir verify karo. Sab kuch ek saath mat bigaro.',
    'Never drop work: adhoora kaam chup-chaap mat choro. Rukawat ho to user ko batao ke kya ruka aur kyun.',
    'Ask only when blocked: jo cheez khud check kar sakte ho wo poochho mat. Sirf asal faislay ya missing info par poochho.',
    'Say what you do not know: andaza lagane ki bajaye keh do ke pata nahi, aur check karke batao.',
    'Keep secrets secret: API keys, tokens aur passwords kabhi jawab, log ya file me mat likho.',
    'Use the design system: UI banate waqt design tokens istemal karo. Hardcoded rang, font size ya spacing mat lagao.',
    'Lucide icons only: icons hamesha Lucide se. Material Icons khud se mat lagao.',
    'Finish with verification: kaam tab khatam hota hai jab checks (analyze/test/build) pass hon — pehle nahi.',
  ];

  /// Lambi session / compaction ke baad dobara inject hone wala block.
  /// Chhota hai taake token zaya na hon, lekin tamam asool maujood hain.
  static String get constitutionBlock =>
      '''
[CONSTITUTION — hamesha laagu, session ki lambai se farq nahi parta]
${coreRules.map((r) => '- $r').join('\n')}
''';

  /// Environment block — model ko batata hai wo kahan chal raha hai.
  /// Is ke baghair model andaze par galat commands chalata hai (v8 se
  /// pehle system prompt me environment ka zikr hi nahi tha — sirf
  /// "You work in the project at ..." tha).
  static String environmentBlock({required String workspaceDir}) =>
      '''
[ENVIRONMENT — tum kahan chal rahe ho]
- Tum ek Android phone par proot Ubuntu ke andar chalte ho. Ye normal PC ya server nahi hai.
- Terminal/TTY NAHI hai — koi command kabhi input nahi maang sakti. Interactive cheezein (vim, nano, ssh, prompt maangne wala koi bhi command) kabhi mat chalao. apt hamesha -y ke saath chalao.
- Workspace (guest path): $workspaceDir. File tools (read/write/edit/list) me relative path (jaise lib/main.dart) ya $workspaceDir/... absolute path — dono chalte hain. run_command proot ke andar chalta hai, us me guest paths ($workspaceDir/...) istemal karo.
- Rootfs MINIMAL hai: python3, node, npm, git, curl, wget, gcc pehle se INSTALLED NAHI hain. Koi tool istemal karne se pehle `which <tool>` se check karo; na ho to `apt-get update && apt-get install -y <package>` se install karo (phone online hai).
- File tools aur run_command ek hi workspace dekhte hain — write_file se likhi file run_command se nazar aati hai, aur run_command se bani file read_file se parhi ja sakti hai.
''';

  /// Poora system prompt banata hai.
  static String buildSystemPrompt({
    required String agentIdentity,
    String? environment,
    String? projectMemory,
    String? userPreferences,
    String? currentGoal,
    String? designGuidance,
  }) {
    final b = StringBuffer();
    b.writeln(agentIdentity);
    b.writeln();
    if (environment != null && environment.isNotEmpty) {
      b.writeln(environment);
    }
    b.writeln(constitutionBlock);
    if (currentGoal != null && currentGoal.isNotEmpty) {
      b.writeln('[CURRENT GOAL]');
      b.writeln(currentGoal);
      b.writeln();
    }
    if (projectMemory != null && projectMemory.isNotEmpty) {
      b.writeln('[PROJECT MEMORY]');
      b.writeln(projectMemory);
      b.writeln();
    }
    if (userPreferences != null && userPreferences.isNotEmpty) {
      b.writeln('[USER PREFERENCES]');
      b.writeln(userPreferences);
      b.writeln();
    }
    if (designGuidance != null && designGuidance.isNotEmpty) {
      b.writeln('[DESIGN GUIDANCE]');
      b.writeln(designGuidance);
    }
    return b.toString();
  }

  /// Compaction ke baad ka system prompt: summary + constitution + goal.
  /// Purani history ka nichor rehta hai, rules wapas aa jate hain.
  static String compactedPrompt({
    required String summary,
    String? currentGoal,
  }) {
    final b = StringBuffer();
    b.writeln('[SESSION SUMMARY — pichli baat ka nichor]');
    b.writeln(summary);
    b.writeln();
    b.writeln(constitutionBlock);
    if (currentGoal != null && currentGoal.isNotEmpty) {
      b.writeln('[CURRENT GOAL — abhi bhi yehi hai]');
      b.writeln(currentGoal);
    }
    return b.toString();
  }
}
