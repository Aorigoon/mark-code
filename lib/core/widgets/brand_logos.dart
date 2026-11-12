/// Bundled brand marks (assets/logos/*.png, from Simple Icons, CC0).
/// Returns null when no image is bundled, so callers fall back to a letter tile.
String? brandLogo(String id) {
  const map = {
    'openai': 'openai',
    'anthropic': 'anthropic',
    'google': 'googlegemini',
    'google-vertex': 'googlegemini',
    'gemini': 'googlegemini',
    'mistral': 'mistralai',
    'openrouter': 'openrouter',
    'deepseek': 'deepseek',
    'perplexity': 'perplexity',
    'vercel': 'vercel',
    'netlify': 'netlify',
    'github': 'github',
    'github-copilot': 'github',
    'github-models': 'github',
    'cloudflare': 'cloudflare',
    'cloudflare-workers-ai': 'cloudflare',
    'supabase': 'supabase',
  };
  final name = map[id];
  return name == null ? null : 'assets/logos/$name.png';
}
