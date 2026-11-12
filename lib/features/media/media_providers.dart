import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../services/secrets/secret_store.dart';
import '../../services/workspace_service.dart';

/// What a provider makes for videos.
enum MediaKind { image, video, voice, footage, render }

extension MediaKindLabel on MediaKind {
  String get label => switch (this) {
    MediaKind.image => 'Images',
    MediaKind.video => 'Video clips',
    MediaKind.voice => 'Voice',
    MediaKind.footage => 'Real footage',
    MediaKind.render => 'Render servers',
  };
}

/// One model a provider offers, with a plain note on cost or quality.
class MediaModel {
  final String id;
  final String label;
  final String note;
  final MediaKind kind;
  const MediaModel(this.id, this.label, this.note, {this.kind = MediaKind.image});
}

/// A company whose API makes pictures, clips, voices or gives footage.
/// Keys are saved as Secrets (env variables), so the video engine
/// (markvideo.py) reads the same names.
class MediaProvider {
  final String id;
  final String name;
  final String about;
  final Set<MediaKind> kinds;
  final List<String> secrets;
  final String keyUrl;
  final bool free;
  final List<MediaModel> models;

  /// Custom providers only: the OpenAI-compatible base URL.
  final String baseUrl;
  bool get isCustom => id.startsWith('custom:');

  /// The engine uses this provider today; false = key test only for now.
  final Set<MediaKind> engine;
  const MediaProvider({
    required this.id,
    required this.name,
    required this.about,
    required this.kinds,
    this.secrets = const [],
    this.keyUrl = '',
    this.free = false,
    this.models = const [],
    this.baseUrl = '',
    Set<MediaKind>? engine,
  }) : engine = engine ?? kinds;

  bool get needsKey => secrets.isNotEmpty;
  bool get connected => !needsKey || secrets.every((s) => SecretStore.instance.has(s));
  List<MediaModel> modelsFor(MediaKind k) => models.where((m) => m.kind == k).toList();
}

