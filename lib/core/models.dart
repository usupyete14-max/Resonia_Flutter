import 'dart:typed_data';

class TrackMedia {
  final int id;
  final String name;
  final String tag;
  final String wavPath;
  final double duration;
  final int sampleRate;
  final int channels;
  Float32List? peaksCache;
  int peaksCacheWidth = 0;

  TrackMedia({
    required this.id,
    required this.name,
    required this.tag,
    required this.wavPath,
    required this.duration,
    required this.sampleRate,
    required this.channels,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'tag': tag,
        'wavPath': wavPath,
        'duration': duration,
        'sampleRate': sampleRate,
        'channels': channels,
      };

  static TrackMedia fromJson(Map<String, dynamic> j) => TrackMedia(
        id: (j['id'] as num?)?.toInt() ?? 0,
        name: (j['name'] as String?) ?? 'Audio',
        tag: (j['tag'] as String?) ?? 'Proyek',
        wavPath: (j['wavPath'] as String?) ?? '',
        duration: (j['duration'] as num?)?.toDouble() ?? 0.0,
        sampleRate: (j['sampleRate'] as num?)?.toInt() ?? 44100,
        channels: (j['channels'] as num?)?.toInt() ?? 2,
      );
}

class AudioFx {
  double tempo;
  bool lockPitch;
  int pitch;
  int eqB;
  int eqM;
  int eqT;
  int fxRev;
  int fxEcho;
  bool kOn;
  int kAmt;
  bool kBass;
  int gain;
  double fadeI;
  double fadeO;
  bool norm;

  AudioFx({
    this.tempo = 100,
    this.lockPitch = true,
    this.pitch = 0,
    this.eqB = 0,
    this.eqM = 0,
    this.eqT = 0,
    this.fxRev = 0,
    this.fxEcho = 0,
    this.kOn = false,
    this.kAmt = 100,
    this.kBass = true,
    this.gain = 100,
    this.fadeI = 0,
    this.fadeO = 0,
    this.norm = false,
  });

  AudioFx copy() => AudioFx(
        tempo: tempo,
        lockPitch: lockPitch,
        pitch: pitch,
        eqB: eqB,
        eqM: eqM,
        eqT: eqT,
        fxRev: fxRev,
        fxEcho: fxEcho,
        kOn: kOn,
        kAmt: kAmt,
        kBass: kBass,
        gain: gain,
        fadeI: fadeI,
        fadeO: fadeO,
        norm: norm,
      );

  Map<String, dynamic> toJson() => {
        'tempo': tempo,
        'lockPitch': lockPitch,
        'pitch': pitch,
        'eqB': eqB,
        'eqM': eqM,
        'eqT': eqT,
        'fxRev': fxRev,
        'fxEcho': fxEcho,
        'kOn': kOn,
        'kAmt': kAmt,
        'kBass': kBass,
        'gain': gain,
        'fadeI': fadeI,
        'fadeO': fadeO,
        'norm': norm,
      };

  static AudioFx fromJson(Map<String, dynamic>? j) {
    if (j == null) return AudioFx();
    return AudioFx(
      tempo: (j['tempo'] as num?)?.toDouble() ?? 100,
      lockPitch: j['lockPitch'] != false,
      pitch: (j['pitch'] as num?)?.toInt() ?? 0,
      eqB: (j['eqB'] as num?)?.toInt() ?? 0,
      eqM: (j['eqM'] as num?)?.toInt() ?? 0,
      eqT: (j['eqT'] as num?)?.toInt() ?? 0,
      fxRev: (j['fxRev'] as num?)?.toInt() ?? 0,
      fxEcho: (j['fxEcho'] as num?)?.toInt() ?? 0,
      kOn: j['kOn'] == true,
      kAmt: (j['kAmt'] as num?)?.toInt() ?? 100,
      kBass: j['kBass'] != false,
      gain: (j['gain'] as num?)?.toInt() ?? 100,
      fadeI: (j['fadeI'] as num?)?.toDouble() ?? 0,
      fadeO: (j['fadeO'] as num?)?.toDouble() ?? 0,
      norm: j['norm'] == true,
    );
  }
}

class BgCrop {
  double z;
  double x;
  double y;

  BgCrop({this.z = 1.0, this.x = 0.5, this.y = 0.5});

  BgCrop copy() => BgCrop(z: z, x: x, y: y);

  Map<String, dynamic> toJson() => {'z': z, 'x': x, 'y': y};

  static BgCrop? fromJson(Map<String, dynamic>? j) {
    if (j == null) return null;
    return BgCrop(
      z: (j['z'] as num?)?.toDouble() ?? 1.0,
      x: (j['x'] as num?)?.toDouble() ?? 0.5,
      y: (j['y'] as num?)?.toDouble() ?? 0.5,
    );
  }
}

class LyricLine {
  double start;
  double end;
  String text;

