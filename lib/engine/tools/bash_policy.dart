/// Bash permission policy — khatarnak command pehchano, phir faisla.
///
/// ZCode se seekha tareeqa (code apna hai): har shell command ko
/// chalane se pehle teen darjon me rakho —
/// - [BashDecision.allow]: aam command, seedha chalao.
/// - [BashDecision.ask]: nuqsan mumkin hai (recursive delete, sudo,
///   force push...) — user ki approval ke baghair nahi.
/// - [BashDecision.deny]: tabahi pakki hai (root/home wipe, disk
///   format, fork bomb, download-pipe-to-shell) — kabhi nahi,
///   approval se bhi nahi.
///
/// shortcut: segment split quotes ke andar ke `;`/`|` ko bhi kaat
/// deta hai — galti hamesha sakhti ki taraf hoti hai (ask/deny),
/// narmi ki taraf nahi. Asal shell parser tab lagega jab ye
/// false-positive asal kaam rokne lage.
library;

enum BashDecision { allow, ask, deny }

class BashVerdict {
  final BashDecision decision;

  /// Model/user ko dikhane wali wajah (allow par khaali).
  final String reason;

  const BashVerdict(this.decision, [this.reason = '']);

  bool get isAllowed => decision == BashDecision.allow;
  bool get needsApproval => decision == BashDecision.ask;
  bool get isDenied => decision == BashDecision.deny;
}

const _allow = BashVerdict(BashDecision.allow);

/// Command ka verdict. Compound command (`a && b; c | d`) ka sab se
/// sakht segment jeetta hai — ek khatarnak hissa poori command ko
/// rokta hai, warna `ls && rm -rf /` nikal jata.
BashVerdict classifyCommand(String command) {
  final cmd = command.trim();
  if (cmd.isEmpty) return _allow;

  // Poori command par lagne wale patterns (pipe ke paar).
  if (RegExp(r':\s*\(\s*\)\s*\{').hasMatch(cmd)) {
    return const BashVerdict(BashDecision.deny, 'fork bomb');
  }
  if (RegExp(
    r'\b(curl|wget)\b[^|]*\|\s*(sudo\s+)?(ba|z|da)?sh\b',
  ).hasMatch(cmd)) {
    return const BashVerdict(
      BashDecision.deny,
      'internet se download karke seedha shell me chalana',
    );
  }

  var worst = _allow;
  for (final segment in cmd.split(RegExp(r'&&|\|\||[;|\n]'))) {
    final v = _classifySegment(segment.trim());
    if (v.decision.index > worst.decision.index) worst = v;
    if (worst.isDenied) return worst;
  }
  return worst;
}

/// Segment ke pehle lafz (program ka naam) — env assignments
/// (`FOO=1 cmd`) aur path (`/bin/rm`) hata kar.
String _program(String segment) {
  for (final token in segment.split(RegExp(r'\s+'))) {
    if (token.isEmpty) continue;
    if (RegExp(r'^[A-Za-z_][A-Za-z0-9_]*=').hasMatch(token)) continue;
    return token.split('/').last;
  }
  return '';
}

bool _hasFlag(String segment, String short, String long) {
  for (final token in segment.split(RegExp(r'\s+'))) {
    if (token == long) return true;
    if (token.startsWith('-') &&
        !token.startsWith('--') &&
        token.contains(short)) {
      return true;
    }
  }
  return false;
}

