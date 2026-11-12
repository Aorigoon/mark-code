/// File extension helpers for the project files page.
String fileExt(String name) {
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? '' : name.substring(dot + 1).toLowerCase();
}

const imageExts = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'};

bool isImageFile(String name) => imageExts.contains(fileExt(name));