  LyricLine({
    required this.start,
    required this.end,
    required this.text,
  });

  LyricLine copy() => LyricLine(start: start, end: end, text: text);

  Map<String, dynamic> toJson() => {
        'start': start,
        'end': end,
        'text': text,
      };

  static LyricLine fromJson(Map<String, dynamic> j) => LyricLine(
        start: (j['start'] as num?)?.toDouble() ?? 0.0,
        end: (j['end'] as num?)?.toDouble() ?? 3.0,
        text: (j['text'] as String?) ?? '',
      );
}

class ProjectItem {
  final int id;
  String name;
  int created;
  int updated;
  String title;
  String artist;
  bool tEdited;
  TrackMedia? src;
  TrackMedia? out;
  AudioFx? fx;
  String style; // 'glass' | 'flat'
  String tpl; // 'classic' | 'wide' | 'control' | 'showcase' | 'drip'
  bool landscape;
  double vidFadeIn;
  double vidFadeOut;
  double cardZoomIn;
  double cardZoomOut;
  bool beat;
  double beatAmt;
  double? barH;
  bool sway;
  double swayAmt;
  double? cutS;
  double? cutE;
  String? coverPath;
  String coverMode; // 'image' | 'live' | 'video'
  String? coverVidPath;
  String? coverVidName;
  BgCrop? coverCrop;
  String coverTransition; // 'fade' | 'zoom' | 'slide' | 'flash' | 'none'
  double coverGlare; // 0.0..1.0
  bool coverRimGlow; // thin rotating light border around cover
  int coverRimColor; // ARGB color int
  bool waterReflect;
  String particleType; // 'none' | 'snow' | 'bubbles' | 'stars' | 'hearts' | 'leaves' | 'sparks' | 'bokeh' | 'notes' | 'petals'
  double particleAmt; // 0.1..1.0
  bool particleBass;
  String particleDir; // 'up' | 'down' | 'left' | 'right' | 'diagonal' | 'spread'
  bool lyricsOn;
  String lyricsAnim; // 'fade' | 'slide_up' | 'typing' | 'pop' | 'karaoke'
  double lyricsOffsetX; // -0.5..0.5
  double lyricsOffsetY; // -0.5..0.5
  double lyricsScale; // 0.6..1.8
  int lyricsColor; // ARGB int
  List<LyricLine> lyrics;
  int bg;
  double zoom;
  double cardX;
  double cardY;
  double vizX;
  double vizY;
  double blur;
  BgCrop? bgCrop;
  String? bgVidPath;
  String? bgVidName;

  ProjectItem({
    required this.id,
    required this.name,
    required this.created,
    required this.updated,
    this.title = 'Judul lagu',
    this.artist = 'Resonia',
    this.tEdited = false,
    this.src,
    this.out,
    this.fx,
    this.style = 'glass',
    this.tpl = 'classic',
    this.landscape = false,
    this.vidFadeIn = 0.0,
    this.vidFadeOut = 0.0,
    this.cardZoomIn = 0.0,
    this.cardZoomOut = 0.0,
    this.beat = false,
    this.beatAmt = 0.7,
    this.barH,
    this.sway = false,
    this.swayAmt = 0.5,
    this.cutS,
    this.cutE,
    this.coverPath,
    this.coverMode = 'image',
    this.coverVidPath,
    this.coverVidName,
    this.coverCrop,
    this.coverTransition = 'fade',
    this.coverGlare = 0.0,
    this.coverRimGlow = false,
    this.coverRimColor = 0xFFFFFFFF,
    this.waterReflect = true,
    this.particleType = 'none',
    this.particleAmt = 0.6,
    this.particleBass = false,
    this.particleDir = 'down',
    this.lyricsOn = false,
    this.lyricsAnim = 'karaoke',
    this.lyricsOffsetX = 0.0,
    this.lyricsOffsetY = 0.0,
    this.lyricsScale = 1.0,
    this.lyricsColor = 0xFFFFFFFF,
    List<LyricLine>? lyrics,
    this.bg = 0,
    this.zoom = 0.88,
    this.cardX = 0.0,
    this.cardY = 0.0,
    this.vizX = 0.0,
    this.vizY = 0.0,
    this.blur = 34,
    this.bgCrop,
    this.bgVidPath,
    this.bgVidName,
  }) : lyrics = lyrics ?? [];

  TrackMedia? get activeTrack => out ?? src;

