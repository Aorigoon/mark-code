import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/engine/loop/strict_rules.dart';
import 'package:termoox/engine/providers/model_listing.dart';
import 'package:termoox/services/bootstrap_service.dart';
import 'package:termoox/services/proot_runner.dart';

void main() {
  group('Desktop environment (no Ubuntu/proot)', () {
    test('bootstrap desktop par host HOME deta hai, proot nahi', () async {
      if (Platform.isAndroid) return;
      final env = await BootstrapService.bootstrap();
      expect(env.isDesktop, isTrue);
      expect(env.prootPath, isEmpty);
      expect(env.homePath, Platform.environment['HOME']);
      expect(Directory('${env.homePath}/projects').existsSync(), isTrue);
    });

    test('guest /root path asal HOME me map hota hai', () {
      const env = LinuxEnvironment(
        prootPath: '',
        rootfsPath: '/home/tester',
        binDir: '',
        isDesktop: true,
      );
      expect(ProotRunner.hostPath(env, '/root/projects/app'),
          '/home/tester/projects/app');
      expect(ProotRunner.hostPath(env, '/root'), '/home/tester');
      expect(ProotRunner.hostPath(env, '/etc/hosts'), '/etc/hosts');
    });

    test('command asal shell se chalta hai', () async {
      if (Platform.isAndroid) return;
      final env = await BootstrapService.bootstrap();
      final r = await ProotRunner.run(env, 'echo mark-desktop-ok');
      expect(r.ok, isTrue);
      expect(r.output, contains('mark-desktop-ok'));
    });

    test('environment block desktop par proot nahi kehta', () {
      final block = Constitution.environmentBlock(
        workspaceDir: '/home/tester/projects',
        desktop: true,
      );
      expect(block, contains('desktop computer'));
      expect(block, isNot(contains('Android phone')));
    });
  });

  group('OpenRouter Free Router default', () {
    test('fallback list me pehla + saaf naam', () {
      final models = fallbackModels('openrouter');
      expect(models.keys.first, 'openrouter/free');
      expect((models['openrouter/free'] as Map)['name'],
          'OpenRouter Free Router');
    });
  });
}