const kMediaProviders = <MediaProvider>[
  MediaProvider(
    id: 'cloudflare',
    name: 'Cloudflare Workers AI',
    about: 'FLUX and Leonardo pictures, Aura voice and Whisper timings. Free: 10,000 neurons a day.',
    kinds: {MediaKind.image, MediaKind.voice},
    secrets: ['CLOUDFLARE_API_TOKEN', 'CLOUDFLARE_ACCOUNT_ID'],
    keyUrl: 'https://dash.cloudflare.com/profile/api-tokens',
    free: true,
    models: [
      MediaModel('@cf/black-forest-labs/flux-2-klein-4b', 'FLUX.2 klein 4B', 'Cheapest, about 60 free pictures a day'),
      MediaModel('@cf/black-forest-labs/flux-2-klein-9b', 'FLUX.2 klein 9B', 'Better, about 7 free pictures a day'),
      MediaModel('@cf/black-forest-labs/flux-2-dev', 'FLUX.2 dev', 'Best FLUX, only 1 or 2 free a day'),
      MediaModel('@cf/leonardo/lucid-origin', 'Leonardo Lucid Origin', 'Great illustrations, about 2 free a day'),
      MediaModel('@cf/leonardo/phoenix-1.0', 'Leonardo Phoenix', 'Good with text in pictures, about 3 free a day'),
      MediaModel('aura-2-en', 'Deepgram Aura 2', 'English, free day covers about 4 minutes', kind: MediaKind.voice),
      MediaModel('melotts', 'MeloTTS', 'Very cheap, plain voice', kind: MediaKind.voice),
    ],
  ),
  MediaProvider(
    id: 'google',
    name: 'Google Gemini',
    about: 'Nano Banana and Imagen pictures, Gemini voices, Veo video.',
    kinds: {MediaKind.image, MediaKind.voice, MediaKind.video},
    engine: {MediaKind.image, MediaKind.voice},
    secrets: ['GEMINI_API_KEY'],
    keyUrl: 'https://aistudio.google.com/apikey',
    models: [
      MediaModel('gemini-2.5-flash-image', 'Nano Banana', 'Sharp, keeps characters the same'),
      MediaModel('imagen-4.0-generate-001', 'Imagen 4', 'Photo-like quality'),
      MediaModel('gemini-2.5-flash-preview-tts', 'Gemini voice', 'Many languages, natural', kind: MediaKind.voice),
      MediaModel('veo-3.0-fast-generate-001', 'Veo 3 fast', 'Short AI clips', kind: MediaKind.video),
    ],
  ),
  MediaProvider(
    id: 'openai',
    name: 'OpenAI',
    about: 'GPT Image pictures, natural voices and Whisper word timings.',
    kinds: {MediaKind.image, MediaKind.voice},
    secrets: ['OPENAI_API_KEY'],
    keyUrl: 'https://platform.openai.com/api-keys',
    models: [
      MediaModel('gpt-image-1-mini', 'GPT Image mini', 'Cheaper, good cartoons'),
      MediaModel('gpt-image-1', 'GPT Image', 'Best detail and text'),
      MediaModel('gpt-4o-mini-tts', 'GPT-4o mini TTS', 'Natural voice, any language', kind: MediaKind.voice),
    ],
  ),
  MediaProvider(
    id: 'together',
    name: 'Together AI',
    about: 'Fast, cheap FLUX pictures.',
    kinds: {MediaKind.image},
    secrets: ['TOGETHER_API_KEY'],
    keyUrl: 'https://api.together.ai/settings/api-keys',
    models: [
      MediaModel('black-forest-labs/FLUX.1-schnell', 'FLUX.1 schnell', 'Fast and cheap'),
      MediaModel('black-forest-labs/FLUX.1.1-pro', 'FLUX 1.1 pro', 'High quality'),
    ],
  ),
  MediaProvider(
    id: 'fal',
    name: 'fal.ai',
    about: 'Many image and video models (FLUX, Kling, Veo, Wan) on one key.',
    kinds: {MediaKind.image, MediaKind.video},
    engine: {MediaKind.image},
    secrets: ['FAL_KEY'],
    keyUrl: 'https://fal.ai/dashboard/keys',
    models: [
      MediaModel('fal-ai/flux/schnell', 'FLUX schnell', 'Fast and cheap'),
      MediaModel('fal-ai/flux-pro/v1.1', 'FLUX 1.1 pro', 'High quality'),
      MediaModel(
        'fal-ai/kling-video/v2.1/standard/text-to-video',
        'Kling 2.1',
        'AI video clips',
        kind: MediaKind.video,
      ),
    ],
  ),
  MediaProvider(
    id: 'replicate',
    name: 'Replicate',
    about: 'Thousands of open models for pictures and video.',
    kinds: {MediaKind.image, MediaKind.video},
    engine: {MediaKind.image},
    secrets: ['REPLICATE_API_TOKEN'],
    keyUrl: 'https://replicate.com/account/api-tokens',
    models: [
      MediaModel('black-forest-labs/flux-schnell', 'FLUX schnell', 'Fast and cheap'),
      MediaModel('black-forest-labs/flux-1.1-pro', 'FLUX 1.1 pro', 'High quality'),
    ],
  ),
  MediaProvider(
    id: 'stability',
    name: 'Stability AI',
    about: 'Stable Image Core and Ultra pictures.',
    kinds: {MediaKind.image},
    secrets: ['STABILITY_API_KEY'],
    keyUrl: 'https://platform.stability.ai/account/keys',
    models: [MediaModel('core', 'Stable Image Core', 'Good all-rounder')],
  ),
  MediaProvider(
    id: 'pollinations',
    name: 'Pollinations',
    about: 'Free pictures with no key. Can be slow or busy.',
    kinds: {MediaKind.image},
    free: true,
  ),
  MediaProvider(
    id: 'elevenlabs',
    name: 'ElevenLabs',
    about: 'The most natural voices, Urdu and Hindi too, with exact word timings.',
    kinds: {MediaKind.voice},
    secrets: ['ELEVENLABS_API_KEY'],
    keyUrl: 'https://elevenlabs.io/app/settings/api-keys',
    models: [
      MediaModel('eleven_multilingual_v2', 'Multilingual v2', 'Best quality, 29 languages', kind: MediaKind.voice),
      MediaModel('eleven_flash_v2_5', 'Flash v2.5', 'Half the price, fast', kind: MediaKind.voice),
    ],
  ),
  MediaProvider(
    id: 'edge',
    name: 'Microsoft Edge voices',
    about: 'Free voices in many languages, Urdu and Hindi included. No key.',
    kinds: {MediaKind.voice},
    free: true,
  ),
  MediaProvider(
    id: 'deepgram',
    name: 'Deepgram',
    about: 'Aura voices and fast speech timings.',
    kinds: {MediaKind.voice},
    engine: {},
    secrets: ['DEEPGRAM_API_KEY'],
    keyUrl: 'https://console.deepgram.com/',
  ),
  MediaProvider(
    id: 'runway',
    name: 'Runway',
    about: 'Gen-4 AI video clips from text or a picture.',
    kinds: {MediaKind.video},
    engine: {},
    secrets: ['RUNWAYML_API_SECRET'],
    keyUrl: 'https://dev.runwayml.com/',
  ),
  MediaProvider(
    id: 'luma',
    name: 'Luma AI',
    about: 'Dream Machine (Ray 2) AI video clips.',
    kinds: {MediaKind.video},
    engine: {},
    secrets: ['LUMAAI_API_KEY'],
    keyUrl: 'https://lumalabs.ai/dream-machine/api/keys',
  ),
  MediaProvider(
    id: 'pexels',
    name: 'Pexels',
    about: 'Free real stock videos and photos, free licence.',
    kinds: {MediaKind.footage},
    secrets: ['PEXELS_API_KEY'],
    keyUrl: 'https://www.pexels.com/api/new/',
    free: true,
  ),
  MediaProvider(
    id: 'pixabay',
    name: 'Pixabay',
    about: 'Free real stock videos and photos, free licence.',
    kinds: {MediaKind.footage},
    secrets: ['PIXABAY_API_KEY'],
    keyUrl: 'https://pixabay.com/api/docs/',
    free: true,
  ),
  MediaProvider(
    id: 'wikimedia',
    name: 'Wikimedia Commons and NASA',
    about: 'Free historical footage, maps and real photos of people, with credits. No key.',
    kinds: {MediaKind.footage},
    free: true,
  ),
];