  double get defaultBarH => (tpl == 'wide' || tpl == 'control' || tpl == 'drip' || tpl == 'cassette' || tpl == 'neon' || tpl == 'polaroid') ? 8 : 10;
  double get effectiveBarH => barH ?? defaultBarH;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'created': created,
        'updated': updated,
        'title': title,
        'artist': artist,
        'tEdited': tEdited,
        'src': src?.toJson(),
        'out': out?.toJson(),
        'fx': fx?.toJson(),
        'style': style,
        'tpl': tpl,
        'landscape': landscape,
        'vidFadeIn': vidFadeIn,
        'vidFadeOut': vidFadeOut,
        'cardZoomIn': cardZoomIn,
        'cardZoomOut': cardZoomOut,
        'beat': beat,
        'beatAmt': beatAmt,
        'barH': barH,
        'sway': sway,
        'swayAmt': swayAmt,
        'cutS': cutS,
        'cutE': cutE,
        'coverPath': coverPath,
        'coverMode': coverMode,
        'coverVidPath': coverVidPath,
        'coverVidName': coverVidName,
        'coverCrop': coverCrop?.toJson(),
        'coverTransition': coverTransition,
        'coverGlare': coverGlare,
        'coverRimGlow': coverRimGlow,
        'coverRimColor': coverRimColor,
        'waterReflect': waterReflect,
        'particleType': particleType,
        'particleAmt': particleAmt,
        'particleBass': particleBass,
        'particleDir': particleDir,
        'lyricsOn': lyricsOn,
        'lyricsAnim': lyricsAnim,
        'lyricsOffsetX': lyricsOffsetX,
        'lyricsOffsetY': lyricsOffsetY,
        'lyricsScale': lyricsScale,
        'lyricsColor': lyricsColor,
        'lyrics': lyrics.map((l) => l.toJson()).toList(),
        'bg': bg,
        'zoom': zoom,
        'cardX': cardX,
        'cardY': cardY,
        'vizX': vizX,
        'vizY': vizY,
        'blur': blur,
        'bgCrop': bgCrop?.toJson(),
        'bgVidPath': bgVidPath,
        'bgVidName': bgVidName,
      };

