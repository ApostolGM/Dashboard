import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// Central location for files owned by Vibe Desc.
///
/// On Windows development runs, data lives in the project root so
/// `flutter clean` does not remove it. In a portable Windows build, data
/// lives beside the executable. Android and other platforms keep their
/// platform-appropriate application documents directory.
class AppStorage {
  static const String dataFolderName = 'VibeDescData';

  static Future<Directory> rootDirectory() async {
    if (Platform.isWindows) {
      final current = Directory.current.absolute;
      final pubspec = File(
        '${current.path}${Platform.pathSeparator}pubspec.yaml',
      );

      if (await pubspec.exists()) {
        final contents = await pubspec.readAsString();
        if (RegExp(
          r'^name:\s*board_planner\s*$',
          multiLine: true,
        ).hasMatch(contents)) {
          return Directory(
            '${current.path}${Platform.pathSeparator}$dataFolderName',
          );
        }
      }

      final executableDirectory = File(Platform.resolvedExecutable).parent;
      return Directory(
        '${executableDirectory.path}${Platform.pathSeparator}$dataFolderName',
      );
    }

    return getApplicationDocumentsDirectory();
  }

  static Future<Directory> ensureRootDirectory() async {
    final directory = await rootDirectory();
    await directory.create(recursive: true);
    return directory;
  }

  static Future<Directory> cacheDirectory(String name) async {
    final root = await ensureRootDirectory();
    final directory = Directory(
      '${root.path}${Platform.pathSeparator}cache'
      '${Platform.pathSeparator}$name',
    );
    await directory.create(recursive: true);
    return directory;
  }
}
