import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'export_queue.dart';
import 'models.dart';

class AppStore {
  static const _settingsKey = 'resonia_settings_v2';
  static const _pidKey = 'resonia_pid_v2';
  static const _tidKey = 'resonia_tid_v2';
  static const _posterPidKey = 'resonia_poster_pid_v1';
  static const _exportSeqKey = 'resonia_export_seq_v1';

  static Future<Directory> projectsDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory('${docs.path}/resonia_projects');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<Directory> tracksDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory('${docs.path}/resonia_tracks');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<Directory> exportsDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory('${docs.path}/resonia_exports');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<AppSettings> loadSettings() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_settingsKey);
    if (raw == null || raw.isEmpty) return AppSettings();
    try {
      return AppSettings.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return AppSettings();
    }
  }

  static Future<void> saveSettings(AppSettings s) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_settingsKey, jsonEncode(s.toJson()));
  }

  static Future<({List<ProjectItem> projects, int pid, int tid})> loadProjects() async {
    final sp = await SharedPreferences.getInstance();
    final pid = sp.getInt(_pidKey) ?? 0;
    final tid = sp.getInt(_tidKey) ?? 0;
    final dir = await projectsDir();
    final file = File('${dir.path}/projects.json');
    if (!await file.exists()) return (projects: <ProjectItem>[], pid: pid, tid: tid);
    try {
      final list = jsonDecode(await file.readAsString()) as List<dynamic>;
      final items = list
          .map((e) => ProjectItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      items.sort((a, b) => b.id.compareTo(a.id));
      return (projects: items, pid: pid, tid: tid);
    } catch (_) {
      return (projects: <ProjectItem>[], pid: pid, tid: tid);
    }
  }

  static Future<void> saveProjects(List<ProjectItem> projects, int pid, int tid) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_pidKey, pid);
    await sp.setInt(_tidKey, tid);
    final dir = await projectsDir();
    final file = File('${dir.path}/projects.json');
    final tmp = File('${dir.path}/projects.json.tmp');
    await tmp.writeAsString(jsonEncode(projects.map((p) => p.toJson()).toList()), flush: true);
    await tmp.rename(file.path);
  }

  static Future<({List<PosterItem> posters, int posterPid})> loadPosters() async {
    final sp = await SharedPreferences.getInstance();
    final posterPid = sp.getInt(_posterPidKey) ?? 0;
    final dir = await projectsDir();
    final file = File('${dir.path}/posters.json');
    if (!await file.exists()) return (posters: <PosterItem>[], posterPid: posterPid);
    try {
      final list = jsonDecode(await file.readAsString()) as List<dynamic>;
      final items = list
          .map((e) => PosterItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      items.sort((a, b) => b.id.compareTo(a.id));
      return (posters: items, posterPid: posterPid);
    } catch (_) {
      return (posters: <PosterItem>[], posterPid: posterPid);
    }
  }

  static Future<void> savePosters(List<PosterItem> posters, int posterPid) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_posterPidKey, posterPid);
    final dir = await projectsDir();
    final file = File('${dir.path}/posters.json');
    final tmp = File('${dir.path}/posters.json.tmp');
    await tmp.writeAsString(jsonEncode(posters.map((p) => p.toJson()).toList()), flush: true);
    await tmp.rename(file.path);
  }

  static Future<({List<ExportJobItem> jobs, int seq})> loadExportQueue() async {
    final sp = await SharedPreferences.getInstance();
    var seq = sp.getInt(_exportSeqKey) ?? 0;
    final dir = await projectsDir();
    final file = File('${dir.path}/export_queue.json');
    if (!await file.exists()) return (jobs: <ExportJobItem>[], seq: seq);
    try {
      final list = jsonDecode(await file.readAsString()) as List<dynamic>;
      final items = list
          .map((e) => ExportJobItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      for (final j in items) {
        if (j.id > seq) seq = j.id;
      }
      return (jobs: items, seq: seq);
    } catch (_) {
      return (jobs: <ExportJobItem>[], seq: seq);
    }
  }

  static Future<void> saveExportQueue(List<ExportJobItem> jobs, int seq) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_exportSeqKey, seq);
    final dir = await projectsDir();
    final file = File('${dir.path}/export_queue.json');
    final tmp = File('${dir.path}/export_queue.json.tmp');
    await tmp.writeAsString(jsonEncode(jobs.map((j) => j.toJson()).toList()), flush: true);
    await tmp.rename(file.path);
  }

  static Future<int> computeProjectsDiskBytes() async {
    final pDir = await projectsDir();
    final tDir = await tracksDir();
    int total = 0;
    for (final d in [pDir, tDir]) {
      if (await d.exists()) {
        await for (final ent in d.list(recursive: true, followLinks: false)) {
          if (ent is File) {
            total += await ent.length();
          }
        }
      }
    }
    return total;
  }

  static Future<String> copyFileToProjectMedia(String srcPath, String prefix, String ext) async {
    final dir = await projectsDir();
    final dst = File('${dir.path}/${prefix}_${DateTime.now().microsecondsSinceEpoch}.$ext');
    await File(srcPath).copy(dst.path);
    return dst.path;
  }

  static Future<void> tryDeleteFile(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