/// Which provider and model to use first for each kind, in
/// `~/.mark/media.json` (read by markvideo.py).
class MediaPrefs extends ChangeNotifier {
  MediaPrefs._();
  static final instance = MediaPrefs._();
  static const guestPath = '/root/.mark/media.json';

  Map<String, dynamic> _data = {};
  bool _loaded = false;

  /// Providers the user added with a custom URL (OpenAI-compatible API).
  List<MediaProvider> get custom => [
    for (final c in (_data['custom'] as List? ?? const []).whereType<Map>())
      MediaProvider(
        id: 'custom:${c['id']}',
        name: '${c['name']}',
        about: '${Uri.tryParse('${c['base_url']}')?.host ?? c['base_url']} · custom',
        kinds: {MediaKind.values.firstWhere((k) => k.name == c['kind'], orElse: () => MediaKind.image)},
        secrets: ['${c['secret']}'],
        models: [
          if ('${c['model'] ?? ''}'.isNotEmpty)
            MediaModel(
              '${c['model']}',
              '${c['model']}',
              'Your model',
              kind: MediaKind.values.firstWhere((k) => k.name == c['kind'], orElse: () => MediaKind.image),
            ),
        ],
        baseUrl: '${c['base_url']}',
      ),
  ];

  /// Adds (or replaces) a custom provider; its key is saved as a Secret.
  Future<String> addCustom({
    required String name,
    required MediaKind kind,
    required String baseUrl,
    required String model,
    required String key,
  }) async {
    final slug = name.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    if (slug.isEmpty) throw 'Give it a name.';
    final url = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (!RegExp(r'^https?://').hasMatch(url)) throw 'The URL must start with https://';
    final secret = 'MEDIA_${slug.toUpperCase().replaceAll('-', '_')}_KEY';
    if (key.trim().isNotEmpty) await SecretStore.instance.save(secret, key.trim());
    final list = [
      for (final c in (_data['custom'] as List? ?? const []).whereType<Map>())
        if (c['id'] != slug) c,
      {'id': slug, 'name': name.trim(), 'kind': kind.name, 'base_url': url, 'model': model.trim(), 'secret': secret},
    ];
    _data['custom'] = list;
    await _write();
    return 'custom:$slug';
  }

  Future<void> removeCustom(MediaProvider p) async {
    final slug = p.id.replaceFirst('custom:', '');
    _data['custom'] = [
      for (final c in (_data['custom'] as List? ?? const []).whereType<Map>())
        if (c['id'] != slug) c,
    ];
    for (final k in MediaKind.values) {
      if (provider(k) == p.id) _data.remove(k.name);
    }
    for (final s in p.secrets) {
      await SecretStore.instance.delete(s);
    }
    await _write();
  }

  Future<void> _write() async {
    notifyListeners();
    try {
      final f = await _file();
      await f.parent.create(recursive: true);
      await f.writeAsString(const JsonEncoder.withIndent(' ').convert(_data));
    } catch (_) {}
  }

  String? provider(MediaKind k) => (_data[k.name] as Map?)?['provider'] as String?;
  String? model(MediaKind k) => (_data[k.name] as Map?)?['model'] as String?;

  Future<File> _file() async => File(await WorkspaceService.hostPath(guestPath));

