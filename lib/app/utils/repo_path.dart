import 'package:path/path.dart' as p;

/// We want to maintain a POSIX style path inside the library, even when
/// the app is running on Windows.
final _context = p.Context(style: p.Style.posix);

/// Path of an entry inside a repository.
///
/// It's a distinct type (rather than a plain `String`) so that it can't be
/// accidentally mixed with paths on the device, which use the platform
/// specific separator (`\` on Windows). Use [asString] only where a plain
/// string is needed, e.g. when calling the Ouisync bindings or showing the
/// path in the UI.
///
/// The path is always absolute and normalized (no trailing `/`, no `.` or `..`
/// segments), so two paths pointing to the same entry compare equal.
extension type const RepoPath._(String _value) implements Object {
  static const root = RepoPath._('/');

  factory RepoPath(String path) =>
      RepoPath._(_context.normalize(_context.join('/', path)));

  String asString() => _value;

  bool get isRoot => _value == root._value;

  RepoPath get parent => RepoPath._(_context.dirname(_value));

  /// Name of the entry (last segment), `/` for the root.
  String get name => _context.basename(_value);
  String get nameWithoutExtension => _context.basenameWithoutExtension(_value);
  String get extension => _context.extension(_value);

  /// Segments of the path, without the root.
  List<String> get segments => _context.split(_value).skip(1).toList();

  /// Appends a relative path (typically a single entry name) to this path.
  RepoPath join(String relative) => RepoPath(_context.join(_value, relative));

  /// Path of this entry on the device when the repository's root is at [root]
  /// (e.g. its mount point or a download folder), using the platform separator.
  String devicePathRelativeTo(String root) => p.joinAll([root, ...segments]);
}