  static ProjectItem fromJson(Map<String, dynamic> j) {
    final tpl = (j['tpl'] as String?) ?? 'classic';
    return ProjectItem(
      id: (j['id'] as num?)?.toInt() ?? 1,
      name: (j['name'] as String?) ?? 'Proyek',
      created: (j['created'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
      updated: (j['updated'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
      title: (j['title'] as String?) ?? 'Judul lagu',
      artist: (j['artist'] as String?) ?? 'Resonia',
      tEdited: j['tEdited'] == true,
      src: j['src'] != null ? TrackMedia.fromJson(Map<String, dynamic>.from(j['src'] as Map)) : null,
      out: j['out'] != null ? TrackMedia.fromJson(Map<String, dynamic>.from(j['out'] as Map)) : null,
      fx: j['fx'] != null ? AudioFx.fromJson(Map<String, dynamic>.from(j['fx'] as Map)) : null,
      style: (j['style'] as String?) ?? 'glass',
      tpl: tpl,
      landscape: j['landscape'] == true,
      vidFadeIn: (j['vidFadeIn'] as num?)?.toDouble() ?? 0.0,
      vidFadeOut: (j['vidFadeOut'] as num?)?.toDouble() ?? 0.0,
      cardZoomIn: (j['cardZoomIn'] as num?)?.toDouble() ?? 0.0,
      cardZoomOut: (j['cardZoomOut'] as num?)?.toDouble() ?? 0.0,
      beat: j['beat'] == true,
      beatAmt: (j['beatAmt'] as num?)?.toDouble() ?? 0.7,
      barH: (j['barH'] as num?)?.toDouble(),
      sway: j['sway'] == true,
      swayAmt: (j['swayAmt'] as num?)?.toDouble() ?? 0.5,
      cutS: (j['cutS'] as num?)?.toDouble(),
      cutE: (j['cutE'] as num?)?.toDouble(),
      coverPath: j['coverPath'] as String?,
      coverMode: (j['coverMode'] as String?) ?? 'image',
      coverVidPath: j['coverVidPath'] as String?,
      coverVidName: j['coverVidName'] as String?,
      coverCrop: j['coverCrop'] != null ? BgCrop.fromJson(Map<String, dynamic>.from(j['coverCrop'] as Map)) : null,
      coverTransition: (j['coverTransition'] as String?) ?? 'fade',
      coverGlare: (j['coverGlare'] as num?)?.toDouble() ?? 0.0,
      coverRimGlow: j['coverRimGlow'] == true,
      coverRimColor: (j['coverRimColor'] as num?)?.toInt() ?? 0xFFFFFFFF,
      waterReflect: j['waterReflect'] != false,
      particleType: (j['particleType'] as String?) ?? 'none',
      particleAmt: (j['particleAmt'] as num?)?.toDouble() ?? 0.6,
      particleBass: j['particleBass'] == true,
      particleDir: (j['particleDir'] as String?) ?? 'down',
      lyricsOn: j['lyricsOn'] == true,
      lyricsAnim: (j['lyricsAnim'] as String?) ?? 'karaoke',
      lyricsOffsetX: (j['lyricsOffsetX'] as num?)?.toDouble() ?? 0.0,
      lyricsOffsetY: (j['lyricsOffsetY'] as num?)?.toDouble() ?? 0.0,
      lyricsScale: (j['lyricsScale'] as num?)?.toDouble() ?? 1.0,
      lyricsColor: (j['lyricsColor'] as num?)?.toInt() ?? 0xFFFFFFFF,
      lyrics: (j['lyrics'] as List<dynamic>?)
          ?.map((e) => LyricLine.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      bg: (j['bg'] as num?)?.toInt() ?? 0,
      zoom: (j['zoom'] as num?)?.toDouble() ?? (tpl == 'wide' || tpl == 'showcase' ? 1.0 : 0.88),
      cardX: (j['cardX'] as num?)?.toDouble() ?? 0.0,
      cardY: (j['cardY'] as num?)?.toDouble() ?? 0.0,
      vizX: (j['vizX'] as num?)?.toDouble() ?? 0.0,
      vizY: (j['vizY'] as num?)?.toDouble() ?? 0.0,
      blur: (j['blur'] as num?)?.toDouble() ?? 34,
      bgCrop: j['bgCrop'] != null ? BgCrop.fromJson(Map<String, dynamic>.from(j['bgCrop'] as Map)) : null,
      bgVidPath: j['bgVidPath'] as String?,
      bgVidName: j['bgVidName'] as String?,
    );
  }
}

class PosterCardData {
  String title;
  String artist;
  String? coverPath;

  PosterCardData({
    required this.title,
    required this.artist,
    this.coverPath,
  });

  PosterCardData copy() => PosterCardData(title: title, artist: artist, coverPath: coverPath);

  Map<String, dynamic> toJson() => {
        'title': title,
        'artist': artist,
        'coverPath': coverPath,
      };

  static PosterCardData fromJson(Map<String, dynamic> j) => PosterCardData(
        title: (j['title'] as String?) ?? 'Judul Lagu',
        artist: (j['artist'] as String?) ?? 'Resonia',
        coverPath: j['coverPath'] as String?,
      );
}

class PosterStickerItem {
  final int id;
  String type; // 'vinyl' | 'wave' | 'note' | 'heart' | 'star' | 'live' | 'fire' | 'crown' | 'headphones' | 'tape' | 'text' | 'sp' | 'ytm' | 'apple' | 'tiktok' | 'ig' | 'sc' | 'medsos'
  String label;
  double x; // 0.05..0.95
  double y; // 0.05..0.95
  double scale; // 0.5..2.2

  PosterStickerItem({
    required this.id,
    required this.type,
    this.label = 'Sedang Diputar',
    this.x = 0.5,
    this.y = 0.14,
    this.scale = 1.0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'label': label,
        'x': x,
        'y': y,
        'scale': scale,
      };

  static PosterStickerItem fromJson(Map<String, dynamic> j) => PosterStickerItem(
        id: (j['id'] as num?)?.toInt() ?? 1,
        type: (j['type'] as String?) ?? 'note',
        label: (j['label'] as String?) ?? 'Sedang Diputar',
        x: (j['x'] as num?)?.toDouble() ?? 0.5,
        y: (j['y'] as num?)?.toDouble() ?? 0.14,
        scale: (j['scale'] as num?)?.toDouble() ?? 1.0,
      );
}

class PosterTextItem {
  final int id;
  String text;
  double x; // 0.05..0.95
  double y; // 0.05..0.95
  double scale; // 0.5..2.5
  String style; // 'clean' | 'pill' | 'outline' | 'neon' | 'bold'
  String colorHex; // '#FFFFFF'

  PosterTextItem({
    required this.id,
    required this.text,
    this.x = 0.5,
    this.y = 0.22,
    this.scale = 1.0,
    this.style = 'clean',
    this.colorHex = '#FFFFFF',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'x': x,
        'y': y,
        'scale': scale,
        'style': style,
        'colorHex': colorHex,
      };

  static PosterTextItem fromJson(Map<String, dynamic> j) => PosterTextItem(
        id: (j['id'] as num?)?.toInt() ?? 1,
        text: (j['text'] as String?) ?? 'Teks Baru',
        x: (j['x'] as num?)?.toDouble() ?? 0.5,
        y: (j['y'] as num?)?.toDouble() ?? 0.22,
        scale: (j['scale'] as num?)?.toDouble() ?? 1.0,
        style: (j['style'] as String?) ?? 'clean',
        colorHex: (j['colorHex'] as String?) ?? '#FFFFFF',
      );
}

class PosterItem {
  final int id;
  String name;
  int created;
  int updated;

  // Aspect ratio & seed
  String ratio; // '9:16' | '4:5' | '1:1' | '16:9'
  int seed;

  // Latar
  String bgMode; // 'cover_fog' | 'solid_dark' | 'gradient' | 'cover_tone' | 'photo' | 'video'
  String? bgPhotoPath;
  String? bgVideoPath;

  // Susun
  String preset; // 'acak' | 'konser' | 'kamar' | 'hujan' | 'kota' | 'senja' | 'galeri'
  String layout; // 'utama' | 'kisi' | 'rak' | 'menara' | 'lingkar' | 'korsel'

  // Kaca
  String glassType; // 'es' | 'bening' | 'asap' | 'neon'
  double frost; // 0..100
  double darkness; // 0..100
  double gloss; // 0..100
  double coverTint; // 0..100
  double borderWidth; // 0..24
  double cornerRadius; // 0..72
  double lensMm; // 24..85
  double bgBlur; // 0..100

  // Cahaya
  double lightX; // 0..1
  double lightY; // 0..1
  double lightSpread; // 0..100
  double shadowDark; // 0..100
  double highlight; // 0..100
  double glowEdge; // 0..100
  double floorReflect; // 0..100
  String lightColor; // 'auto' | '#RRGGBB'
  String shadowTone; // 'tinta' | 'kuning' | 'senja' | 'sampul'

  // Film
  String filmGrade; // 'alami' | 'jam_emas' | 'jam_biru' | 'cerah' | 'pudar' | 'bw'
  double bloom; // Pendar 0..100
  double shine; // Kilau 0..100
  double flare; // Suar lensa 0..100
  double grain; // Butiran 0..100
  double vignette; // Tepi gelap 0..100

  // Teks & Stiker
  String title;
  String artist;
  String watermark;
  bool showControls;
  double textScale;
  String sticker; // 'none' | 'vinyl' | 'wave' | 'note' | 'heart' | 'star' | 'live'
  String stickerLabel;

  // Lagu & Kartu & Subjek tanpa latar & Musik Ekspor
  TrackMedia? src;
  TrackMedia? out;
  double? musicCutS;
  double? musicCutE;
  double musicVol;
  double musicFadeIn;
  double musicFadeOut;
  String? coverPath;
  String? subjectPhotoPath; // transparent cutout PNG when choosing "Foto Biasa"
  double subjectScale; // 0.4..1.8
  double subjectX; // -0.35..0.35
  double subjectY; // -0.30..0.40
  bool subjectOnTop; // true = foreground overlay in front of cards
  String animStyle; // 'diam' | 'mengambang' | 'ayun' | 'napas' | 'putar' | 'gelombang'
  double animSpeed; // 0.3..2.0
  List<PosterCardData> cards;
  List<PosterStickerItem> stickers;
  List<PosterTextItem> texts;

  TrackMedia? get activeTrack => out ?? src;

  PosterItem({
    required this.id,
    required this.name,
    required this.created,
    required this.updated,
    this.ratio = '9:16',
    this.seed = 7,
    this.bgMode = 'cover_fog',
    this.bgPhotoPath,
    this.bgVideoPath,
    this.preset = 'kamar',
    this.layout = 'utama',
    this.glassType = 'es',
    this.frost = 83,
    this.darkness = 25,
    this.gloss = 50,
    this.coverTint = 13,
    this.borderWidth = 12,
    this.cornerRadius = 51,
    this.lensMm = 50,
    this.bgBlur = 24,
    this.lightX = 0.78,
    this.lightY = 0.25,
    this.lightSpread = 60,
    this.shadowDark = 50,
    this.highlight = 20,
    this.glowEdge = 33,
    this.floorReflect = 50,
    this.lightColor = 'auto',
    this.shadowTone = 'kuning',
    this.filmGrade = 'pudar',
    this.bloom = 17,
    this.shine = 17,
    this.flare = 0,
    this.grain = 25,
    this.vignette = 33,
    this.title = 'Judul Lagu Pilihan',
    this.artist = 'Resonia',
    this.watermark = 'Resonia',
    this.showControls = true,
    this.textScale = 1.0,
    this.sticker = 'none',
    this.stickerLabel = 'Sedang Diputar',
    this.src,
    this.out,
    this.musicCutS,
    this.musicCutE,
    this.musicVol = 1.0,
    this.musicFadeIn = 0.0,
    this.musicFadeOut = 0.0,
    this.coverPath,
    this.subjectPhotoPath,
    this.subjectScale = 1.0,
    this.subjectX = 0.0,
    this.subjectY = 0.05,
    this.subjectOnTop = true,
    this.animStyle = 'mengambang',
    this.animSpeed = 1.0,
    List<PosterCardData>? cards,
    List<PosterStickerItem>? stickers,
    List<PosterTextItem>? texts,
  })  : cards = cards ?? _defaultCards(title, artist),
        stickers = stickers ?? [],
        texts = texts ?? [];

  static List<PosterCardData> _defaultCards(String title, String artist) => [
        PosterCardData(title: title, artist: artist),
        PosterCardData(title: 'Malam & Melodi', artist: artist),
        PosterCardData(title: 'Echoes of Us', artist: artist),
        PosterCardData(title: 'Lofi Jam 02:00', artist: artist),
        PosterCardData(title: 'Kamar Sepi', artist: artist),
        PosterCardData(title: 'Kenangan Lama', artist: artist),
      ];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'created': created,
        'updated': updated,
        'ratio': ratio,
        'seed': seed,
        'bgMode': bgMode,
        'bgPhotoPath': bgPhotoPath,
        'bgVideoPath': bgVideoPath,
        'preset': preset,
        'layout': layout,
        'glassType': glassType,
        'frost': frost,
        'darkness': darkness,
        'gloss': gloss,
        'coverTint': coverTint,
        'borderWidth': borderWidth,
        'cornerRadius': cornerRadius,
        'lensMm': lensMm,
        'bgBlur': bgBlur,
        'lightX': lightX,
        'lightY': lightY,
        'lightSpread': lightSpread,
        'shadowDark': shadowDark,
        'highlight': highlight,
        'glowEdge': glowEdge,
        'floorReflect': floorReflect,
        'lightColor': lightColor,
        'shadowTone': shadowTone,
        'filmGrade': filmGrade,
        'bloom': bloom,
        'shine': shine,
        'flare': flare,
        'grain': grain,
        'vignette': vignette,
        'title': title,
        'artist': artist,
        'watermark': watermark,
        'showControls': showControls,
        'textScale': textScale,
        'sticker': sticker,
        'stickerLabel': stickerLabel,
        'src': src?.toJson(),
        'out': out?.toJson(),
        'musicCutS': musicCutS,
        'musicCutE': musicCutE,
        'musicVol': musicVol,
        'musicFadeIn': musicFadeIn,
        'musicFadeOut': musicFadeOut,
        'coverPath': coverPath,
        'subjectPhotoPath': subjectPhotoPath,
        'subjectScale': subjectScale,
        'subjectX': subjectX,
        'subjectY': subjectY,
        'subjectOnTop': subjectOnTop,
        'animStyle': animStyle,
        'animSpeed': animSpeed,
        'cards': cards.map((c) => c.toJson()).toList(),
        'stickers': stickers.map((s) => s.toJson()).toList(),
        'texts': texts.map((x) => x.toJson()).toList(),
      };

  static PosterItem fromJson(Map<String, dynamic> j) {
    final t = (j['title'] as String?) ?? 'Judul Lagu Pilihan';
    final a = (j['artist'] as String?) ?? 'Resonia';
    final rawCards = j['cards'] as List<dynamic>?;
    final rawStickers = j['stickers'] as List<dynamic>?;
    final rawTexts = j['texts'] as List<dynamic>?;
    return PosterItem(
      id: (j['id'] as num?)?.toInt() ?? 1,
      name: (j['name'] as String?) ?? 'Poster',
      created: (j['created'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
      updated: (j['updated'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
      ratio: (j['ratio'] as String?) ?? '9:16',
      seed: (j['seed'] as num?)?.toInt() ?? 7,
      bgMode: (j['bgMode'] as String?) ?? 'cover_fog',
      bgPhotoPath: j['bgPhotoPath'] as String?,
      bgVideoPath: j['bgVideoPath'] as String?,
      preset: (j['preset'] as String?) ?? 'kamar',
      layout: (j['layout'] as String?) ?? 'utama',
      glassType: (j['glassType'] as String?) ?? 'es',
      frost: (j['frost'] as num?)?.toDouble() ?? 83,
      darkness: (j['darkness'] as num?)?.toDouble() ?? 25,
      gloss: (j['gloss'] as num?)?.toDouble() ?? 50,
      coverTint: (j['coverTint'] as num?)?.toDouble() ?? 13,
      borderWidth: (j['borderWidth'] as num?)?.toDouble() ?? 12,
      cornerRadius: (j['cornerRadius'] as num?)?.toDouble() ?? 51,
      lensMm: (j['lensMm'] as num?)?.toDouble() ?? 50,
      bgBlur: (j['bgBlur'] as num?)?.toDouble() ?? 24,
      lightX: (j['lightX'] as num?)?.toDouble() ?? 0.78,
      lightY: (j['lightY'] as num?)?.toDouble() ?? 0.25,
      lightSpread: (j['lightSpread'] as num?)?.toDouble() ?? 60,
      shadowDark: (j['shadowDark'] as num?)?.toDouble() ?? 50,
      highlight: (j['highlight'] as num?)?.toDouble() ?? 20,
      glowEdge: (j['glowEdge'] as num?)?.toDouble() ?? 33,
      floorReflect: (j['floorReflect'] as num?)?.toDouble() ?? 50,
      lightColor: (j['lightColor'] as String?) ?? 'auto',
      shadowTone: (j['shadowTone'] as String?) ?? 'kuning',
      filmGrade: (j['filmGrade'] as String?) ?? 'pudar',
      bloom: (j['bloom'] as num?)?.toDouble() ?? 17,
      shine: (j['shine'] as num?)?.toDouble() ?? 17,
      flare: (j['flare'] as num?)?.toDouble() ?? 0,
      grain: (j['grain'] as num?)?.toDouble() ?? 25,
      vignette: (j['vignette'] as num?)?.toDouble() ?? 33,
      title: t,
      artist: a,
      watermark: (j['watermark'] as String?) ?? 'Resonia',
      showControls: j['showControls'] != false,
      textScale: (j['textScale'] as num?)?.toDouble() ?? 1.0,
      sticker: (j['sticker'] as String?) ?? 'none',
      stickerLabel: (j['stickerLabel'] as String?) ?? 'Sedang Diputar',
      src: j['src'] != null ? TrackMedia.fromJson(Map<String, dynamic>.from(j['src'] as Map)) : null,
      out: j['out'] != null ? TrackMedia.fromJson(Map<String, dynamic>.from(j['out'] as Map)) : null,
      musicCutS: (j['musicCutS'] as num?)?.toDouble(),
      musicCutE: (j['musicCutE'] as num?)?.toDouble(),
      musicVol: (j['musicVol'] as num?)?.toDouble() ?? 1.0,
      musicFadeIn: (j['musicFadeIn'] as num?)?.toDouble() ?? 0.0,
      musicFadeOut: (j['musicFadeOut'] as num?)?.toDouble() ?? 0.0,
      coverPath: j['coverPath'] as String?,
      subjectPhotoPath: j['subjectPhotoPath'] as String?,
      subjectScale: (j['subjectScale'] as num?)?.toDouble() ?? 1.0,
      subjectX: (j['subjectX'] as num?)?.toDouble() ?? 0.0,
      subjectY: (j['subjectY'] as num?)?.toDouble() ?? 0.05,
      subjectOnTop: j['subjectOnTop'] != false,
      animStyle: (j['animStyle'] as String?) ?? 'mengambang',
      animSpeed: (j['animSpeed'] as num?)?.toDouble() ?? 1.0,
      cards: rawCards?.map((e) => PosterCardData.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
      stickers: rawStickers?.map((e) => PosterStickerItem.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
      texts: rawTexts?.map((e) => PosterTextItem.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
    );
  }
}

class AppSettings {
  int expQ;
  int expF;
  String theme; // 'auto' | 'light' | 'dark'
  bool autoShare;
  int mp3Kbps;
  String exportPathMode; // 'dcim' | 'movies' | 'downloads' | 'custom'
  String pickedFolderLabel;
  // Additional settings for Pengaturan & Pengaturan Lainnya (per requirement 4 & weak-device optimization)
  String perfMode; // 'low' | 'balanced' | 'high'
  bool reduceMotion;
  bool keepScreenOnExport;
  bool backgroundExport;
  bool autoPlayNext;
  bool autoPlayOnAudioEdit;
  bool defaultNormalize;
  bool autoSaveProject;
  int previewFps; // 20 | 30 | 60
  String aiLyricsProvider; // 'groq' | 'gemini' | 'lrclib'
  String groqApiKey;
  String geminiApiKey;
  int appIconIndex; // 0..8 (9 distinct music icons)
  bool newYearEventTheme; // Year-end 2027 event theme & fireworks toggle
  bool autoOptimizeByHardware; // Auto calibrate preview FPS, blur, and RAM cache to GPU/RAM
  bool reduceBlur; // Disables expensive backdrop/preview blurs for low-end GPUs

  AppSettings({
    this.expQ = 720,
    this.expF = 30,
    this.theme = 'dark',
    this.autoShare = false,
    this.mp3Kbps = 128,
    this.exportPathMode = 'dcim',
    this.pickedFolderLabel = '',
    this.perfMode = 'balanced',
    this.reduceMotion = false,
    this.keepScreenOnExport = true,
    this.backgroundExport = true,
    this.autoPlayNext = true,
    this.autoPlayOnAudioEdit = false,
    this.defaultNormalize = false,
    this.autoSaveProject = true,
    this.previewFps = 30,
    this.aiLyricsProvider = 'groq',
    this.groqApiKey = '',
    this.geminiApiKey = '',
    this.appIconIndex = 0,
    this.newYearEventTheme = true,
    this.autoOptimizeByHardware = true,
    this.reduceBlur = false,
  });

  Map<String, dynamic> toJson() => {
        'expQ': expQ,
        'expF': expF,
        'theme': theme,
        'autoShare': autoShare,
        'mp3Kbps': mp3Kbps,
        'exportPathMode': exportPathMode,
        'pickedFolderLabel': pickedFolderLabel,
        'perfMode': perfMode,
        'reduceMotion': reduceMotion,
        'keepScreenOnExport': keepScreenOnExport,
        'backgroundExport': backgroundExport,
        'autoPlayNext': autoPlayNext,
        'autoPlayOnAudioEdit': autoPlayOnAudioEdit,
        'defaultNormalize': defaultNormalize,
        'autoSaveProject': autoSaveProject,
        'previewFps': previewFps,
        'aiLyricsProvider': aiLyricsProvider,
        'groqApiKey': groqApiKey,
        'geminiApiKey': geminiApiKey,
        'appIconIndex': appIconIndex,
        'newYearEventTheme': newYearEventTheme,
        'autoOptimizeByHardware': autoOptimizeByHardware,
        'reduceBlur': reduceBlur,
      };

  static AppSettings fromJson(Map<String, dynamic> j) => AppSettings(
        expQ: (j['expQ'] as num?)?.toInt() ?? 720,
        expF: (j['expF'] as num?)?.toInt() ?? 30,
        theme: (j['theme'] as String?) ?? 'dark',
        autoShare: j['autoShare'] == true,
        mp3Kbps: (j['mp3Kbps'] as num?)?.toInt() ?? 128,
        exportPathMode: (j['exportPathMode'] as String?) ?? 'dcim',
        pickedFolderLabel: (j['pickedFolderLabel'] as String?) ?? '',
        perfMode: (j['perfMode'] as String?) ?? 'balanced',
        reduceMotion: j['reduceMotion'] == true,
        keepScreenOnExport: j['keepScreenOnExport'] != false,
        backgroundExport: j['backgroundExport'] != false,
        autoPlayNext: j['autoPlayNext'] != false,
        autoPlayOnAudioEdit: j['autoPlayOnAudioEdit'] == true,
        defaultNormalize: j['defaultNormalize'] == true,
        autoSaveProject: j['autoSaveProject'] != false,
        previewFps: (j['previewFps'] as num?)?.toInt() ?? 30,
        aiLyricsProvider: (j['aiLyricsProvider'] as String?) ?? 'groq',
        groqApiKey: (j['groqApiKey'] as String?) ?? '',
        geminiApiKey: (j['geminiApiKey'] as String?) ?? '',
        appIconIndex: ((j['appIconIndex'] as num?)?.toInt() ?? 0).clamp(0, 8),
        newYearEventTheme: j['newYearEventTheme'] != false,
        autoOptimizeByHardware: j['autoOptimizeByHardware'] != false,
        reduceBlur: j['reduceBlur'] == true,
      );
}

class NativeMediaItem {
  final String uri;
  final String name;
  final int durationMs;
  final int size;
  final String folder;
  final bool isVideo;
  final bool isImage;

  NativeMediaItem({
    required this.uri,
    required this.name,
    required this.durationMs,
    required this.size,
    required this.folder,
    required this.isVideo,
    this.isImage = false,
  });

  factory NativeMediaItem.fromMap(Map<dynamic, dynamic> m) => NativeMediaItem(
        uri: (m['uri'] as String?) ?? '',
        name: (m['name'] as String?) ?? 'media',
        durationMs: (m['duration'] as num?)?.toInt() ?? 0,
        size: (m['size'] as num?)?.toInt() ?? 0,
        folder: (m['folder'] as String?) ?? 'Penyimpanan',
        isVideo: m['isVideo'] == true,
        isImage: m['isImage'] == true,
      );
}
