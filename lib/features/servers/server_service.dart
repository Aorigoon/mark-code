import '../../services/bootstrap_service.dart';
import '../../services/proot_runner.dart';
import 'server_store.dart';

/// Step shown while a server is being connected.
typedef ServerProgress = void Function(String step);

/// Connects a VPS over SSH from the phone's Linux environment. With a
/// password it is used once to put the app's key on the server; after that
/// everything (the AI, the terminal, checks) logs in with the key.
class ServerService {
  ServerService._();

  /// Installs ssh tools if needed and makes the app's key (once).
  static const _prepare = r'''
set -e
if ! command -v ssh >/dev/null 2>&1 || ! command -v sshpass >/dev/null 2>&1; then
  echo "@@step Installing SSH tools"
  export DEBIAN_FRONTEND=noninteractive
  (apt-get update -qq && apt-get install -y -qq openssh-client sshpass rsync) >/dev/null 2>&1 || \
    (apk add --no-cache openssh-client sshpass rsync >/dev/null 2>&1)
fi
mkdir -p ~/.ssh && chmod 700 ~/.ssh
[ -f ~/.ssh/mark_ed25519 ] || ssh-keygen -t ed25519 -N "" -C "mark-app" -f ~/.ssh/mark_ed25519 -q
''';

  /// One line of facts about the box, read after login.
  static const probe =
      r'''echo "@@os $( (. /etc/os-release 2>/dev/null && echo "$PRETTY_NAME") || uname -s)"; '''
      r'''echo "@@cpu $(nproc 2>/dev/null) cores"; '''
      r'''echo "@@ram $(free -h 2>/dev/null | awk '/^Mem/{print $2}')"; '''
      r'''echo "@@disk $(df -h / 2>/dev/null | awk 'NR==2{print $4" free of "$2}')"''';

  /// Adds [server]'s login. Give [password] or [privateKey] (a key the
  /// server already trusts). Returns the server with its facts filled in.
  static Future<ServerInfo> connect(
    ServerInfo server, {
    String? password,
    String? privateKey,
    ServerProgress? onStep,
  }) async {
    final env = await BootstrapService.bootstrap();
    onStep?.call('Preparing SSH');
    final script = connectScript(withKey: privateKey != null && privateKey.trim().isNotEmpty);
    String? os, cpu, ram, disk;
    final r = await ProotRunner.run(
      env,
      script,
      extraEnv: {
        'MARK_HOST': server.host,
        'MARK_PORT': '${server.port}',
        'MARK_USER': server.user,
        'MARK_PASS': password ?? '',
        'MARK_KEY': privateKey ?? '',
        'MARK_PROBE': probe,
      },
      timeout: const Duration(minutes: 4),
      onLine: (line) {
        if (line.startsWith('@@step ')) onStep?.call(line.substring(7));
        if (line.startsWith('@@os ')) os = line.substring(5).trim();
        if (line.startsWith('@@cpu ')) cpu = line.substring(6).trim();
        if (line.startsWith('@@ram ')) ram = line.substring(6).trim();
        if (line.startsWith('@@disk ')) disk = line.substring(7).trim();
      },
    );
    if (!r.ok || os == null) throw _explain(r.output);
    final done = server.copyWith(os: os, cpu: cpu, ram: ram, disk: disk, connected: true);
    await ServerStore.instance.upsert(done);
    return done;
  }

  /// The bash run in the Linux environment to add a server (env: MARK_*).
  static String connectScript({required bool withKey}) {
    final opts = '-o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 -o ServerAliveInterval=20 -p "\$MARK_PORT"';
    final target = '"\$MARK_USER@\$MARK_HOST"';
    const installKey =
        r'''"umask 077; mkdir -p ~/.ssh; touch ~/.ssh/authorized_keys; grep -qxF '$PUB' ~/.ssh/authorized_keys || echo '$PUB' >> ~/.ssh/authorized_keys"''';
    final String login;
    if (withKey) {
      // Use their key once to add ours, so every login uses one key.
      login = '''
printf '%s\\n' "\$MARK_KEY" > ~/.ssh/mark_import && chmod 600 ~/.ssh/mark_import
echo "@@step Logging in with your key"
PUB="\$(cat ~/.ssh/mark_ed25519.pub)"
ssh -i ~/.ssh/mark_import -o IdentitiesOnly=yes -o BatchMode=yes $opts $target $installKey
rm -f ~/.ssh/mark_import
''';
    } else {
      login = '''
echo "@@step Logging in"
PUB="\$(cat ~/.ssh/mark_ed25519.pub)"
SSHPASS="\$MARK_PASS" sshpass -e ssh -o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive $opts $target $installKey
''';
    }
    final check = '''
echo "@@step Checking the key"
ssh -i ~/.ssh/mark_ed25519 -o IdentitiesOnly=yes -o BatchMode=yes $opts $target "\$MARK_PROBE"
''';
    return '$_prepare$login$check';
  }

  /// Logs in with the key and refreshes the facts. False when it can't.
  static Future<ServerInfo> check(ServerInfo s) async {
    final env = await BootstrapService.bootstrap();
    await ServerStore.instance.syncToLinux();
    String? os, cpu, ram, disk;
    final r = await ProotRunner.run(
      env,
      'ssh -o BatchMode=yes ${s.alias} "\$MARK_PROBE"',
      extraEnv: {'MARK_PROBE': probe},
      timeout: const Duration(seconds: 40),
      onLine: (line) {
        if (line.startsWith('@@os ')) os = line.substring(5).trim();
        if (line.startsWith('@@cpu ')) cpu = line.substring(6).trim();
        if (line.startsWith('@@ram ')) ram = line.substring(6).trim();
        if (line.startsWith('@@disk ')) disk = line.substring(7).trim();
      },
    );
    final next = r.ok && os != null
        ? s.copyWith(os: os, cpu: cpu, ram: ram, disk: disk, connected: true)
        : s.copyWith(connected: false);
    await ServerStore.instance.upsert(next);
    return next;
  }

  /// Runs one command on the server, streaming its output.
  static Future<ProotResult> run(ServerInfo s, String command, {void Function(String)? onLine}) async {
    final env = await BootstrapService.bootstrap();
    return ProotRunner.run(
      env,
      'timeout -k 5 300 ssh -o BatchMode=yes ${s.alias} "\$MARK_CMD" 2>&1',
      extraEnv: {'MARK_CMD': command},
      onLine: onLine,
      timeout: const Duration(minutes: 6),
    );
  }

  static String _explain(String out) {
    final o = out.toLowerCase();
    if (o.contains('permission denied')) return 'The server did not accept this login. Check the username and password.';
    if (o.contains('connection refused')) return 'The server refused the connection. Is SSH on this port?';
    if (o.contains('timed out') || o.contains('no route')) return 'Could not reach the server. Check the IP address.';
    if (o.contains('could not resolve')) return 'This address was not found. Check the IP or host name.';
    if (o.contains('unable to locate') || o.contains('sshpass: not found')) return 'Could not install SSH tools. Check the internet.';
    final last = out.trim().split('\n').where((l) => !l.startsWith('@@')).lastOrNull;
    return last == null || last.isEmpty ? 'Could not connect.' : last;
  }
}