  Future<void> load() async {
    if (_loaded) return;
    try {
      final f = await _file();
      if (await f.exists()) _data = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  Future<void> set(MediaKind k, String provider, {String? model}) async {
    _data[k.name] = {'provider': provider, if (model != null) 'model': model};
    await _write();
  }
}

/// Result of a key test, in plain words.
class KeyTest {
  final bool ok;
  final String message;
  const KeyTest(this.ok, this.message);
}

/// Calls one cheap read-only endpoint with the saved key (no picture is made,
/// nothing is charged) and says whether the key works.
Future<KeyTest> testProvider(MediaProvider p) async {
  String key(String n) => SecretStore.instance.valueOf(n) ?? '';
  if (p.needsKey && !p.connected) return const KeyTest(false, 'Add the key first.');
  Future<http.Response> get(String url, [Map<String, String>? h]) =>
      http.get(Uri.parse(url), headers: h).timeout(const Duration(seconds: 15));
  try {
    http.Response r;
    if (p.isCustom) {
      r = await get('${p.baseUrl}/models', {'Authorization': 'Bearer ${key(p.secrets.first)}'});
      if (r.statusCode == 404)
        return const KeyTest(true, 'Reachable (it has no model list, so the key is checked on first use).');
    } else {
      switch (p.id) {
        case 'cloudflare':
          final acc = key('CLOUDFLARE_ACCOUNT_ID');
          final h = {'Authorization': 'Bearer ${key('CLOUDFLARE_API_TOKEN')}'};
          r = await get('https://api.cloudflare.com/client/v4/accounts/$acc/ai/models/search?per_page=1', h);
        case 'google':
          r = await get(
            'https://generativelanguage.googleapis.com/v1beta/models?pageSize=1&key=${key('GEMINI_API_KEY')}',
          );
        case 'openai':
          r = await get('https://api.openai.com/v1/models', {'Authorization': 'Bearer ${key('OPENAI_API_KEY')}'});
        case 'together':
          r = await get('https://api.together.xyz/v1/models', {'Authorization': 'Bearer ${key('TOGETHER_API_KEY')}'});
        case 'fal':
          r = await get('https://api.fal.ai/v1/models?limit=1', {'Authorization': 'Key ${key('FAL_KEY')}'});
        case 'replicate':
          r = await get('https://api.replicate.com/v1/account', {
            'Authorization': 'Bearer ${key('REPLICATE_API_TOKEN')}',
          });
        case 'stability':
          r = await get('https://api.stability.ai/v1/user/account', {
            'Authorization': 'Bearer ${key('STABILITY_API_KEY')}',
          });
        case 'elevenlabs':
          r = await get('https://api.elevenlabs.io/v1/voices', {'xi-api-key': key('ELEVENLABS_API_KEY')});
        case 'deepgram':
          r = await get('https://api.deepgram.com/v1/projects', {'Authorization': 'Token ${key('DEEPGRAM_API_KEY')}'});
        case 'runway':
          r = await get('https://api.dev.runwayml.com/v1/organization', {
            'Authorization': 'Bearer ${key('RUNWAYML_API_SECRET')}',
            'X-Runway-Version': '2024-11-06',
          });
        case 'luma':
          r = await get('https://api.lumalabs.ai/dream-machine/v1/generations?limit=1', {
            'Authorization': 'Bearer ${key('LUMAAI_API_KEY')}',
          });
        case 'pexels':
          r = await get('https://api.pexels.com/v1/curated?per_page=1', {'Authorization': key('PEXELS_API_KEY')});
        case 'pixabay':
          r = await get('https://pixabay.com/api/?key=${key('PIXABAY_API_KEY')}&q=sea&per_page=3');
        case 'pollinations':
          r = await get('https://image.pollinations.ai/models');
        case 'edge':
          r = await get(
            'https://speech.platform.bing.com/consumer/speech/synthesize/readaloud/voices/list'
            '?trustedclienttoken=6A5AA1D4EAFF4E9FB37E23D68491D6F4',
          );
        case 'kaggle':
          r = await get('https://www.kaggle.com/api/v1/kernels/list?pageSize=1&mine=true', {
            'Authorization': 'Bearer ${key('KAGGLE_API_TOKEN')}',
          });
        case 'wikimedia':
          r = await get('https://commons.wikimedia.org/w/api.php?action=query&meta=siteinfo&format=json', {
            'User-Agent': 'MarkApp/1.0 (media test)',
          });
        default:
          return const KeyTest(false, 'No test for this provider yet.');
      }
    }
    if (r.statusCode >= 200 && r.statusCode < 300) {
      return KeyTest(true, p.needsKey ? 'Key works.' : 'Reachable.');
    }
    if (r.statusCode == 401 || r.statusCode == 403)
      return KeyTest(false, 'Key was refused (${r.statusCode}). Check it.');
    if (r.statusCode == 402) return const KeyTest(false, 'Out of credit or needs billing (402).');
    if (r.statusCode == 429) return const KeyTest(false, 'Busy or daily limit reached (429). Try later.');
    return KeyTest(false, 'Unexpected answer (${r.statusCode}).');
  } catch (e) {
    return const KeyTest(false, 'Could not reach it. Check the internet.');
  }
}