BashVerdict _classifySegment(String segment) {
  if (segment.isEmpty) return _allow;
  final program = _program(segment);
  final lower = segment.toLowerCase();

  BashVerdict deny(String why) => BashVerdict(BashDecision.deny, why);
  BashVerdict ask(String why) => BashVerdict(BashDecision.ask, why);

  // ---- Deny: tabahi pakki ----
  if (program.startsWith('mkfs')) return deny('disk format ($program)');
  if ({'shutdown', 'reboot', 'poweroff', 'halt'}.contains(program)) {
    return deny('machine band/restart ($program)');
  }
  if (program == 'dd' && RegExp(r'\bof=/dev/').hasMatch(segment)) {
    return deny('dd seedha device par likh raha hai');
  }
  if (RegExp(r'>\s*/dev/(sd|hd|vd|nvme|mmcblk)').hasMatch(segment)) {
    return deny('redirect seedha disk device par');
  }
  if (program == 'rm') {
    final recursive =
        _hasFlag(segment, 'r', '--recursive') ||
        _hasFlag(segment, 'R', '--recursive');
    final force = _hasFlag(segment, 'f', '--force');
    // Khatarnak target: root, home, cwd, parent, sab kuch.
    final targets = segment
        .split(RegExp(r'\s+'))
        .skip(1)
        .where((t) => !t.startsWith('-'))
        .toList();
    const deadly = {'/', '/*', '~', '~/', r'$HOME', r'${HOME}', '.', '..', '*'};
    if (targets.any((t) => deadly.contains(t) || t.startsWith('~/..'))) {
      return deny('rm ka target ${targets.join(' ')} hai — poora wipe');
    }
    if (recursive || force) {
      return ask(
        'recursive/force delete (rm ${recursive ? '-r' : ''}'
        '${force ? 'f' : ''})',
      );
    }
    return _allow;
  }
  if ((program == 'chmod' || program == 'chown') &&
      _hasFlag(segment, 'R', '--recursive') &&
      RegExp(r'\s/(\s|$)').hasMatch(segment)) {
    return deny('$program -R root par');
  }
  if (program == 'kill' && RegExp(r'\s-1(\s|$)').hasMatch(segment)) {
    return deny('kill -1 (saare process)');
  }

  // ---- Ask: nuqsan mumkin, approval chahiye ----
  if (program == 'sudo' || program == 'doas') {
    // sudo ke peeche wali command bhi check karo — sudo rm -rf /
    // sirf "ask" nahi, deny hai.
    final inner = segment.replaceFirst(RegExp(r'^\s*(sudo|doas)\s+'), '');
    final innerVerdict = _classifySegment(inner);
    if (innerVerdict.isDenied) return innerVerdict;
    return ask('sudo (admin haqooq)');
  }
  if (program == 'git') {
    if (RegExp(r'\bgit\s+push\b').hasMatch(lower)) {
      return ask(
        lower.contains('--force') || lower.contains(' -f')
            ? 'git force-push (history overwrite)'
            : 'git push (remote par likhna)',
      );
    }
    if (lower.contains('reset --hard')) return ask('git reset --hard');
    if (RegExp(r'\bgit\s+clean\s+-[a-z]*f').hasMatch(lower)) {
      return ask('git clean -f (untracked files delete)');
    }
    if (lower.contains('checkout -- .') || lower.contains('restore .')) {
      return ask('git se saari tabdeeliyan wapas');
    }
    return _allow;
  }
  if (program == 'find' &&
      (lower.contains('-delete') || lower.contains('-exec rm'))) {
    return ask('find se bulk delete');
  }
  if (program == 'xargs' && lower.contains('rm')) {
    return ask('xargs rm (bulk delete)');
  }
  if ({'kill', 'killall', 'pkill'}.contains(program)) {
    return ask('$program (process maarna)');
  }
  if (program == 'chmod' || program == 'chown') {
    if (_hasFlag(segment, 'R', '--recursive') || lower.contains('777')) {
      return ask('$program recursive/777');
    }
    return _allow;
  }
  if ({'apt', 'apt-get', 'dnf', 'yum', 'pacman'}.contains(program) &&
      RegExp(r'\b(install|remove|purge|upgrade)\b').hasMatch(lower)) {
    return ask('$program se system packages badalna');
  }
  if ((program == 'npm' || program == 'yarn' || program == 'pnpm') &&
      (lower.contains(' -g') || lower.contains('--global'))) {
    return ask('global package install');
  }
  if (program == 'pip' || program == 'pip3') {
    if (lower.contains('install') &&
        !lower.contains('--user') &&
        !lower.contains('venv') &&
        !lower.contains('-t ')) {
      return ask('pip install (system python)');
    }
    return _allow;
  }
  if (program == 'docker' && RegExp(r'\b(rm|rmi|prune)\b').hasMatch(lower)) {
    return ask('docker delete/prune');
  }
  if (program == 'kubectl' && lower.contains('delete')) {
    return ask('kubectl delete');
  }
  if ({'systemctl', 'service'}.contains(program) &&
      RegExp(r'\b(stop|restart|disable|mask)\b').hasMatch(lower)) {
    return ask('$program se service band/restart');
  }
  if (program == 'dd' || program == 'shred') {
    return ask('$program (raw disk/file wipe)');
  }
  if (RegExp(r'>\s*/(etc|usr|boot|sys)/').hasMatch(segment)) {
    return ask('system directory me likhna');
  }
  return _allow;
}
