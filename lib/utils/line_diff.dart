enum DiffOp { same, add, remove }

class DiffLine {
  final DiffOp op;
  final String text;
  const DiffLine(this.op, this.text);
}

/// Line-level LCS diff. Inputs beyond [maxLines] are truncated to keep the
/// O(n*m) table small on phones.
List<DiffLine> lineDiff(String before, String after, {int maxLines = 600}) {
  final a = before.isEmpty ? <String>[] : before.split('\n');
  final b = after.isEmpty ? <String>[] : after.split('\n');
  if (a.length > maxLines) a.removeRange(maxLines, a.length);
  if (b.length > maxLines) b.removeRange(maxLines, b.length);
  final n = a.length, m = b.length;
  final lcs = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      lcs[i][j] = a[i] == b[j] ? lcs[i + 1][j + 1] + 1 : (lcs[i + 1][j] >= lcs[i][j + 1] ? lcs[i + 1][j] : lcs[i][j + 1]);
    }
  }
  final out = <DiffLine>[];
  var i = 0, j = 0;
  while (i < n && j < m) {
    if (a[i] == b[j]) {
      out.add(DiffLine(DiffOp.same, a[i]));
      i++;
      j++;
    } else if (lcs[i + 1][j] >= lcs[i][j + 1]) {
      out.add(DiffLine(DiffOp.remove, a[i++]));
    } else {
      out.add(DiffLine(DiffOp.add, b[j++]));
    }
  }
  while (i < n) {
    out.add(DiffLine(DiffOp.remove, a[i++]));
  }
  while (j < m) {
    out.add(DiffLine(DiffOp.add, b[j++]));
  }
  return out;
}
