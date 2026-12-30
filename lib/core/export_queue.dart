import 'models.dart';
import 'video_exporter.dart';

enum ExportJobStatus { queued, running, done, error, cancelled }

class ExportJobItem {
  final int id;
  final int projectId;
  final String projectName;
  final ProjectItem projectSnapshot;
  final int qualityK;
  final int fps;
  final bool landscape;
  final int createdAt;

  ExportJobStatus status;
  double progress;
  String statusText;
  ExportResultData? result;
  String? errorMessage;
  bool savedToDevice;
  String? savedUri;
  bool sharedToTikTok;
  int? sharedToTikTokAt;
  bool wasInterrupted;
  ExportController? controller;

  ExportJobItem({
    required this.id,
    required this.projectId,
    required this.projectName,
    required this.projectSnapshot,
    required this.qualityK,
    required this.fps,
    required this.landscape,
    required this.createdAt,
    this.status = ExportJobStatus.queued,
    this.progress = 0.0,
    this.statusText = 'Menunggu antrean…',
    this.result,
    this.errorMessage,
    this.savedToDevice = false,
    this.savedUri,
    this.sharedToTikTok = false,
    this.sharedToTikTokAt,
    this.wasInterrupted = false,
    this.controller,
  });

  bool get isActive => status == ExportJobStatus.queued || status == ExportJobStatus.running;

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectId': projectId,
        'projectName': projectName,
        'projectSnapshot': projectSnapshot.toJson(),
        'qualityK': qualityK,
        'fps': fps,
        'landscape': landscape,
        'createdAt': createdAt,
        'status': status.name,
        'progress': progress,
        'statusText': statusText,
        'result': result?.toJson(),
        'errorMessage': errorMessage,
        'savedToDevice': savedToDevice,
        'savedUri': savedUri,
        'sharedToTikTok': sharedToTikTok,
        'sharedToTikTokAt': sharedToTikTokAt,
        'wasInterrupted': wasInterrupted,
      };

  static ExportJobItem fromJson(Map<String, dynamic> j) {
    final rawStatus = (j['status'] as String?) ?? 'queued';
    final parsedStatus = ExportJobStatus.values.firstWhere(
      (e) => e.name == rawStatus,
      orElse: () => ExportJobStatus.queued,
    );
    return ExportJobItem(
      id: (j['id'] as num?)?.toInt() ?? 0,
      projectId: (j['projectId'] as num?)?.toInt() ?? 0,
      projectName: (j['projectName'] as String?) ?? 'Proyek',
      projectSnapshot: ProjectItem.fromJson(
        Map<String, dynamic>.from((j['projectSnapshot'] as Map?) ?? const {}),
      ),
      qualityK: (j['qualityK'] as num?)?.toInt() ?? 720,
      fps: (j['fps'] as num?)?.toInt() ?? 30,
      landscape: j['landscape'] == true,
      createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
      status: parsedStatus,
      progress: (j['progress'] as num?)?.toDouble() ?? 0.0,
      statusText: (j['statusText'] as String?) ?? 'Menunggu antrean…',
      result: j['result'] is Map
          ? ExportResultData.fromJson(Map<String, dynamic>.from(j['result'] as Map))
          : null,
      errorMessage: j['errorMessage'] as String?,
      savedToDevice: j['savedToDevice'] == true,
      savedUri: j['savedUri'] as String?,
      sharedToTikTok: j['sharedToTikTok'] == true,
      sharedToTikTokAt: (j['sharedToTikTokAt'] as num?)?.toInt(),
      wasInterrupted: j['wasInterrupted'] == true,
    );
  }
}
